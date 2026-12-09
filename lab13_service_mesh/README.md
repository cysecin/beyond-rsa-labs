# Lab 13: service mesh and Kubernetes control plane

Every TLS handshake inside a small Kubernetes cluster running Istio, captured while the mesh restarts and serves
requests: as shipped, and with each post-quantum setting Istio documents.

## Run it

Needs Docker, kind, kubectl, the `nicolaka/netshoot` image (tcpdump and tshark) and the `istio/istioctl:1.32.1` image.

```sh
kind create cluster --name l13 --config kind.yaml --image kindest/node:v1.34.0 --kubeconfig kubeconfig
# Gateway API CRDs v1.6.1 (standard channel), then load the Istio 1.32.1 images (distroless variant) into both nodes
docker run --rm --network host -v $PWD/kubeconfig:/kc:ro -v $PWD/manifests:/m:ro -e KUBECONFIG=/kc \
  istio/istioctl:1.32.1 install -y -f /m/istio-default.yaml
kubectl apply -f manifests/workloads.yaml
# a test CA and gateway certificate in certs/ (openssl: ECDSA P-384 CA, P-256 server key), as secret gw/edge-cert
kubectl apply -f manifests/gateway.yaml
./run.sh A && ./mapips.sh A && ./gwtest.sh A
```

Then repeat with `istio-pqc.yaml` (run B), `istio-ztunnel-only.yaml` (C) and `istio-pqc-tlsdefaults.yaml` (D).

| File | What it does |
|---|---|
| `kind.yaml` | The cluster. `restrict_oom_score_adj` and cgroupfs are there only because the lab machine's kernel would not let containers lower `oom_score_adj` |
| `manifests/` | Istio settings per run, the workloads, the gateway |
| `run.sh` | Records every TLS handshake while ztunnel and the workloads restart and serve 3 requests per namespace |
| `mapips.sh` | Maps pod and service addresses to names for that run |
| `gwtest.sh` | OpenSSL 3.0 and 3.5 clients fetch the page through the gateway |

Output lands in `logs/<run>/` and `captures/<run>/`.
