#!/bin/sh
# Runs in the client's network namespace: send the client's TLS traffic through the shaper (queue 7), then shape it.
# Usage: shaper.sh <normal|delay|drop|reorder|mtu1280> [delay]
MODE=$1; DELAY=${2:-200ms}
iptables -F OUTPUT
ip link set dev eth0 mtu 1500
if [ "$MODE" = mtu1280 ]; then ip link set dev eth0 mtu 1280; MODE=normal; fi
iptables -A OUTPUT -p tcp -m multiport --dports 443,8441,8442,3141,3142 -j NFQUEUE --queue-num 7 --queue-bypass
exec /lab/tools/lab7 shaper -queue 7 -mode "$MODE" -delay "$DELAY"
