#!/usr/bin/env python3
"""Decode DBFTest's byte dump and verify using independent dbfread (pip install dbfread)."""
from pathlib import Path
import datetime
import re
import tempfile
from dbfread import DBF

log = Path(__file__).with_name('results').joinpath('DBFTest.log').read_text()
assert 'DBFTest PASS' in log and 'TRAP' not in log
with tempfile.TemporaryDirectory() as folder:
    for name, encoded in re.findall(r'FILE (people\.DB[FT])\n([A-P]+)\nEND FILE', log):
        data = bytes((ord(encoded[i])-65)*16+ord(encoded[i+1])-65
                     for i in range(0, len(encoded), 2))
        Path(folder, name).write_bytes(data)
    table = DBF(str(Path(folder, 'people.DBF')), encoding='ascii', load=True)
    assert table.field_names == ['NAME', 'COUNT', 'PRICE', 'ACTIVE', 'BIRTH', 'NOTE']
    rows = list(table)
    assert len(rows) == 2
    assert rows[0] == dict(NAME='Alice', COUNT=-2147483648, PRICE=-123.25,
                          ACTIVE=True, BIRTH=datetime.date(2000, 2, 29),
                          NOTE=''.join(chr(97+i%26) for i in range(511)))
    assert rows[1] == dict(NAME='Bob', COUNT=2147483647, PRICE=12.34,
                          ACTIVE=False, BIRTH=None, NOTE='Second memo')
print('Independent dbfread interoperability PASS')
