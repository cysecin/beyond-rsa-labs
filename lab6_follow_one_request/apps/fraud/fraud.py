# Lab 6 "fraud" scoring (Python): Kafka payment.created (TLS) -> score -> Valkey (TLS).
import json, os, ssl, sys, time
from confluent_kafka import Consumer, libversion
import valkey

print("fraud: python", sys.version.split()[0], ssl.OPENSSL_VERSION, "| librdkafka", libversion()[0], flush=True)
c = Consumer({
    "bootstrap.servers": os.environ["KAFKA"], "security.protocol": "SSL", "ssl.ca.location": "/certs/ca.crt",
    "group.id": "fraud", "auto.offset.reset": "earliest",
    **({"ssl.curves.list": os.environ["KAFKA_CURVES"]} if os.environ.get("KAFKA_CURVES") else {}),
})
c.subscribe(["payment.created"])
v = valkey.Valkey(host=os.environ["VALKEY_HOST"], port=6380, ssl=True, ssl_ca_certs="/certs/ca.crt")
while True:
    m = c.poll(1.0)
    if m is None or m.error():
        continue
    ev = json.loads(m.value())
    score = min(99, int(float(ev["amount"])) % 100)
    v.set(f"fraud:{ev['id']}", json.dumps({"score": score, "at": time.time()}), ex=86400)
    print("scored", ev["id"], score, flush=True)
