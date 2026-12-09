#!/bin/sh
# Squid's network namespace: send client traffic for 8441/8442 to Squid's intercepting ports, and Squid's own
# outgoing connections (user proxy, uid 13) on to the site.
iptables -t nat -A PREROUTING -p tcp --dport 8441 -j REDIRECT --to-ports 3129
iptables -t nat -A PREROUTING -p tcp --dport 8442 -j REDIRECT --to-ports 3130
iptables -t nat -A OUTPUT -p tcp -d 172.29.27.20 -m multiport --dports 8441,8442 -m owner --uid-owner 13 -j DNAT --to-destination 172.29.27.10
iptables -t nat -S
sleep infinity
