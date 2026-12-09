#!/usr/bin/env python3
"""Run a command on a pseudo-terminal and type a passphrase when it asks for one.
Usage: ttyrun.py PASSPHRASE_ENV_VAR command args...   (the passphrase comes from that environment variable)
It types only after the program has been quiet for 0.5 s on a line that asks for a passphrase or password and
ends with ':' (typing earlier can be lost), types at most 3 times, and gives up after 300 s (exit 124).
It prints what the terminal showed, with the passphrase replaced by <passphrase>."""
import os, pty, sys, select, time, signal
var = sys.argv[1]; cmd = sys.argv[2:]
pw = os.environ[var].encode()
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
buf = b''; mark = 0; typed = 0; t0 = time.time(); gave_up = False
while True:
    if time.time() - t0 > 300:
        gave_up = True; break
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try: chunk = os.read(fd, 4096)
        except OSError: break
        if not chunk: break
        buf += chunk; continue
    new = buf[mark:].lower().rstrip()
    if (b'passphrase' in new or b'password' in new) and new.endswith(b':'):
        if typed >= 3:
            gave_up = True; break
        os.write(fd, pw + b'\r'); typed += 1; mark = len(buf)
if gave_up:
    os.kill(pid, signal.SIGKILL)
_, status = os.waitpid(pid, 0)
sys.stdout.write(buf.decode('utf-8', 'replace').replace(os.environ[var], '<passphrase>'))
if gave_up:
    sys.stdout.write('\n[ttyrun: gave up after %d tries]\n' % typed); sys.exit(124)
sys.exit(os.waitstatus_to_exitcode(status))
