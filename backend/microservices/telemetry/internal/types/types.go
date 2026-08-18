// Package types holds all cross-goroutine message structs and the parsed Config.
// These are the only values that travel over channels between goroutines.
package types

// OrderMessage is parsed by Go1A from Redpanda and consumed by Go1B.
// Deprecated when running pod_worker ingestion.
type OrderMessage struct {
	OrdID    string // parsed from Tag 11 (ClOrdID)
	RawBytes []byte // full FIX message bytes, copied from the Redpanda record
}

// PodEvent represents a single JSON event line sent by the pod_worker.
// It covers both ORDER_ACK and TRADE_FILL event types.
type PodEvent struct {
	EventType    string       `json:"event_type"`
	ContestantID string       `json:"contestant_id"`
	OrdID        int64        `json:"ord_id"`
	SeqNum       string       `json:"seq_num"`
	TInNs        int64        `json:"t_in_ns"`
	TAckNs       int64        `json:"t_ack_ns"`
	OrderDetails *OrderDetails `json:"order_details"`
	ExecID       string       `json:"exec_id"`
	MatchPrice   float64      `json:"match_price"`
	MatchQty     float64      `json:"match_qty"`
	TExecNs      int64        `json:"t_exec_ns"`
}

// OrderDetails embedded in an ORDER_ACK.
type OrderDetails struct {
	Symbol string  `json:"symbol"`
	Side   int     `json:"side"`
	Price  float64 `json:"price"`
	Qty    float64 `json:"qty"`
}

// LatencyPacket is what Go1B forwards to the Latency Scorer (Go3).
type LatencyPacket struct {
	SeqNum string
	TInNs  int64
	TAckNs int64
}

// LatencySnapshot contains computed percentiles and max throughput sent from Go3 to Go4.
type LatencySnapshot struct {
	ACK_P50       int64
	ACK_P90       int64
	ACK_P99       int64
	MaxThroughput int
}

// IngressEvent is sent from Go1B to Go4 after writing an order to the TCP socket.
// Kept for compatibility but not used in pod_worker ingestion mode.
type IngressEvent struct {
	OrdID    string
	TIngress int64 // time.Now().UnixNano() captured immediately after syscall.Write
}

// EgressEvent is sent from Go2 to Go4 after reading an exec report from the contestant.
// Kept for compatibility with parts of the existing pipeline.
type EgressEvent struct {
	OrdID     string // Tag 11 ClOrdID of this report's own order
	MatchID   int    // Tag 880 TrdMatchID - groups an aggressor's fill with the resting fills it cleared
	Aggressor bool   // true if Tag 1057 == 'Y'
	ArrTime   int64  // time.Now().UnixNano() captured immediately after ReadFIXMessage
}

// ScoreRequest is sent by an external scorer to request a snapshot. Kept for compatibility.
type ScoreRequest struct {
	RespCh chan ScoreSnapshot
}

// ScoreSnapshot is Go4's response type representing computed percentiles and throughput.
type ScoreSnapshot struct {
	ACK_P50       int64
	ACK_P90       int64
	ACK_P99       int64
	EXEC_P50      int64
	EXEC_P90      int64
	EXEC_P99      int64
	MaxThroughput int
}

// CorrectnessRequest is a legacy request type; the new pipeline sends correctness
// updates directly from Go2 to Go4 via a float64 channel.
type CorrectnessRequest struct {
	RespCh chan float64 // Go3 responds with correctness % (0.0-100.0)
}

// Config holds all parsed env vars. A *Config is passed to every goroutine.
type Config struct {
	RedpandaBrokers   string
	RPUser            string
	RPPass            string
	OrdersTopic       string
	ScoresTopic       string // new: topic where final score payloads are published
	IngressAddr       string
	EgressAddr        string
	ShadowEgressAddr  string
	ShadowIngressAddr string

	ScorerIntervalSec int
	SubmissionID      string

	W1, W2, W3, W4 float64
	CorrectnessExp float64

	BaselineP50NS      int64
	BaselineP90NS      int64
	BaselineP99NS      int64
	BaselineThroughput int
}
