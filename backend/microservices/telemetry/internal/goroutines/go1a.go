package goroutines

import (
	"log"
	"time"

	"github.com/iicpc/telemetry/internal/types"
)

// RunGo1A reads PodEvent structs from the podEventCh (populated by the HTTP
// JSONL ingestion or by a streaming TCP endpoint) and forwards them to CH_1 for
// the dispatcher (Go1B). It is intentionally small and allocation-light.
func RunGo1A(podEventCh <-chan types.PodEvent, ch1 chan<- types.PodEvent,
	stopChan <-chan struct{}, logger *log.Logger) {
	for {
		select {
		case <-stopChan:
			return
		case ev := <-podEventCh:
			select {
			case ch1 <- ev:
			default:
				// If CH_1 is full, drop the event to avoid backpressure on HTTP clients.
				// This keeps the ingestion path non-blocking; in production you may
				// swap this to a blocking send or apply a bounded retry.
				if logger != nil {
					logger.Printf("Go1A: CH_1 full, dropping event seq=%s type=%s", ev.SeqNum, ev.EventType)
				}
			}
		}
		// slight yield to avoid tight-spin when upstream floods
		time.Sleep(1 * time.Microsecond)
	}
}
