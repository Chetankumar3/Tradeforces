#!/bin/bash

set -euo pipefail

cd "$(dirname "$0")/.."
cd backend

# Override without editing this file: GCP_PROJECT_ID=tradeforces-prod ./solo_docker-build.sh
PROJECT_ID="${GCP_PROJECT_ID:-project-cdd074dc-6291-4d7f-a2a}"
REGISTRY="us-central1-docker.pkg.dev/${PROJECT_ID}/tradeforces"

# Manual single-service build & push commands (ready to copy/run directly)
DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-main:1.1" \
  -f microservices/main/Dockerfile . && \
docker push "${REGISTRY}/tradeforces-main:1.1" && \
  echo "Main service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-vmcreator:1.1" \
  -f microservices/vm_creator/Dockerfile . && \
docker push "${REGISTRY}/tradeforces-vmcreator:1.1" && \
  echo "VM Creator service pushed successfully"


DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-benchmark-controller:1.1" \
  -f microservices/loadgen/controller/Dockerfile microservices/loadgen/controller && \
docker push "${REGISTRY}/tradeforces-benchmark-controller:1.1" && \
  echo "Benchmark Controller service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-bot-runner:1.1" \
  -f microservices/loadgen/runner/Dockerfile microservices/loadgen/runner && \
docker push "${REGISTRY}/tradeforces-bot-runner:1.1" && \
  echo "Bot Runner service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-telemetry:1.1" \
  -f microservices/telemetry/Dockerfile microservices/telemetry && \
docker push "${REGISTRY}/tradeforces-telemetry:1.1" && \
  echo "Telemetry service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-dashpusher:1.1" \
  -f microservices/extra_services/Dockerfile microservices/extra_services && \
docker push "${REGISTRY}/tradeforces-dashpusher:1.1" && \
  echo "Dashpusher service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  --build-arg BASE_IMAGE=ubuntu:24.04 \
  -t "${REGISTRY}/tradeforces-shadow:1.1" \
  -f microservices/shadow_engine/Dockerfile \
  microservices/shadow_engine && \
docker push "${REGISTRY}/tradeforces-shadow:1.1" && \
  echo "Shadow Engine service pushed successfully"

DOCKER_BUILDKIT=1 docker build --progress=auto \
  -t "${REGISTRY}/tradeforces-contestant:1.1" \
  -f microservices/contestant_engine/Dockerfile microservices/contestant_engine && \
docker push "${REGISTRY}/tradeforces-contestant:1.1" && \
  echo "Contestant Engine service pushed successfully"

sudo systemctl stop docker.service docker.socket
