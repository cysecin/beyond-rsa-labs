#!/usr/bin/env bash
# Lab 12 loss test: the same calls with 0%, 10% and 20% of UDP packets dropped at random inside the call container.
# This VM's kernel has no netem, so an iptables "statistic" rule drops packets as they ARRIVE on loopback (INPUT).
# Dropping on arrival is silent, like real loss. (Dropping on OUTPUT is not: the sender gets EPERM, and Firefox
# treats that as a fatal socket error. That first attempt is kept in logs/invalid_eperm/ and is not a result.)
# A counting rule before the drop rule records how many packets arrived and how many were dropped.
# Configs: Firefox as shipped (classical), Firefox with media.webrtc.send_mlkem_keyshare (hybrid), Chromium (hybrid).
cd "$(dirname "$0")"
T=${TRIALS:-15}
nt() { docker run --rm --net container:l12-pw --cap-add NET_ADMIN nicolaka/netshoot:latest sh -c "$1"; }
one() { # label, env...
  local label=$1; shift
  nt "iptables -Z INPUT" >/dev/null
  docker exec -w /lab/node -e LABEL=$label -e TRIALS=$T "$@" l12-pw timeout 1500 node calls12.js | tail -1
  nt "iptables -L INPUT -v -n -x" | awk -v l=$label '/udp/ {$1=$1; print l": "$0}' | tee -a logs/loss-counters.txt
}
: > logs/loss-counters.txt
for loss in 0 10 20; do
  p=$(python3 -c "print($loss/100)")
  nt "iptables -F OUTPUT; iptables -F INPUT; iptables -A INPUT -i lo -p udp; if [ $loss -gt 0 ]; then iptables -A INPUT -i lo -p udp -m statistic --mode random --probability $p -j DROP; fi; iptables -S INPUT"
  one L$loss-ffdefault -e PAIRS='firefox>firefox'
  one L$loss-ffshare -e FFSHARE=on -e PAIRS='firefox>firefox'
  one L$loss-chromium -e PAIRS='chromium>chromium'
done
nt "iptables -F INPUT; iptables -F OUTPUT; iptables -S"
