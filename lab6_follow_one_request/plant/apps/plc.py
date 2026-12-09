"""Lab 6 plant: a pump-station PLC.
MODBUS=tls   Modbus/TCP Security (Modbus over mutual TLS) on 802, as the Modbus Organization specifies
MODBUS=plain plain Modbus/TCP on 502 (what most installed PLCs speak; also the inside of the "wrap it" run)
OPCUA=1      also an OPC UA server on 4840 that only allows Basic256Sha256 Sign & Encrypt
Holding registers: 0 pump speed (rpm), 1 flow (l/s x10), 2 pressure (kPa), 10 speed set point (written by SCADA).
"""
import asyncio, logging, math, os, ssl, time
from pymodbus.server import ModbusTcpServer, ModbusTlsServer
from pymodbus.simulator import DataType, SimData, SimDevice

MODE, OPCUA = os.environ.get("MODBUS", "tls"), os.environ.get("OPCUA", "0") == "1"
logging.basicConfig(level=logging.WARNING)
state = {"flow": 0.0, "speed": 1450, "pressure": 420, "setpoint": 1450}


async def update():
    t0 = time.time()
    while True:
        state["speed"] = state["setpoint"]
        state["flow"] = round(30 + 5 * math.sin((time.time() - t0) / 20) + (state["speed"] - 1450) / 50, 2)
        state["pressure"] = int(400 + 30 * math.sin((time.time() - t0) / 30))
        await asyncio.sleep(1)


async def on_access(func_code, start, address, count, registers, values):
    """pymodbus 3.16 SimDevice action: fill the live values in, keep the set point SCADA writes to register 10."""
    registers[0 - start:3 - start] = [state["speed"], int(state["flow"] * 10), state["pressure"]]
    if values and address <= 10 < address + count:
        state["setpoint"] = int(values[10 - address])
        print(f"set point written: {state['setpoint']} rpm", flush=True)
    return None


async def opcua_server():
    from asyncua import Server, ua
    server = Server()
    await server.init()
    server.set_endpoint("opc.tcp://0.0.0.0:4840/plant/")
    server.set_server_name("Pump station PLC (Lab 6 plant)")
    await server.set_application_uri("urn:plant:plc")
    server.set_security_policy([ua.SecurityPolicyType.Basic256Sha256_SignAndEncrypt])
    await server.load_certificate("/certs/opcua-plc.der")
    await server.load_private_key("/certs/opcua-plc-key.pem")
    idx = await server.register_namespace("urn:plant")
    obj = await server.nodes.objects.add_object(idx, "PumpStation")
    flow = await obj.add_variable(idx, "Flow", 0.0)
    pressure = await obj.add_variable(idx, "Pressure", 0)
    async with server:
        print("opcua server up on 4840 (Basic256Sha256 Sign&Encrypt only)", flush=True)
        while True:
            await flow.write_value(float(state["flow"])); await pressure.write_value(int(state["pressure"]))
            await asyncio.sleep(1)


async def main():
    ctx = SimDevice(id=0, simdata=[SimData(0, count=20, values=0, datatype=DataType.REGISTERS)], action=on_access)
    if MODE == "tls":
        sc = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        sc.load_cert_chain("/certs/plant-chain.crt", "/certs/plant.key")
        sc.load_verify_locations("/certs/ca.crt"); sc.verify_mode = ssl.CERT_REQUIRED
        srv = ModbusTlsServer(ctx, address=("0.0.0.0", 802), sslctx=sc)
    else:
        srv = ModbusTcpServer(ctx, address=("0.0.0.0", 502))
    tasks = [srv.serve_forever(), update()]
    if OPCUA:
        tasks.append(opcua_server())
    print(f"plc up: modbus {MODE} on {802 if MODE == 'tls' else 502}, opcua {OPCUA}", flush=True)
    await asyncio.gather(*tasks)

asyncio.run(main())
