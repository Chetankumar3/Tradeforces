resource "google_pubsub_topic" "queue1_submissions" {
  name = "queue1-${random_id.suffix.hex}"

  message_retention_duration = "86400s"
}

resource "google_pubsub_subscription" "queue1_pull_sub" {
  name  = "${google_pubsub_topic.queue1_submissions.name}-subscription"
  topic = google_pubsub_topic.queue1_submissions.name

  ack_deadline_seconds = 10

  # Retain unacknowledged messages for ~2 days
  message_retention_duration = "1712800s"

  # Prevents one bad message from crashing the pipeline infinitely
  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }
}

resource "google_pubsub_topic" "queue2_microvms" {
  name = "queue2-${random_id.suffix.hex}"

  message_retention_duration = "86400s"
}

resource "google_pubsub_subscription" "queue2_pull_sub" {
  name  = "${google_pubsub_topic.queue2_microvms.name}-subscription"
  topic = google_pubsub_topic.queue2_microvms.name

  ack_deadline_seconds = 10

  # Retain unacknowledged messages for ~2 days
  message_retention_duration = "1712800s"

  # Prevents one bad message from crashing the pipeline infinitely
  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }
}
