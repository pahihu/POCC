#!/usr/bin/env python3
"""Exercise the real console UART with delayed piped RX and exact TX checks."""
import os
from pathlib import Path
import selectors
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / 'results'

def tool(name):
    found = shutil.which(os.environ.get(name, name))
    assert found, name
    return found

def build(name, args):
    result = subprocess.run([tool(name), *args], cwd=ROOT, capture_output=True,
                            text=True, timeout=60)
    (RESULTS / ('RS232Test-' + name.lower() + '.log')).write_text(result.stdout + result.stderr)
    assert result.returncode == 0, result.stdout + result.stderr
    assert not any(word in result.stdout for word in ('FAILED', 'Link error', 'not found'))

build('ORP', ['Compile', 'RS232Test.Mod/as'])
build('ORL', ['Link', 'RS232Test/i'])
proc = subprocess.Popen([tool('ORTOOL0'), 'Execute', 'RS232Test.bin/i'], cwd=ROOT,
                        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
selector = selectors.DefaultSelector()
selector.register(proc.stdout, selectors.EVENT_READ)
output = bytearray()
sent = False
deadline = time.monotonic() + 90
try:
    while time.monotonic() < deadline:
        for key, _ in selector.select(timeout=0.1):
            block = os.read(key.fileobj.fileno(), 65536)
            if block:
                output.extend(block)
            else:
                selector.unregister(key.fileobj)
        if not sent and b'RS232 RX WAIT\r\n' in output:
            # The HiPri GetCh caller waits while a LoPri ticker keeps running.
            time.sleep(0.05)
            proc.stdin.write(bytes(range(256)))
            proc.stdin.flush()
            sent = True
        if proc.poll() is not None and not selector.get_map():
            break
    else:
        raise AssertionError('RS232 test timed out')
finally:
    if proc.poll() is None:
        proc.kill()
    proc.wait(timeout=10)
    selector.close()
    (RESULTS / 'RS232Test.log').write_bytes(output)
assert proc.returncode == 0 and sent, output.decode(errors='replace')
assert b'TRAP' not in output, output.decode(errors='replace')
assert b'RS232 LOW:' + b'L' * 240 + b'\r\n' in output, output.decode(errors='replace')
assert b'RS232 HIGH:' + b'H' * 240 + b'\r\n' in output, output.decode(errors='replace')
console = bytes(output).split(b'RS232 LOW:', 1)[1].split(b'LEDs=', 1)[0]
assert b'#' not in console, output.decode(errors='replace')
assert output.count(b'RS232 WAKE\r\n') == 1
assert b'RS232Test PASS\r\n' in output
print('RS232Test PASS (task-only TX, FIFO/wrap/reset/wake/flush, delayed 256-byte RX, HiPri/LoPri progress)')
