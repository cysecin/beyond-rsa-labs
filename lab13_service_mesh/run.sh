#!/usr/bin/env bash
# Lab 13: record every TLS handshake inside the cluster while the mesh sets up and carries a few requests.
# Usage: ./run.sh <label>   (label = A for Istio as shipped, B for COMPLIANCE_POLICY=pqc, ...)
set -u
L=$1; cd "$(dirname "$0")"; export KUBECONFIG=$PWD/kubeconfig
mkdir -p captures/$L logs/$L
docker rm -f cap13w cap13h >/dev/null 2>&1
# worker node: every pod link (sidecar mTLS on :80, ambient HBONE on :15008, xDS to istiod on :15012, kubelet and istiod to the API server)
docker run -d --name cap13w --net container:l13-worker -v $PWD/captures/$L:/cap nicolaka/netshoot:latest \
  tcpdump -i any -s 0 -U -w /cap/worker.pcap 'tcp' >/dev/null
# host: kubectl to the API server (kind publishes it on 127.0.0.1)
PORT=$(grep -o 'server: https://127.0.0.1:[0-9]*' kubeconfig | grep -o '[0-9]*$')
docker run -d --name cap13h --net host -v $PWD/captures/$L:/cap nicolaka/netshoot:latest \
  tcpdump -i lo -s 0 -U -w /cap/host.pcap "tcp port $PORT" >/dev/null
sleep 3
# ztunnel first (its own certificates and xDS from istiod), then new pods, so every handshake happens while we record
kubectl -n istio-system rollout restart ds/ztunnel >/dev/null; kubectl -n istio-system rollout status ds/ztunnel --timeout=180s >/dev/null
for ns in sc amb; do kubectl -n $ns rollout restart deploy/client deploy/server >/dev/null; done
for ns in sc amb; do kubectl -n $ns rollout status deploy/client --timeout=180s >/dev/null; kubectl -n $ns rollout status deploy/server --timeout=180s >/dev/null; done
sleep 8
for ns in sc amb; do
  for i in 1 2 3; do
    printf '%s request %s: ' $ns $i
    kubectl -n $ns exec deploy/client -c curl -- curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 http://server.$ns/
  done
done | tee logs/$L/requests.txt
# kubectl (Go) to the API server, and the kubelet reconnecting
kubectl version -o json > logs/$L/kubectl-version.json 2>&1
kubectl get nodes > /dev/null
docker exec l13-worker systemctl restart kubelet; sleep 10
# Envoy's TLS settings as istiod sent them (sidecar), and ztunnel's environment
kubectl -n sc exec deploy/client -c istio-proxy -- pilot-agent request GET config_dump > logs/$L/envoy-config-dump.json 2>/dev/null
kubectl -n istio-system get ds ztunnel -o jsonpath='{.spec.template.spec.containers[0].env}' > logs/$L/ztunnel-env.json
kubectl -n sc exec deploy/client -c istio-proxy -- pilot-agent request GET server_info > logs/$L/envoy-server-info.json 2>/dev/null
kubectl -n istio-system get deploy istiod -o jsonpath='{.spec.template.spec.containers[0].env}' > logs/$L/istiod-env.json
sleep 2; docker rm -f cap13w cap13h >/dev/null
ls -la captures/$L
