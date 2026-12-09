#!/bin/sh
# Lab 6 plant remote-access VPN (WireGuard, userspace wireguard-go). $1 = this side (hq|laptop).
# Keys are made fresh in /shared at the first start; test-only.
set -e
cd /shared
[ -f hq.key ] || { umask 077; wg genkey > hq.key; wg pubkey < hq.key > hq.pub; wg genkey > laptop.key; wg pubkey < laptop.key > laptop.pub; chmod 644 *.pub; }
# Settings run (WG_PSK=1): WireGuard's own post-quantum option, a pre-shared key mixed into the handshake. It only
# helps if the key reaches both ends offline; here both read it from the shared volume, which stands in for that.
[ "${WG_PSK:-0}" = 1 ] && [ ! -f psk ] && { umask 077; wg genpsk > psk; }
PSK=""; [ "${WG_PSK:-0}" = 1 ] && PSK="preshared-key /shared/psk"
me=$1; [ $me = hq ] && peer=laptop || peer=hq
[ $me = hq ] && { addr=10.99.0.1/24; paddr=10.99.0.2/32; } || { addr=10.99.0.2/24; paddr=10.99.0.1/32; }
WG_I_PREFER_BUGGY_USERSPACE_TO_POLISHED_KMOD=1 wireguard-go wg0
wg set wg0 listen-port 51820 private-key /shared/$me.key
if [ $me = laptop ]; then
  ep=$(getent hosts wg-plant.wan.plant.test | awk '{print $1}')
  wg set wg0 peer $(cat $peer.pub) $PSK allowed-ips $paddr endpoint $ep:51820
else
  wg set wg0 peer $(cat $peer.pub) $PSK allowed-ips $paddr
fi
ip address add $addr dev wg0
ip link set wg0 up
echo "wg0 up on $me (pre-shared key: ${WG_PSK:-0})"
