"""Verify the RTC against the host clock and interleave RTC and SD traffic."""
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def run(work, tool, *args):
    command = shutil.which(os.environ.get(tool, tool))
    assert command, f"Set {tool} to the corresponding executable"
    result = subprocess.run(
        [command, *args], cwd=work, capture_output=True, text=True,
        env={**os.environ, "TZ": "UTC"}, timeout=30,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output
    assert not any(s in output for s in ("FAILED", "Link error", "TRAP", "not found")), output
    return output


def packed(t):
    return ((t.year % 100 % 64) << 26 | t.month << 22 | t.day << 17 |
            t.hour << 12 | t.minute << 6 | t.second)


with tempfile.TemporaryDirectory(prefix="comstime-rtc-") as tmp:
    work = Path(tmp)
    for pattern in ("*.smb", "*.rsc"):
        for module in ROOT.glob(pattern):
            shutil.copy2(module, work)
    shutil.copy2(HERE / "RTCTest.Mod", work)
    run(work, "ORP", "Compile", "RTCTest.Mod/as")
    run(work, "ORL", "Link", "RTCTest/i")
    for absent in ((False, True) if os.environ.get("RTC_TEST_ABSENT") == "1" else (False,)):
        sd = work / "risk.img"
        sd.write_bytes(bytes([0xA5]) + bytes(8191))
        start = datetime.now(timezone.utc).replace(microsecond=0)
        flags = ["RTCTest.bin/isrw", "1"] if absent else ["RTCTest.bin/is"]
        out = run(work, "ORTOOL0", "Execute", *flags)
        end = datetime.now(timezone.utc).replace(microsecond=0)
        assert "RTCTest PASS" in out, out
        bits = int(re.search(r"^PACKED (-?\d+)$", out, re.M)[1]) & 0xFFFFFFFF
        stamp = datetime.fromisoformat(re.search(r"^STAMP (.+Z)$", out, re.M)[1])
        if absent:
            assert bits == 0 and stamp == datetime(1970, 1, 1, tzinfo=timezone.utc), out
        else:
            assert start <= stamp <= end, (start, stamp, end)
            assert bits in {packed(start + timedelta(seconds=s))
                            for s in range(int((end - start).total_seconds()) + 1)}, out
        assert sd.read_bytes() == bytes([0x5A]) + bytes(8191)
        print(f"RTC {'absent' if absent else 'present'} and shared SPI PASS")
