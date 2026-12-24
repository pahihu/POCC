#!/usr/bin/env python3
"""Check DBF test code/data plus measured stack against ORTool0's 96 KiB limit."""
from pathlib import Path
import re
root = Path(__file__).resolve().parent
for name in ('DBFTest', 'DBFInteropTest', 'DBFIndexTest', 'DBFIndexFullTest',
             'DBFHooksTest', 'DBFOptionalIndexTest', 'DBFIndexIsolationTest'):
    log = (root / 'results' / (name + '.log')).read_text()
    assert name + ' PASS' in log and 'Error:' not in log and 'TRAP' not in log, log
    stack = int(re.search(r'#stack=(\d+)', log)[1])
    size = (root / (name + '.bin')).stat().st_size
    assert size + stack <= 96 * 1024, (name, size, stack)
    print(f'{name}: code/data {size}, stack {stack}, free {96 * 1024-size-stack} bytes PASS')
