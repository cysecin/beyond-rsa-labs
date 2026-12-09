"""Lab 6 plant: an IIoT sensor (tank level) with its own cellular link, publishing to the control room's MQTT broker
over TLS every second for POLL_SECONDS. Python paho-mqtt on OpenSSL 3.5.9."""
import json, math, os, time
import paho.mqtt.client as mqtt
N = int(os.environ.get("POLL_SECONDS", "45")); h, p = os.environ["BROKER"].rsplit(":", 1)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="tank-level-1")
c.tls_set(ca_certs="/certs/ca.crt")
n = 0
c.connect(h, int(p)); c.loop_start()
for i in range(N):
    if c.publish("plant/tank1/level_m", str(round(4 + 0.3 * math.sin(i / 10), 2)), qos=1).wait_for_publish(5) is None:
        n += 1
    time.sleep(1)
c.loop_stop(); c.disconnect()
print(json.dumps({"sensor": "tank-level-1", "published": n, "broker": os.environ["BROKER"]}), flush=True)
