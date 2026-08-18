package goroutines

import (
	"context"
	"encoding/json"
	"log"
	"math"
	"time"

	"github.com/iicpc/telemetry/internal/types"
	"github.com/twmb/franz-go/pkg/kgo"
)

// RunGo4Score receives correctness updates and latency snapshots, computes the
// final weighted score, and publishes a JSON payload to Redpanda (cfg.ScoresTopic).
func RunGo4Score(client *kgo.Client, cfg *types.Config, correctnessCh <-chan float64, latencyCh <-chan types.LatencySnapshot, logger *log.Logger) {
	// keep the latest values
	var latestCorrectness float64
	var latestLatency types.LatencySnapshot

	for {
		select {
		case c := <-correctnessCh:
			latestCorrectness = c
			// attempt to compute and publish immediately if we have a latency snapshot
			if (latestLatency != types.LatencySnapshot{}) {
				publishScore(client, cfg, latestCorrectness, latestLatency, logger)
			}
		case ls := <-latencyCh:
			latestLatency = ls
			if latestCorrectness > 0 || latestLatency.ACK_P50 > 0 || latestLatency.MaxThroughput > 0 {
				publishScore(client, cfg, latestCorrectness, latestLatency, logger)
			}
		}
	}
}

func publishScore(client *kgo.Client, cfg *types.Config, correctness float64, lat types.LatencySnapshot, logger *log.Logger) {
	// compute weighted score (same math as old Go6 computeScore but simplified here)
	// guard denominators
	p50 := lat.ACK_P50
	if p50 <= 0 { p50 = 1 }
	p90 := lat.ACK_P90
	if p90 <= 0 { p90 = 1 }
	p99 := lat.ACK_P99
	if p99 <= 0 { p99 = 1 }
	tps := lat.MaxThroughput
	if tps <= 0 { tps = 1 }

	latencyScore := cfg.W1*(float64(cfg.BaselineP50NS)/float64(p50)) +
		cfg.W2*(float64(cfg.BaselineP90NS)/float64(p90)) +
		cfg.W3*(float64(cfg.BaselineP99NS)/float64(p99)) +
		cfg.W4*(float64(tps)/float64(cfg.BaselineThroughput))

	correctnessFactor := 1.0
	if correctness > 0 {
		correctnessFactor = math.Pow(correctness/100.0, cfg.CorrectnessExp)
	}
	combined := correctnessFactor * latencyScore

	payload := map[string]interface{}{
		"submission_id": cfg.SubmissionID,
		"combined_score": combined,
		"correctness_pct": correctness,
		"ack_p50_ns": lat.ACK_P50,
		"ack_p90_ns": lat.ACK_P90,
		"ack_p99_ns": lat.ACK_P99,
		"max_throughput_rps": lat.MaxThroughput,
		"timestamp": time.Now().UnixNano(),
	}
	b, err := json.Marshal(payload)
	if err != nil {
		if logger != nil { logger.Printf("Go4Score: marshal failed: %v", err) }
		return
	}

	// best-effort produce with short timeout
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	_ = client.Produce(ctx, &kgo.Record{Topic: cfg.ScoresTopic, Value: b})
	if logger != nil {
		logger.Printf("Go4Score: produced score %v for submission %s", combined, cfg.SubmissionID)
	}
}
