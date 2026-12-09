"""Lab 11: a UDP relay that holds every RADIUS packet for DELAY seconds each way, so the access point sees a RADIUS
server one round trip of 2 x DELAY away (a server at headquarters or in a cloud region). Usage: relay.py 0.010"""
import asyncio, sys

DELAY = float(sys.argv[1])
UPSTREAM = ("172.29.21.10", 1812)


class Relay(asyncio.DatagramProtocol):
    def connection_made(self, transport):
        self.t, self.peer = transport, None

    def datagram_received(self, data, addr):
        loop = asyncio.get_running_loop()
        if addr[0] == UPSTREAM[0]:
            loop.call_later(DELAY, self.t.sendto, data, self.peer)
        else:
            self.peer = addr
            loop.call_later(DELAY, self.t.sendto, data, UPSTREAM)


async def main():
    loop = asyncio.get_running_loop()
    await loop.create_datagram_endpoint(Relay, local_addr=("0.0.0.0", 1812))
    print(f"relay ready, {DELAY * 1000:.0f} ms each way", flush=True)
    await asyncio.Event().wait()

asyncio.run(main())
