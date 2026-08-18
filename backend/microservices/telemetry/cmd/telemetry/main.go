// Command telemetry is the IICPC HFT evaluation telemetry. It consumes FIX 4.2
// orders from Redpanda, streams them to a contestant matching engine over TCP,
// reads contestant and shadow execution reports, measures nanosecond latencies,
// validates correctness, and periodically publishes a composite score back to
// Redpanda. See the master prompt for the full architecture.
package main

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/iicpc/telemetry/internal/goroutines"
	"github.com/iicpc/telemetry/internal/types"
	"github.com/twmb/franz-go/pkg/kgo"
	"github.com/twmb/franz-go/pkg/sasl/scram"
	"gopkg.in/natefinch/lumberjack.v2"

)

// schemaPath is the hardcoded container path for the output-field schema.
const schemaPath = "/etc/telemetry/schema.json"

func main() {
	// 1. Parse all env vars into *Config (panics on any missing/invalid value).
	cfg := loadConfig()

	// 2. Create logs/ and one *log.Logger per goroutine, each to its own file.
	if err := os.MkdirAll("logs", 0755); err != nil {
		panic(err)
	}
	logGo1A := newLogger("logs/go1a.log")
	logGo1B := newLogger("logs/go1b.log")
	logGo2 := newLogger("logs/go2.log")
	logGo3 := newLogger("logs/go3.log")
	logGo4 := newLogger("logs/go4.log")

	// 3. Read and JSON-decode the schema into map[string]string (output field names).
	schemaFields := loadSchema(schemaPath)

	// 4. Build the single shared, goroutine-safe franz-go client for producing scores.
	opts := []kgo.Opt{
		kgo.SeedBrokers(strings.Split(cfg.RedpandaBrokers, ",")...),
		kgo.DialTLSConfig(new(tls.Config)),
		kgo.SASL(scram.Auth{User: cfg.RPUser, Pass: cfg.RPPass}.AsSha256Mechanism()),
	}
	client, err := kgo.NewClient(opts...)
	if err != nil {
		panic(err)
	}

	// 5. Dial the contestant ingress connection (Go1B writes orders here).
	ingressConn := dialTCP(cfg.IngressAddr)

	// 6. Dial the contestant egress and shadow egress connections.
	egressConn := dialTCP(cfg.EgressAddr)
	shadowConn := dialTCP(cfg.ShadowEgressAddr)
	// Dial shadow ingress for replaying orders (Go1B replay target)
	shadowIngressConn := dialTCP(cfg.ShadowIngressAddr)

	// 9. Initialize all channels (types and buffer sizes per the new 5-goroutine pipeline).
	stopChan := make(chan struct{})
	// podEventChan: raw decoded JSON events pushed by HTTP ingestion
	podEventChan := make(chan types.PodEvent, 10000)
	// CH_1: Go1A -> Go1B
	ch1 := make(chan types.PodEvent, 10000)
	// CH_2: Go1B -> Go3 (latency packets)
	ch2 := make(chan types.LatencyPacket, 10000)
	// tradeCh: Go1B -> Go2 (contestant TRADE_FILLs)
	tradeCh := make(chan types.PodEvent, 10000)
	// correctness updates from Go2 -> Go4
	correctnessChan := make(chan float64, 100)
	// latency snapshots from Go3 -> Go4
	latencySnapshotChan := make(chan types.LatencySnapshot, 10)


	// Start a small HTTP endpoint to receive telemetry postings from runner pods.
	// Supports the JSON payloads described in the architecture: ORDER_ACK and TRADE_FILL.
	go func() {
		http.HandleFunc("/telemetry", func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodPost {
				http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
				return
			}
			data, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, "failed to read body", http.StatusBadRequest)
				return
			}
			var ev types.PodEvent
			if err := json.Unmarshal(data, &ev); err != nil {
				http.Error(w, "invalid json payload", http.StatusBadRequest)
				return
			}
			// Push into podEventChan for Go1A to consume.
			select {
			case podEventChan <- ev:
			default:
				// drop if full to keep handler non-blocking; caller may retry
				if logGo1A != nil {
					logGo1A.Printf("/telemetry: podEventChan full, dropping seq=%s type=%s", ev.SeqNum, ev.EventType)
				}
			}
			w.WriteHeader(http.StatusNoContent)
		})
		if err := http.ListenAndServe(":8081", nil); err != nil {
			logGo1A.Fatalf("telemetry http server failed: %v", err)
		}
	}()

	// 10. Launch the new 5-goroutine pipeline wired to pod_worker ingestion.
	go goroutines.RunGo1A(podEventChan, ch1, stopChan, logGo1A)
	go goroutines.RunGo1B(ingressConn, shadowIngressConn, ch1, ch2, tradeCh, stopChan, logGo1B)
	go goroutines.RunGo2(shadowConn, tradeCh, correctnessChan, logGo2)
	go goroutines.RunGo3Lat(ch2, latencySnapshotChan, logGo3)
	go goroutines.RunGo4Score(client, cfg, correctnessChan, latencySnapshotChan, logGo4)

	// Note: legacy franz-go consumer and Redis scorer (Go1A/Go6/Go7) are not launched
	// in this pod_worker-first mode. Keep main blocking forever.
	select {}
}

