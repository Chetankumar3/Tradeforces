#!/bin/bash
# Exit immediately if a command exits with a non-zero status.
set -e

echo "=========================================="
echo "Starting Infrastructure Setup: (K3s && containerd) + (Kata && QEMU)"
echo "=========================================="

# Variables
KATA_VERSION="3.12.0"
K3S_VERSION="v1.36.1+k3s1"
CONTAINERD_DIR="/var/lib/rancher/k3s/agent/etc/containerd"
KUBECONFIG="/etc/rancher/k3s/k3s.yaml"
export KUBECONFIG

echo "--> Checking for Hardware Virtualization (KVM)..."
if [ ! -e /dev/kvm ]; then
    echo "ERROR: /dev/kvm does not exist. Hardware virtualization is not enabled on this machine!"
    exit 1
fi
echo "KVM is enabled."


echo "--> Installing Kata Containers v${KATA_VERSION}..."
cd /tmp
wget -q "https://github.com/kata-containers/kata-containers/releases/download/${KATA_VERSION}/kata-static-${KATA_VERSION}-amd64.tar.xz"
tar -xJf "kata-static-${KATA_VERSION}-amd64.tar.xz" -C /
# Create global symlinks
ln -sf /opt/kata/bin/* /usr/local/bin/
echo "--> Verifying Kata Runtime..."
/usr/local/bin/kata-runtime check


echo "--> Installing K3s (${K3S_VERSION})..."
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=${K3S_VERSION} sh -s - server --cluster-cidr=172.20.0.0/16 --service-cidr=172.21.0.0/16
kubectl create configmap app-env --from-env-file=/root/myapp/.env --dry-run=client -o yaml | kubectl apply -f -


echo "--> Waiting for K3s to generate default containerd config..."
while [ ! -f "${CONTAINERD_DIR}/config.toml" ]; do
    sleep 2
done
echo "--> Creating containerd config template..."
cp "${CONTAINERD_DIR}/config.toml" "${CONTAINERD_DIR}/config.toml.tmpl"
# Append Kata configuration if it doesn't already exist in the file
if ! grep -q "kata-qemu" "${CONTAINERD_DIR}/config.toml.tmpl"; then
cat <<EOF >> "${CONTAINERD_DIR}/config.toml.tmpl"
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.kata-qemu]
  runtime_type = "io.containerd.kata.v2"
  privileged_without_host_devices = true
  pod_annotations = ["io.katacontainers.*"]

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.kata-qemu.options]
  ConfigPath = "/opt/kata/share/defaults/kata-containers/configuration-qemu.toml"
EOF
    echo "Kata configuration appended to template."
else
    echo "Kata configuration already exists in template, skipping append."
fi


echo "--> Restarting K3s to apply containerd template..."
systemctl restart k3s

# Wait for containerd to reload
sleep 5

echo "--> Verifying Containerd-kata Plumbing..."
if crictl info | grep -q "kata-qemu"; then
    echo "Containerd successfully loaded kata-qemu runtime."
else
    echo "ERROR: Containerd plumbing failed. kata-qemu not found in crictl info."
    exit 1
fi


echo "--> Applying infrastructure to k3s cluster..."
# ARTIFACT_REGISTRY_URL is "<region>-docker.pkg.dev/<project>/<repo>" - the
# registry hostname docker needs is just the part before the first slash.
ARTIFACT_REGISTRY_URL=$(grep -m1 '^ARTIFACT_REGISTRY_URL=' /root/myapp/.env | cut -d= -f2-)
ARTIFACT_REGISTRY_HOSTNAME="${ARTIFACT_REGISTRY_URL%%/*}"
# This startup script re-runs on every boot, so these have to be
# re-apply-safe rather than plain `create` (which fails with AlreadyExists
# on the 2nd+ run and, under `set -e`, would abort before ever reaching
# `kubectl apply -f k3s.yaml` below).
kubectl create secret docker-registry gar-secret --docker-server="${ARTIFACT_REGISTRY_HOSTNAME}" --docker-username=_json_key --docker-password="$(cat /root/myapp/gar-key.json)" --docker-email=not-used@example.com --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap app-env --from-env-file=/root/myapp/.env --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f /root/myapp/k3s.yaml

echo "=========================================="
echo "Setup Complete! Cluster is ready for MicroVMs."
echo "Kata version: $(kata-runtime --version | head -n 1)"
echo "K3s version: $(k3s --version | head -n 1)"
echo "=========================================="
