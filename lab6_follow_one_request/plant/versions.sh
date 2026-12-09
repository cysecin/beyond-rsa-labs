#!/bin/bash
# Lab 6 plant: what actually ran (read from the running containers).
x(){ docker exec "$1" sh -c "$2" 2>/dev/null | head -${3:-1}; }
echo "python image: $(x ot-plc 'python -c "import ssl,sys;print(sys.version.split()[0], ssl.OPENSSL_VERSION)"')"
echo "field stacks: $(x ot-plc 'pip list 2>/dev/null | grep -iE "^(pymodbus|c104|pyiec61850-ng|asyncua|paho-mqtt|pg8000) " | tr -s " " | tr "\n" ";"')"
echo "scada c104: $(x ot-scada 'pip show c104 | grep ^Version')"
echo "mosquitto: $(x ot-broker 'mosquitto -h | head -1')"
echo "node-red: $(x ot-nodered 'node -p "process.version+\" openssl \"+process.versions.openssl"') $(x ot-nodered 'grep -m1 "\"version\"" node_modules/node-red/package.json')"
echo "grafana: $(x ot-grafana 'grafana server -v')"
echo "historian: $(x ot-historian 'postgres --version') timescaledb $(x ot-historian "psql -U postgres -d plant -Atc \"select extversion from pg_extension where extname='timescaledb'\"")"
echo "historian ssl_groups: $(x ot-historian 'psql -U postgres -Atc "show ssl_groups"')"
echo "strongswan: $(x ot-gw-plant 'swanctl --version')"
echo "openssh (ews): $(x ot-ews 'ssh -V 2>&1')"
echo "haproxy (wrap run): $(x ot-cc-gw 'haproxy -v | head -1')"
echo "playwright chromium: $(x ot-operator 'ls -d /ms-playwright/chromium-* | head -1')"
