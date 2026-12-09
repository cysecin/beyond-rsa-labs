#!/bin/bash
# Lab 6: users, databases and the payments table. Test-only passwords.
set -e
psql -v ON_ERROR_STOP=1 -U postgres <<SQL
CREATE USER keycloak PASSWORD 'lab6-kc-db-pass';
CREATE DATABASE keycloak OWNER keycloak;
CREATE USER bank PASSWORD 'lab6-bank-db-pass';
CREATE DATABASE bank OWNER bank;
CREATE USER replicator REPLICATION PASSWORD 'lab6-repl-pass';
SQL
psql -v ON_ERROR_STOP=1 -U bank -d bank <<SQL
CREATE TABLE payments (id bigserial PRIMARY KEY, payer text NOT NULL, payee text NOT NULL, amount numeric(12,2) NOT NULL, created timestamptz NOT NULL DEFAULT now());
SQL
