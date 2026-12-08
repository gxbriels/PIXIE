#!/usr/bin/env bash
# =============================================================================
# start-testbed.sh — Sobe (ou religa) o testbed completo do projeto
#   Minikube (kvm2 + Flannel) -> Online Boutique fixada (v0.10.7) -> ajustes p/ VM de 4 GB
# Pré-requisitos: Passos 1 a 3 e 5 do installation.md (KVM/libvirt, kubectl, minikube, px)
# Uso: ./testbed/start-testbed.sh
# =============================================================================
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/testbed.env"

echo ">> Rede do host (encaminhamento IPv4 e libvirt)"
export LIBVIRT_DEFAULT_URI="qemu:///system"
sudo virsh net-start default 2>/dev/null || true
sudo sysctl -w net.ipv4.ip_forward=1 >/dev/null
sudo iptables -P FORWARD ACCEPT
sudo iptables -C FORWARD -i virbr0 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD 1 -i virbr0 -j ACCEPT
sudo iptables -C FORWARD -o virbr0 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD 1 -o virbr0 -j ACCEPT

echo ">> Cluster Minikube ($PROFILE)"
if minikube profile list 2>/dev/null | grep -q "$PROFILE"; then
  minikube start -p "$PROFILE"
else
  minikube start -p "$PROFILE" --driver=kvm2 --cni=flannel --cpus="$CPUS" --memory="$MEMORY"
fi
kubectl config use-context "$PROFILE"
minikube addons enable metrics-server -p "$PROFILE" >/dev/null

echo ">> Online Boutique (manifesto fixado em testbed/kubernetes-manifests.yaml)"
kubectl create namespace "$NAMESPACE" 2>/dev/null || true
kubectl apply -n "$NAMESPACE" -f "$DIR/kubernetes-manifests.yaml" >/dev/null
kubectl set resources deployment --all -n "$NAMESPACE" --requests=cpu="$REQ_CPU",memory="$REQ_MEM" >/dev/null

echo ">> Aguardando os pods (até 5 min)"
kubectl wait --for=condition=available deployment --all -n "$NAMESPACE" --timeout=300s || true
kubectl get pods -n "$NAMESPACE"

echo
echo ">> Pixie: se ainda não estiver implantado, rode: px deploy --cluster_name=$PROFILE"
px get viz 2>/dev/null || true
