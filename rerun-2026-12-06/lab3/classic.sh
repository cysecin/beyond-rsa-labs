#!/bin/sh
# Lab #3 re-run: a classical-only server for check 01. nginx and OpenSSL exactly as Ubuntu 24.04 LTS ships them (its
# own nginx.conf); one added site holds only a TLS listener on 443 and the lab's classical chain.
rm -f /etc/nginx/sites-enabled/default   # the stock example site listens on [::]:80, which fails without IPv6 here
cat > /etc/nginx/conf.d/lab.conf <<'C'
server { listen 443 ssl; server_name classic.lab.test;
         ssl_certificate /lab/work/EC-P384CA/chain.crt; ssl_certificate_key /lab/work/EC-P384CA/leaf.key;
         location / { return 200 "ok classic\n"; } }
C
exec nginx -g 'daemon off;'
