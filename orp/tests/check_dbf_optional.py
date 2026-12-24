#!/usr/bin/env python3
"""Compile/link/run core DBF with no DBFIndex source, symbols or object present."""
import os
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
BUILD = HERE / 'results' / 'dbf-only'
BUILD.mkdir(parents=True, exist_ok=True)
# Only this test-owned build directory is recreated; application media is untouched.
for item in BUILD.iterdir():
    if item.is_file():
        item.unlink()
for pattern in ('*.smb', '*.rsc'):
    for source in ROOT.glob(pattern):
        if source.stem != 'DBFIndex':
            shutil.copy2(source, BUILD)
names = ('SDCard', 'FlatDriveConfig', 'FlatDrive', 'FlatDir', 'FlatFiles', 'DBFTypes', 'DBF', 'DBFHooksTest')
for name in names:
    source = HERE / (name + '.Mod') if name in ('SDCard', 'DBFHooksTest') else ROOT / 'Lib' / (name + '.Mod')
    shutil.copy2(source, BUILD)
assert not any(BUILD.glob('DBFIndex.*'))


def command(name, arguments, log):
    executable = shutil.which(os.environ.get(name, name))
    assert executable, name
    result = subprocess.run([executable, *arguments], cwd=BUILD, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    (BUILD / log).write_text(result.stdout)
    assert result.returncode == 0, result.stdout
    assert not any(word in result.stdout for word in ('FAILED', 'Link error', 'TRAP', 'not found')), result.stdout
    return result.stdout


command('ORP', ['Compile', *(name + '.Mod/as' for name in names)], 'compile.log')
linked = command('ORL', ['Link', 'DBFHooksTest/i'], 'link.log')
assert 'DBFIndex' not in linked, linked
run = command('ORTOOL0', ['Execute', 'DBFHooksTest.bin/i'], 'run.log')
assert 'DBFHooksTest PASS' in run, run
print('DBF-only isolated compile/link/run PASS (DBFIndex absent)')