func newLogger(path string) *log.Logger {
	return log.New(
		&lumberjack.Logger{
			Filename:   path,
			MaxSize:    50, // MB
			MaxBackups: 10,  // keep last 10 rotated files
			MaxAge:     10,  // days
			Compress:   false,
		},
		"",
		log.LstdFlags|log.Lmicroseconds,
	)
}

// dialTCP dials a TCP address and asserts to *net.TCPConn (needed for SyscallConn).
// It retries with exponential backoff so the telemetry service can boot even when
// the engine pods are still binding their TCP listeners.
func dialTCP(addr string) *net.TCPConn {
	const (
		baseDelay   = 250 * time.Millisecond
		maxDelay    = 4 * time.Second
		dialTimeout = 5 * time.Second
	)

	for attempt := 1; ; attempt++ {
		conn, err := net.DialTimeout("tcp", addr, dialTimeout)
		if err == nil {
			tcp, ok := conn.(*net.TCPConn)
			if !ok {
				_ = conn.Close()
				panic("dialTCP: expected *net.TCPConn for " + addr)
			}
			return tcp
		}

		delay := time.Duration(attempt) * baseDelay
		if delay > maxDelay {
			delay = maxDelay
		}
		log.Printf("dialTCP: waiting for %s (attempt %d): %v; retrying in %s", addr, attempt, err, delay)
		time.Sleep(delay)
	}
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

// buildExecReportFromTradeFill converts a TRADE_FILL payload into a minimal FIX ExecReport
// so the existing correctness goroutine can compare contestant and shadow reports.
func buildExecReportFromTradeFill(seqNum, execID string, price, qty float64) []byte {
	fields := []string{
		"35=8",
		"11=" + seqNum,
		"37=ENGINE_ORD_" + seqNum,
		"17=" + execID,
		"150=F",
		"39=2",
		"32=" + fmt.Sprintf("%v", qty),
		"31=" + fmt.Sprintf("%v", price),
		"151=0",
		"14=" + fmt.Sprintf("%v", qty),
	}
	body := strings.Join(fields, "\x01") + "\x01"
	header := "8=FIX.4.2\x01"
	fullNoLen := header + fmt.Sprintf("9=%d\x01", len(body)) + body
	ck := computeFixChecksum([]byte(fullNoLen))
	msg := fullNoLen + fmt.Sprintf("10=%03d\x01", ck)
	return []byte(msg)
}

// computeFixChecksum returns the integer checksum for a FIX message represented as bytes.
func computeFixChecksum(b []byte) int {
	sum := 0
	for _, by := range b {
		sum += int(by)
	}
	return sum % 256
}

// loadSchema reads and JSON-decodes the output-field schema map.
func loadSchema(path string) map[string]string {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var m map[string]string
	if err := json.Unmarshal(data, &m); err != nil {
		panic(err)
	}
	return m
}

// loadConfig parses every required env var into a *Config. Panics on the first
// missing or malformed value. No goroutine ever calls os.Getenv directly.
func loadConfig() *types.Config {
	return &types.Config{
		RedpandaBrokers:  mustStr("REDPANDA_BOOTSTRAP_SERVERS", "REDPANDA_BROKERS"),
		RPUser:           mustStr("REDPANDA_SASL_USERNAME"),
		RPPass:           mustStr("REDPANDA_SASL_PASSWORD"),
		OrdersTopic:      mustStr("REDPANDA_ORDERS_TOPIC"),
		ScoresTopic:      mustStr("REDPANDA_SCORES_TOPIC"),
		IngressAddr:      mustStr("CONTESTANT_INGRESS_ADDR"),
		EgressAddr:       mustStr("CONTESTANT_EGRESS_ADDR"),
		ShadowEgressAddr: mustStr("SHADOW_EGRESS_ADDR"),
		ShadowIngressAddr: mustStr("SHADOW_INGRESS_ADDR"),

		ScorerIntervalSec: mustInt("SCORER_INTERVAL_SEC"),
		SubmissionID:      mustStr("SUBMISSION_ID"),

		W1: mustFloat("SCORE_W1"),
		W2: mustFloat("SCORE_W2"),
		W3: mustFloat("SCORE_W3"),
		W4: mustFloat("SCORE_W4"),

		CorrectnessExp: mustFloat("SCORE_CORRECTNESS_EXP"),

		BaselineP50NS:      mustInt64("BASELINE_P50_NS"),
		BaselineP90NS:      mustInt64("BASELINE_P90_NS"),
		BaselineP99NS:      mustInt64("BASELINE_P99_NS"),
		BaselineThroughput: mustInt("BASELINE_THROUGHPUT"),
	}
}

// --- env parsing helpers: panic immediately on missing/invalid values ---

func mustStr(keys ...string) string {
	for _, key := range keys {
		if v, ok := os.LookupEnv(key); ok && strings.TrimSpace(v) != "" {
			return v
		}
	}
	panic("missing required env var: one of " + strings.Join(keys, ", "))
}

func mustInt(key string) int {
	n, err := strconv.Atoi(mustStr(key))
	if err != nil {
		panic("invalid int for env var " + key + ": " + err.Error())
	}
	return n
}

func mustInt64(key string) int64 {
	n, err := strconv.ParseInt(mustStr(key), 10, 64)
	if err != nil {
		panic("invalid int64 for env var " + key + ": " + err.Error())
	}
	return n
}

func mustFloat(key string) float64 {
	f, err := strconv.ParseFloat(mustStr(key), 64)
	if err != nil {
		panic("invalid float64 for env var " + key + ": " + err.Error())
	}
	return f
}