#!/bin/sh
# Inside a build container: the exact packages this distribution ships.
. /etc/os-release
if command -v dpkg-query >/dev/null; then
  PKG="$(dpkg-query -W -f '${Package} ${Version}\n' nginx nginx-core apache2 openssl libssl3 libssl3t64 2>/dev/null | tr '\n' ';')"; A=apache2
else PKG="$(rpm -q nginx httpd mod_ssl openssl openssl-libs | tr '\n' ';') crypto-policy $(update-crypto-policies --show 2>/dev/null)"; A=httpd; fi
echo "$PRETTY_NAME | $(nginx -v 2>&1) | $($A -v | head -1) | $(openssl version) | $PKG" > /lts/out/version_$1.txt
