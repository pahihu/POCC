#!/usr/bin/env python3
"""Compare the benchmark's persisted DBF with a host Collatz calculation."""

import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile


def expected_rows(maximum):
    rows = {1: 0}
    for start in range(1, maximum + 1):
        path = []
        number = start
        while number not in rows:
            path.append(number)
            number = 3 * number + 1 if number % 2 else number // 2
        steps = rows[number]
        for number in reversed(path):
            steps += 1
            rows[number] = steps
    return rows


def read_rows(dbf):
    assert dbf[0] == 3
    count, header, length = struct.unpack_from("<IHH", dbf, 4)
    assert (header, length) == (97, 21)
    for offset, name in ((32, b"number"), (64, b"steps")):
        assert dbf[offset:offset + 11].split(b"\0", 1)[0].lower() == name
        assert dbf[offset + 11] == ord("N")
        assert dbf[offset + 16:offset + 18] == bytes((10, 0))
    assert dbf[header - 1] == 13
    assert len(dbf) == header + count * length + 1 and dbf[-1] == 26
    rows = {}
    for offset in range(header, header + count * length, length):
        assert dbf[offset] == ord(" ")
        number = int(dbf[offset + 1:offset + 11])
        assert number not in rows, number
        rows[number] = int(dbf[offset + 11:offset + 21])
    return rows


def main():
    root = Path(__file__).resolve().parents[1]
    ortool = shutil.which(os.environ.get("ORTOOL0", "ORTool0"))
    assert ortool, "ORTool0 is required"
    ortool = str(Path(ortool).resolve())
    flatsystem = [sys.executable, str(root / "flatsystem.py")]
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        shutil.copy2(root / "CollatzBench.bin", work)
        subprocess.run(flatsystem + ["mkfs"], cwd=work, check=True)
        result = subprocess.run(
            [ortool, "Execute", "CollatzBench.bin/ims"],
            cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, check=True, timeout=300,
        )
        output = result.stdout
        print(output, end="\n" if not output.endswith("\n") else "")
        assert "CollatzBench PASS" in output and "TRAP" not in output, output
        maximum = int(re.search(r"^starts (\d+)$", output, re.M)[1])
        rows = expected_rows(maximum)
        assert int(re.search(r"^steps sum (\d+)$", output, re.M)[1]) == sum(
            rows[start] for start in range(1, maximum + 1)
        )
        assert int(re.search(r"^cached records (\d+)$", output, re.M)[1]) == len(rows)
        subprocess.run(flatsystem + ["get", "collatz.DBF", "saved.dbf"], cwd=work, check=True)
        assert read_rows((work / "saved.dbf").read_bytes()) == rows
        print(f"Collatz DBF verified ({len(rows)} rows for starts 1..{maximum})")


if __name__ == "__main__":
    main()
