#!/bin/sh
# Copy the TLS key with the permissions PostgreSQL insists on, then start the stock TimescaleDB entrypoint.
install -d -o postgres -g postgres /etc/pgtls
install -o postgres -g postgres -m 600 /certs/plant.key /etc/pgtls/plant.key
install -o postgres -g postgres -m 644 /certs/plant-chain.crt /etc/pgtls/plant.crt
exec docker-entrypoint.sh postgres -c ssl=on -c ssl_cert_file=/etc/pgtls/plant.crt -c ssl_key_file=/etc/pgtls/plant.key \
  -c hba_file=/etc/postgresql/pg_hba.conf -c listen_addresses='*' "$@"
