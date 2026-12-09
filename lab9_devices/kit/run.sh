#!/bin/bash
# CysecIn Lab 9 on the Mac: make the lab certificate, start and stop the listener, show what it recorded.
#   bash run.sh check | cert | start | status | summary | stop
# Everything stays in this folder: private/ holds the lab key (never share it), results/ the recordings.
# It changes no system setting: the firewall lines only read its state.
cd "$(dirname "$0")" || exit 1
NODE=$(command -v node)
if [ -z "$NODE" ] && [ -s "$HOME/.nvm/nvm.sh" ]; then . "$HOME/.nvm/nvm.sh" >/dev/null 2>&1; NODE=$(command -v node); fi
OSSL=/opt/homebrew/bin/openssl; [ -x "$OSSL" ] || OSSL=$(command -v openssl)
IP=$(ipconfig getifaddr en0 2>/dev/null)
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
running() { [ -s listener.pid ] && kill -0 "$(cat listener.pid)" 2>/dev/null; }
case "$1" in
  check)
    echo "node: ${NODE:-missing} $("$NODE" -p 'process.version + " OpenSSL " + process.versions.openssl' 2>/dev/null)"
    codesign -dv "$NODE" 2>&1 | grep -E 'Authority=|TeamIdentifier=' | head -3
    echo "LAN address (en0): ${IP:-none}"
    echo "firewall: $($FW --getglobalstate 2>&1 | tr '\n' ' ')| $($FW --getstealthmode 2>&1 | tr '\n' ' ')| $($FW --getallowsigned 2>&1 | tr '\n' ' ')"
    $FW --getappblocked "$NODE" 2>&1 | head -2
    echo "ports 9441-9480 already in use:"; lsof -nP -iTCP:9441-9480 -sTCP:LISTEN 2>/dev/null | tail -n +2
    df -h / | tail -1 ;;
  cert)
    mkdir -p private && chmod 700 private
    "$OSSL" ecparam -name prime256v1 -genkey -noout -out private/key.pem && chmod 600 private/key.pem
    printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=CysecIn Lab 9\n[ext]\nbasicConstraints=CA:FALSE\nsubjectAltName=IP:127.0.0.1%s\n' "${IP:+,IP:$IP}" > private/req.cnf
    "$OSSL" req -x509 -new -key private/key.pem -out private/cert.pem -days 7 -config private/req.cnf
    "$OSSL" x509 -in private/cert.pem -noout -subject -enddate ;;
  start)
    [ -s private/cert.pem ] || { echo "make the certificate first: bash run.sh cert"; exit 1; }
    if running; then echo "already running, pid $(cat listener.pid)"; exit 0; fi
    mkdir -p results
    nohup "$NODE" hellomirror.mjs --cert private/cert.pem --key private/key.pem --map ports.csv --out results >> results/listener.log 2>&1 &
    echo $! > listener.pid; sleep 2; tail -3 results/listener.log ;;
  status)
    if running; then echo "running, pid $(cat listener.pid)"; else echo "not running"; fi
    running && lsof -nP -a -p "$(cat listener.pid)" -iTCP -sTCP:LISTEN 2>/dev/null | tail -n +2 | wc -l | xargs echo "listening ports:"
    $FW --listapps 2>/dev/null | grep -i -A1 '/node' | head -4
    echo "self test over the LAN address:"; /usr/bin/curl -sk -m 5 "https://${IP:-127.0.0.1}:9479/" | sed -n '1,6p' ;;
  summary)
    grep '^#' results/listener.log ;;
  stop)
    if running; then kill "$(cat listener.pid)" && echo "stopped"; else echo "was not running"; fi; rm -f listener.pid ;;
  *) echo "usage: bash run.sh check | cert | start | status | summary | stop" ;;
esac
