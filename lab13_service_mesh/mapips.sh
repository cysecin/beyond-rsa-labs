#!/usr/bin/env bash
# Lab 13: map pod and service IPs to names for a run (call right after ./run.sh <label>)
L=$1; cd "$(dirname "$0")"; export KUBECONFIG=$PWD/kubeconfig
kubectl get pods -A -o json > logs/$L/pods.json; kubectl get svc -A -o json > logs/$L/svcs.json
python3 -I - "$PWD/logs/$L" <<'PY'
import json, sys
d = sys.argv[1]; m = {}
for p in json.load(open(d + "/pods.json"))["items"]:
    ip = p["status"].get("podIP"); ns = p["metadata"]["namespace"]; n = p["metadata"]["name"]
    if ip and ip not in ("172.19.0.2", "172.19.0.3"):
        m[ip] = ns + "/" + (n.rsplit("-", 2)[0] if ns in ("sc", "amb", "gw") else n)
for s in json.load(open(d + "/svcs.json"))["items"]:
    ip = s["spec"].get("clusterIP")
    if ip and ip != "None": m[ip] = "svc:" + s["metadata"]["namespace"] + "/" + s["metadata"]["name"]
m.update({"172.19.0.2": "node:control-plane", "172.19.0.3": "node:worker", "127.0.0.1": "host"})
json.dump(m, open(d + "/ips.json", "w"), indent=1)
PY
