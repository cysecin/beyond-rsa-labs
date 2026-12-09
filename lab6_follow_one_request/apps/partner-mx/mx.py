# Lab 6 partner mail server (Python aiosmtpd): accepts mail for partner.test, offers STARTTLS.
import asyncio, ssl, sys
from aiosmtpd.controller import Controller

class Sink:
    async def handle_DATA(self, server, session, envelope):
        print("mail from", envelope.mail_from, "to", envelope.rcpt_tos, len(envelope.content), "bytes, tls:",
              bool(session.ssl), flush=True)
        return "250 OK"

ctx = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
ctx.load_cert_chain("/certs/lab-chain.crt", "/certs/lab.key")
print("partner mx: python", sys.version.split()[0], ssl.OPENSSL_VERSION, flush=True)
Controller(Sink(), hostname="0.0.0.0", port=25, tls_context=ctx, require_starttls=False,
           server_hostname="mx.partner.test").start()
asyncio.get_event_loop().run_forever()
