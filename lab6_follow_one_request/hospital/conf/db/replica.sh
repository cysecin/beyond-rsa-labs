#!/bin/bash
# Disaster-recovery site: copy the records database over TLS (pg_basebackup), then follow it as a streaming standby.
set -e
install -d -o postgres -g postgres /etc/pgtls
install -o postgres -g postgres -m 600 /certs/hospital.key /etc/pgtls/hospital.key
install -o postgres -g postgres -m 644 /certs/hospital-chain.crt /etc/pgtls/hospital.crt
if [ ! -s "$PGDATA/PG_VERSION" ]; then
  install -d -o postgres -g postgres -m 700 "$PGDATA"
  until gosu postgres pg_basebackup -d "host=hapi-db.wan.hospital.test user=replicator password=lab6-hosp-repl-pass sslmode=verify-full sslrootcert=/certs/ca.crt" -D "$PGDATA" -R -X stream; do
    echo "waiting for primary"; sleep 3; rm -rf "$PGDATA"/*; done
fi
echo "dr copy done"
exec gosu postgres postgres -c ssl=on -c ssl_cert_file=/etc/pgtls/hospital.crt -c ssl_key_file=/etc/pgtls/hospital.key \
  -c hba_file=/etc/postgresql/pg_hba.conf -c listen_addresses='*' "$@"
