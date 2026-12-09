"""Lab 6 plant: the historian collector. Subscribes to plant/# on the MQTT broker (TLS) and writes every reading to
the TimescaleDB historian over TLS (pg8000, pure Python, so both links use the image's OpenSSL 3.5.9)."""
import os, ssl, time
import paho.mqtt.client as mqtt
import pg8000.native

ctx = ssl.create_default_context(cafile="/certs/ca.crt")
db = None
while db is None:
    try:
        db = pg8000.native.Connection(user="collector", password="lab6-collector-db-pass", host=os.environ["DB_HOST"],
                                      database="plant", ssl_context=ctx)
    except Exception as e:
        print("waiting for the historian:", repr(e)[:120], flush=True); time.sleep(3)
print("historian connected", flush=True)
count = 0


def on_message(cl, ud, msg):
    global count
    try:
        db.run("INSERT INTO readings (topic, value) VALUES (:t, :v)", t=msg.topic, v=float(msg.payload))
        count += 1
        if count % 20 == 1:
            print(f"stored {count} readings", flush=True)
    except Exception as e:
        print("insert failed:", repr(e)[:120], flush=True)


h, p = os.environ["BROKER"].rsplit(":", 1)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="historian-collector")
c.tls_set(ca_certs="/certs/ca.crt", certfile="/certs/plant-chain.crt", keyfile="/certs/plant.key")
c.on_connect = lambda cl, ud, fl, rc, pr: (print("broker connected", rc, flush=True), cl.subscribe("plant/#", qos=1))
c.on_message = on_message
while True:
    try:
        c.connect(h, int(p)); break
    except Exception as e:
        print("waiting for the broker:", repr(e)[:120], flush=True); time.sleep(3)
c.loop_forever()
