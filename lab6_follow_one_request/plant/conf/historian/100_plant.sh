#!/bin/sh
# Lab 6 plant historian: users, database and the readings hypertable. Test-only passwords.
set -e
psql -v ON_ERROR_STOP=1 -U postgres <<SQL
CREATE USER collector PASSWORD 'lab6-collector-db-pass';
CREATE USER grafana PASSWORD 'lab6-grafana-db-pass';
CREATE DATABASE plant OWNER collector;
SQL
psql -v ON_ERROR_STOP=1 -U postgres -d plant <<SQL
CREATE EXTENSION IF NOT EXISTS timescaledb;
CREATE TABLE readings (time timestamptz NOT NULL DEFAULT now(), topic text NOT NULL, value double precision);
SELECT create_hypertable('readings', 'time');
ALTER TABLE readings OWNER TO collector;
GRANT CONNECT ON DATABASE plant TO grafana;
GRANT SELECT ON readings TO grafana;
SQL
