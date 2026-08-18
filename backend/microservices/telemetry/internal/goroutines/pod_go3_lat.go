package goroutines

import (
	"log"
	"sort"
	"time"

	"github.com/iicpc/telemetry/internal/types"
)

// RunGo3Lat computes latency percentiles and max TPS and sends snapshots to Go4.
func RunGo3Lat(ch2 <-chan types.LatencyPacket, latencyOut chan<- types.LatencySnapshot, logger *log.Logger) {
	delays := make([]int64, 0, 100000)
	tpsMap := make(map[int64]int)

	// Compute and publish every second
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case pkt := <-ch2:
			if pkt.TAckNs > 0 && pkt.TInNs > 0 && pkt.TAckNs >= pkt.TInNs {
				d := pkt.TAckNs - pkt.TInNs
				delays = append(delays, d)
				bucket := pkt.TAckNs / 1_000_000_000
				tpsMap[bucket]++
			}
		case <-ticker.C:
			if len(delays) == 0 {
				select {
				case latencyOut <- types.LatencySnapshot{}:
				default:
					if logger != nil {
						logger.Printf("Go3Lat: latencyOut full, no data")
					}
				}
				continue
			}

			// sort copy to compute percentiles
			copySlice := make([]int64, len(delays))
			copy(copySlice, delays)
			sort.Slice(copySlice, func(i, j int) bool { return copySlice[i] < copySlice[j] })
			n := len(copySlice)
			idx := func(p float64) int { i := int(float64(n) * p); if i < 0 { i = 0 }; if i >= n { i = n - 1 }; return i }
			p50 := copySlice[idx(0.50)]
			p90 := copySlice[idx(0.90)]
			p99 := copySlice[idx(0.99)]

			maxTPS := 0
			for _, c := range tpsMap {
				if c > maxTPS {
					maxTPS = c
				}
			}

			snap := types.LatencySnapshot{ACK_P50: p50, ACK_P90: p90, ACK_P99: p99, MaxThroughput: maxTPS}
			select {
			case latencyOut <- snap:
			default:
				if logger != nil {
					logger.Printf("Go3Lat: latencyOut full, dropping snapshot p99=%d max_tps=%d", p99, maxTPS)
				}
			}

			// reset
			delays = delays[:0]
			tpsMap = make(map[int64]int)
		}
	}
}
