#!/bin/bash
# Starts the two gRPC servers with their libraries' default settings: grpc-go (lab8 grpcsrv) at grpc-go.lab8.test
# (172.29.28.16) and grpc-java 1.86.0 at grpc-java.lab8.test (172.29.28.17). Build grpcjava/ with Maven first.
cd "$(dirname "$0")/.."
docker rm -f l8-grpcgo l8-grpcjava >/dev/null 2>&1
docker run -d --name l8-grpcgo --net lab8 --ip 172.29.28.16 -v $PWD/tools:/t:ro -v $PWD/certs:/certs:ro alpine:3.22 /t/lab8 grpcsrv
docker run -d --name l8-grpcjava --net lab8 --ip 172.29.28.17 -v $PWD/grpcjava/target:/g:ro -v $PWD/certs:/certs:ro \
  mcr.microsoft.com/openjdk/jdk:25-ubuntu java -cp "/g/classes:/g/lib/*" Lab8Grpc server
