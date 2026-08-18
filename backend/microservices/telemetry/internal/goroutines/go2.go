package goroutines

import (
	"bufio"
	"encoding/json"
	"log"
	"net"
	"sync/atomic"
	"time"

	"github.com/iicpc/telemetry/internal/fix"
	"github.com/iicpc/telemetry/internal/types"
)

// RunGo2 implements the Verification Engine.
// - It receives contestant TRADE_FILL events via tradeCh and stores them keyed by seq_num.
// - It also reads golden exec reports from shadowConn, compares match_price/match_qty
//   to the contestant reports (by seq_num), and computes an accuracy percentage
//   which it sends to correctnessOut (non-blocking, best-effort).
func RunGo2(shadowConn net.Conn, tradeCh <-chan types.PodEvent, correctnessOut chan<- float64, logger *log.Logger) {
	br := bufio.NewReaderSize(shadowConn, 65536)
	var scratch [4096]byte

	// store contestant TRADE_FILLs keyed by SeqNum
	contestantMap := make(map[string]types.PodEvent)
	var totalShadowReports int64
	var matchedReports int64

	// helper to push correctness to channel without blocking
	pushCorrectness := func() {
		if totalShadowReports == 0 {
			return
		}
		pct := float64(atomic.LoadInt64(&matchedReports)) / float64(atomic.LoadInt64(&totalShadowReports)) * 100.0
		select {
		case correctnessOut <- pct:
		default:
			if logger != nil {
				logger.Printf("Go2: correctness channel full, dropping update pct=%.2f", pct)
			}
		}
	}

	// background ticker to occasionally push correctness in case of slow shadow
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case ev := <-tradeCh:
			// store contestant trade fill by seq_num
			contestantMap[ev.SeqNum] = ev
		case <-ticker.C:
			pushCorrectness()
		default:
			// non-blocking read of shadow messages
			shadowConn.SetReadDeadline(time.Now().Add(100 * time.Millisecond))
			n, err := fix.ReadFIXMessage(br, scratch[:])
			if err != nil {
				// if timeout/no data, just loop
				continue
			}
			atomic.AddInt64(&totalShadowReports, 1)
			msg := scratch[:n]
			seq := string(fix.ParseTag(msg, fix.PfxClOrdID))
			// parse match price (Tag 31) and qty (Tag 32)
			price := fix.ParseFloat(fix.ParseTag(msg, fix.PfxLastPx))
			qty := fix.ParseFloat(fix.ParseTag(msg, fix.PfxLastQty))
			if c, ok := contestantMap[seq]; ok {
				// compare
				if price == c.MatchPrice && qty == c.MatchQty {
					atomic.AddInt64(&matchedReports, 1)
				}
				// optionally delete to bound memory
				delete(contestantMap, seq)
			}
			// push correctness update after processing this shadow report
			pushCorrectness()
			if logger != nil {
				// log high-level info
				if b, _ := json.Marshal(struct{
					Seq string  `json:"seq"`
					P   float64 `json:"price"`
					Q   float64 `json:"qty"`
				}{seq, price, qty}); b != nil {
					logger.Printf("Go2: shadow report processed %s", string(b))
				}
			}
		}
	}
}
