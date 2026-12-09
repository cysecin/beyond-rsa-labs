"""Lab 6 plant: the SCADA master in the control room. One polling session per field link, kept open for
POLL_SECONDS (as a real master keeps its sessions), plus the values published to the plant's MQTT broker.
Targets come from the environment so the "wrap it" run can point them at the control-room gateway.
Prints one JSON line with the result of each link."""
import asyncio, json, os, socket, ssl, sys, threading, time

N = int(os.environ.get("POLL_SECONDS", "45"))
E = os.environ
res = {}


def tls_ctx():
    c = ssl.create_default_context(cafile="/certs/ca.crt")
    c.load_cert_chain("/certs/plant-chain.crt", "/certs/plant.key")
    return c


def hp(t):
    h, p = t.rsplit(":", 1)
    return h, int(p)


async def modbus(name, target, tls):
    from pymodbus.client import AsyncModbusTcpClient, AsyncModbusTlsClient
    h, p = hp(target)
    r = res[name] = {"target": target, "tls": tls, "reads": 0}
    try:
        c = AsyncModbusTlsClient(h, port=p, sslctx=tls_ctx()) if tls else AsyncModbusTcpClient(h, port=p)
        await c.connect()
        for i in range(N):
            rr = await c.read_holding_registers(0, count=3, device_id=1)
            if not rr.isError():
                r["reads"] += 1; r["last"] = {"speed_rpm": rr.registers[0], "flow_lps": rr.registers[1] / 10, "kpa": rr.registers[2]}
            if i == 3:
                w = await c.write_register(10, 1500, device_id=1); r["setpoint_written"] = not w.isError()
            await asyncio.sleep(1)
        c.close()
    except Exception as e:
        r["error"] = repr(e)[:200]


def iec104(target, tls):
    import c104
    h, p = hp(target)
    r = res["iec104"] = {"target": target, "tls": tls, "reads": 0}
    try:
        if tls:
            t = c104.TransportSecurity(validate=True, only_known=False)
            t.set_certificate(cert="/certs/plant-chain.crt", key="/certs/plant.key")
            t.set_ca_certificate(cert="/certs/ca.crt")
            t.set_version(min=c104.TlsVersion.TLS_1_2, max=c104.TlsVersion.TLS_1_3)
            cl = c104.Client(transport_security=t)
        else:
            cl = c104.Client()
        conn = cl.add_connection(ip=socket.gethostbyname(h), port=p, init=c104.Init.ALL)
        pt = conn.add_station(common_address=47).add_point(io_address=11, type=c104.Type.M_ME_NC_1)
        cl.start()
        for i in range(N):
            if conn.is_connected:
                if i % 5 == 0:
                    conn.interrogation(common_address=47)
                r["reads"] += 1; r["last_feeder_A"] = pt.value
            time.sleep(1)
        r["connected"] = conn.is_connected; cl.stop()
    except Exception as e:
        r["error"] = repr(e)[:200]


def mms(target, tls):
    from pyiec61850 import pyiec61850 as iec
    h, p = hp(target)
    r = res["mms"] = {"target": target, "tls": tls, "reads": 0}
    try:
        if tls:
            cfg = iec.TLSConfiguration_create()
            iec.TLSConfiguration_setClientMode(cfg)
            iec.TLSConfiguration_setOwnCertificateFromFile(cfg, "/certs/plant.crt")
            iec.TLSConfiguration_setOwnKeyFromFile(cfg, "/certs/plant.key", None)
            iec.TLSConfiguration_addCACertificateFromFile(cfg, "/certs/ca.crt")
            iec.TLSConfiguration_setChainValidation(cfg, True)
            iec.TLSConfiguration_setAllowOnlyKnownCertificates(cfg, False)
            iec.TLSConfiguration_setMinTlsVersion(cfg, iec.TLS_VERSION_TLS_1_2)
            iec.TLSConfiguration_setMaxTlsVersion(cfg, iec.TLS_VERSION_TLS_1_3)
            con = iec.IedConnection_createWithTlsSupport(cfg)
        else:
            con = iec.IedConnection_create()
        err = iec.IedConnection_connect(con, h, p)
        err = err[-1] if isinstance(err, (list, tuple)) else err
        r["connect_error"] = err
        for i in range(N):
            v = iec.IedConnection_readFloatValue(con, "relayPROT/MMXU1.TotW.mag.f", iec.IEC61850_FC_MX)
            val, e = (v[0], v[-1]) if isinstance(v, (list, tuple)) else (v, 0)
            if e == 0:
                r["reads"] += 1; r["last_kW"] = round(val, 1)
            time.sleep(1)
        iec.IedConnection_close(con)
    except Exception as e:
        r["error"] = repr(e)[:200]


async def opcua(url):
    from asyncua import Client
    r = res["opcua"] = {"target": url, "security": "Basic256Sha256 SignAndEncrypt", "reads": 0}
    try:
        c = Client(url)
        c.application_uri = "urn:plant:scada"
        await c.set_security_string("Basic256Sha256,SignAndEncrypt,/certs/opcua-scada.der,/certs/opcua-scada-key.pem")
        async with c:
            idx = await c.get_namespace_index("urn:plant")
            node = await c.nodes.objects.get_child([f"{idx}:PumpStation", f"{idx}:Flow"])
            for i in range(N):
                r["last_flow"] = await node.read_value(); r["reads"] += 1
                await asyncio.sleep(1)
    except Exception as e:
        r["error"] = repr(e)[:200]


def mqtt_publish():
    import paho.mqtt.client as mqtt
    h, p = hp(E["BROKER"])
    r = res["mqtt"] = {"target": E["BROKER"], "published": 0}
    try:
        c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="scada-master")
        c.tls_set(ca_certs="/certs/ca.crt", certfile="/certs/plant-chain.crt", keyfile="/certs/plant.key")
        c.connect(h, p); c.loop_start()
        for i in range(N):
            m = res.get("modbus_tls", {}).get("last") or {}
            if m:
                c.publish("plant/scada/flow", str(m["flow_lps"]), qos=1).wait_for_publish(5); r["published"] += 1
            time.sleep(1)
        c.loop_stop(); c.disconnect()
    except Exception as e:
        r["error"] = repr(e)[:200]


async def main():
    t0 = time.time()
    tls = lambda k: E.get(k, "tls") == "tls"
    threads = [threading.Thread(target=iec104, args=(E["IEC104_TARGET"], tls("IEC104"))),
               threading.Thread(target=mms, args=(E["MMS_TARGET"], tls("MMS"))),
               threading.Thread(target=mqtt_publish)]
    for t in threads:
        t.start()
    await asyncio.gather(modbus("modbus_tls", E["MODBUS_TARGET"], tls("MODBUS")),
                         modbus("modbus_legacy", E["MODBUS_LEGACY_TARGET"], False), opcua(E["OPCUA_URL"]))
    for t in threads:
        t.join()
    res["seconds"] = round(time.time() - t0, 1)
    print(json.dumps(res), flush=True)

asyncio.run(main())
