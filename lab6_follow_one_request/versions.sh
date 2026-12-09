#!/bin/bash
# Lab 6: product and TLS library versions inside each running container.
v(){ printf '%-22s ' "$1"; shift; docker exec "$@" 2>&1 | tr '\n' ' ' | tr -s ' ' | head -c 400; echo; }
v l6-cdn l6-cdn sh -c 'traffic_server -V 2>&1 | grep -o "Traffic Server [0-9.]*" | head -1; openssl version'
v l6-waf l6-waf sh -c 'caddy version; caddy build-info | grep -E "^go|coraza/v3|coraza-coreruleset"'
v l6-authelia l6-authelia sh -c 'authelia --version; authelia build-info 2>/dev/null | grep -i "go version"'
v l6-lb l6-lb sh -c 'haproxy -v | head -1; haproxy -vv | grep "SSL library version"'
v l6-kong l6-kong sh -c 'kong version; /usr/local/openresty/nginx/sbin/nginx -V 2>&1 | grep -o "built with OpenSSL [^ ]*"'
v l6-payments-envoy l6-payments sh -c 'java -version 2>&1 | head -1'
v envoy-sidecars l6-payments-envoy envoy --version
v l6-accounts l6-accounts node -p '"node "+process.version+" openssl "+process.versions.openssl'
v l6-keycloak l6-keycloak sh -c 'java -version 2>&1 | head -2; ls /opt/keycloak/lib/lib/main | grep -o "keycloak-core-[0-9.]*" | head -1'
printf '%-22s ' l6-notifications; docker logs l6-notifications 2>&1 | grep -o "notifications: go[0-9.]*" | head -1  # static Go binary
v l6-postfix l6-postfix sh -c 'postconf -h mail_version; openssl version; postconf -h tls_eecdh_auto_curves'
v l6-postgres l6-postgres sh -c 'postgres --version; openssl version; psql -U postgres -tAc "show ssl_groups"'
v l6-pg-dr l6-pg-dr sh -c 'postgres --version'
v l6-valkey l6-valkey sh -c 'valkey-server --version; dpkg -l libssl3t64 2>/dev/null | tail -1'
v l6-kafka l6-kafka sh -c 'java -version 2>&1 | head -2; ls /opt/kafka/libs | grep -o "^kafka_[0-9.-]*" | head -1'
v l6-rabbitmq l6-rabbitmq sh -c 'rabbitmq-diagnostics -q server_version 2>/dev/null; erl -noshell -eval "io:format(\"OTP ~s ~p~n\",[erlang:system_info(otp_release),crypto:info_lib()]),halt()."'
v l6-fraud l6-fraud python -c 'import ssl,sys,confluent_kafka as k; print(sys.version.split()[0], ssl.OPENSSL_VERSION, "confluent-kafka", k.version(), "librdkafka", k.libversion()[0])'
v l6-reporting l6-reporting sh -c 'dotnet --list-runtimes | tail -1; dpkg -l libssl3t64 libssl3 2>/dev/null | grep ^ii | tr -s " " | cut -d" " -f2,3; ls /app | grep -iE "^(Npgsql|Renci)"'
v l6-partner-mx l6-partner-mx python -c 'import ssl,sys; print(sys.version.split()[0], ssl.OPENSSL_VERSION)'
v l6-core-sftp l6-core-sftp sh -c 'ssh -V 2>&1'
v l6-gw-hq l6-gw-hq sh -c '/usr/libexec/ipsec/charon --version 2>&1 | head -1; openssl version'
v l6-wg-hq l6-wg-hq sh -c 'wireguard-go --version 2>&1 | head -1'
v l6-visitor-chromium l6-visitor-chromium sh -c 'ls /ms-playwright | tr "\n" " "'
v l6-partner-api l6-partner-api sh -c 'curl --version | head -1'
