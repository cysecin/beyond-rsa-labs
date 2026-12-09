#!/bin/sh
# Runs in each Ubuntu LTS image built by build_images.sh. Everything as the distribution ships it (its nginx.conf, its
# Apache ssl module settings); one added site per server holds only a TLS listener and the test certificate.
rm -f /etc/nginx/sites-enabled/default   # the stock example site listens on [::]:80, which fails without IPv6 in a container
cat > /etc/nginx/conf.d/lab.conf <<'C'
server { listen 8443 ssl; server_name lab; ssl_certificate /lts/work/srv.crt; ssl_certificate_key /lts/work/srv.key;
         location / { return 200 "accepted\n"; } }
C
a2enmod -q ssl >/dev/null 2>&1
cat > /etc/apache2/sites-available/lab.conf <<'C'
Listen 9443
<VirtualHost *:9443>
  SSLEngine on
  SSLCertificateFile /lts/work/srv.crt
  SSLCertificateKeyFile /lts/work/srv.key
</VirtualHost>
C
a2ensite -q lab >/dev/null 2>&1
nginx -g 'daemon off;' &
. /etc/apache2/envvars; mkdir -p "$APACHE_RUN_DIR" "$APACHE_LOCK_DIR" "$APACHE_LOG_DIR"; apache2 -DFOREGROUND &
sleep 2; touch /tmp/up; wait
