package goroutines

import (
	"fmt"
	"log"
	"net"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/iicpc/telemetry/internal/types"
)

// RunGo1B is the Dispatcher & Replayer. It reads PodEvent structs from CH_1,
// buffers ORDER_ACK events briefly to sort them by ord_id, replays order_details
// to the Shadow VM (via shadowIngressConn), forwards latency tuples to ch2,
// and forwards TRADE_FILL events immediately to tradeCh (Go2).
// computeFixChecksum returns the integer checksum for a FIX message represented as bytes.
func computeFixChecksum(b []byte) int {
	sum := 0
	for _, by := range b {
		sum += int(by)
	}
	return sum % 256
}

// buildNewOrderFIX creates a minimal FIX NewOrderSingle for replay to the Shadow VM.
func buildNewOrderFIX(clOrdID, symbol string, side int, price, qty float64) []byte {
	fields := []string{
		"35=D",
		"11=" + clOrdID,
		"55=" + symbol,
		"54=" + strconv.Itoa(side),
		"38=" + fmt.Sprintf("%v", qty),
		"44=" + fmt.Sprintf("%v", price),
		"40=2",
		"59=0",
		"52=" + time.Now().UTC().Format("20060102-15:04:05.000"),
	}
	body := strings.Join(fields, "\x01") + "\x01"
	header := "8=FIX.4.2\x01"
	fullNoLen := header + fmt.Sprintf("9=%d\x01", len(body)) + body
	ck := computeFixChecksum([]byte(fullNoLen))
	msg := fullNoLen + fmt.Sprintf("10=%03d\x01", ck)
	return []byte(msg)
}

func RunGo1B(ingressConn net.Conn, shadowIngressConn net.Conn,
	ch1 <-chan types.PodEvent, ch2 chan<- types.LatencyPacket, tradeCh chan<- types.PodEvent,
	stopChan <-chan struct{}, logger *log.Logger) {

	// simple batching window to allow out-of-order arrivals to be sorted
	batch := make([]types.PodEvent, 0, 128)
	flushTimer := time.NewTimer(50 * time.Millisecond)
	defer flushTimer.Stop()

	flush := func() {
		if len(batch) == 0 {
			return
		}
		// sort by OrdID numeric ascending
		sort.Slice(batch, func(i, j int) bool { return batch[i].OrdID < batch[j].OrdID })
		for _, ev := range batch {
			// send order_details to shadow as FIX for replay
			if ev.OrderDetails != nil && shadowIngressConn != nil {
				fix := buildNewOrderFIX(ev.SeqNum, ev.OrderDetails.Symbol, ev.OrderDetails.Side, ev.OrderDetails.Price, ev.OrderDetails.Qty)
				// best-effort non-blocking write
				go func(b []byte) { _, _ = shadowIngressConn.Write(b) }(fix)
			}
			// forward timestamps to latency scorer
			if ev.EventType == "ORDER_ACK" {
				select {
				case ch2 <- types.LatencyPacket{SeqNum: ev.SeqNum, TInNs: ev.TInNs, TAckNs: ev.TAckNs}:
				default:
					if logger != nil {
						logger.Printf("Go1B: ch2 full, dropping latency pkt seq=%s", ev.SeqNum)
					}
				}
			}
		}
		batch = batch[:0]
	}

	for {
		select {
		case <-stopChan:
			return
		case ev := <-ch1:
			if ev.EventType == "TRADE_FILL" {
				// forward to Go2 immediately
				select {
				case tradeCh <- ev:
				default:
					if logger != nil {
						logger.Printf("Go1B: tradeCh full, dropping TRADE_FILL seq=%s", ev.SeqNum)
					}
				}
				continue
			}
			// ORDER_ACK: buffer
			batch = append(batch, ev)
			if len(batch) >= 128 {
				flush()
				if !flushTimer.Stop() {
					select {
					case <-flushTimer.C:
					default:
					}
				}
				flushTimer.Reset(50 * time.Millisecond)
			}
		case <-flushTimer.C:
			flush()
			flushTimer.Reset(50 * time.Millisecond)
		}
	}
}
