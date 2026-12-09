#!/bin/bash
# Lab 6: fetch libraries and build the custom pieces. Packages come from the public registries; nothing secret.
set -uo pipefail
W=$HOME/work/lab6; L=$W/logs; mkdir -p $L $W/build
log(){ echo "[$(date -u +%H:%M:%S)] $*"; }
ok(){ if [ $1 -eq 0 ]; then log "OK   $2"; else log "FAIL $2 (see $L/$3.log)"; fi; }

# 1. Caddy with the Coraza WAF and the OWASP Core Rule Set (same Caddy and Go as the official caddy:2 image)
( export GOTOOLCHAIN=go1.27.3 CGO_ENABLED=0; cd $W/build && go install github.com/caddyserver/xcaddy/cmd/xcaddy@latest &&
  $(go env GOPATH)/bin/xcaddy build v2.11.9 --with github.com/corazawaf/coraza-caddy/v2 --output $W/build/caddy-coraza ) > $L/caddy.log 2>&1
ok $? "caddy + coraza" caddy

# 2. Go notifications service
( export GOTOOLCHAIN=go1.27.3 CGO_ENABLED=0; cd $W/apps/notifications && go mod tidy && go build -trimpath -o $W/build/notifications . ) > $L/notifications.log 2>&1
ok $? "notifications (Go)" notifications

# 3. wireguard-go (the image has no WireGuard kernel module here)
( export GOTOOLCHAIN=go1.27.3 CGO_ENABLED=0; mkdir -p $W/build/wggo && cd $W/build/wggo &&
  GOBIN=$W/build go install golang.zx2c4.com/wireguard@latest ) > $L/wggo.log 2>&1
ok $? "wireguard-go" wggo

# 4. Java payments: jars from Maven Central (SHA-1 checked), then compile in the JDK 25 image
mvn_get(){ local g=$1 a=$2 v=$3 p jar; p="${g//.//}/$a/$v/$a-$v.jar"; jar=$W/build/payments-lib/$a-$v.jar
  [ -f "$jar" ] && return 0
  for i in 1 2 3 4; do for base in https://repo1.maven.org/maven2 https://repo.maven.apache.org/maven2; do
    curl -sSfL -o "$jar.tmp" "$base/$p" && [ "$(sha1sum < "$jar.tmp" | cut -c1-40)" = "$(curl -sSfL "$base/$p.sha1" | cut -c1-40)" ] && mv "$jar.tmp" "$jar" && return 0
  done; sleep $((i*10)); done; return 1; }
( mkdir -p $W/build/payments-lib && mvn_get org.postgresql postgresql 42.7.15 && mvn_get org.apache.kafka kafka-clients 4.1.0 &&
  mvn_get com.rabbitmq amqp-client 5.38.0 && mvn_get org.slf4j slf4j-api 2.0.17 && mvn_get org.slf4j slf4j-simple 2.0.17 &&
  mvn_get org.lz4 lz4-java 1.8.0 && mvn_get org.xerial.snappy snappy-java 1.1.10.7 &&
  mkdir -p $W/build/payments && cp $W/apps/payments/Payments.java $W/build/payments/ &&
  docker run --rm -v $W/build:/b -w /b/payments mcr.microsoft.com/openjdk/jdk:25-ubuntu javac -cp "/b/payments-lib/*" Payments.java ) > $L/payments.log 2>&1
ok $? "payments (Java)" payments

# 5. Node accounts + Playwright driver (pure JavaScript packages)
( cd $W/apps/accounts && npm init -y >/dev/null && npm install --no-audit --no-fund redis@5 ) > $L/accounts.log 2>&1
ok $? "accounts (Node)" accounts
( cd $W/apps/visitors && npm init -y >/dev/null && npm install --no-audit --no-fund playwright-core@1.65.2 ) > $L/visitors.log 2>&1
ok $? "visitors (Playwright)" visitors

# 6. Python packages (fraud: Kafka + Valkey clients; partner mail server)
( python3 -m pip install --quiet --target $W/build/py-fraud confluent-kafka valkey &&
  python3 -m pip install --quiet --target $W/build/py-mx aiosmtpd ) > $L/python.log 2>&1
ok $? "python packages" python

# 7. .NET reporting job: restore, then publish. Behind an HTTPS proxy, HTTPS_PROXY and NO_PROXY pass through;
#    if the proxy inspects TLS, set PROXY_CA to its CA file.
( mkdir -p $W/build/reporting-src && cp $W/apps/reporting/Program.cs $W/apps/reporting/Reporting.csproj $W/build/reporting-src/ &&
  docker run --rm --network host -e HTTPS_PROXY -e HTTP_PROXY="${HTTP_PROXY:-$HTTPS_PROXY}" -e NO_PROXY \
    ${PROXY_CA:+-e SSL_CERT_FILE=/ca-bundle.crt -v "$PROXY_CA":/ca-bundle.crt:ro} -e DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    -v $W/build/reporting-src:/src -w /src mcr.microsoft.com/dotnet/sdk:10.0 dotnet publish -c Release -o /src/out --nologo ) > $L/reporting.log 2>&1
ok $? "reporting (.NET)" reporting
log "build done"
