#!/bin/sh
# Pull every pinned image through the Docker Hub mirror and tag it with its plain name.
pull(){ src="mirror.gcr.io/$1"; docker pull -q "$src" >/dev/null 2>&1 && docker tag "$src" "$2" && echo "ok   $2" || echo "FAIL $2"; }
pull library/nginx:1.31.10 nginx:1.31.10 &
pull library/nginx:1.30.8 nginx:1.30.8 &
pull library/httpd:2.4.71 httpd:2.4.71 &
pull library/haproxy:3.5.0 haproxy:3.5.0 &
pull library/haproxy:3.4.9 haproxy:3.4.9 &
pull envoyproxy/envoy:v1.40.2 envoyproxy/envoy:v1.40.2 &
pull library/caddy:2.11.9 caddy:2.11.9 &
pull library/node:26.14.0-slim node:26.14.0-slim &
pull library/node:24.23.0-slim node:24.23.0-slim &
pull library/tomcat:11.0.29-jdk25-temurin-noble tomcat:11.0.29-jdk25-temurin-noble &
pull library/python:3.15.2-slim python:3.15.2-slim &
wait
