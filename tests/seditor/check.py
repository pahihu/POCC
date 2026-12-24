"""Exercise the dynamic editor over the simulated serial port and Flat SD."""
import os
from pathlib import Path
import selectors
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
SIM = os.environ.get("ORTOOL0", "ORTool0")
FLAT = [sys.executable, str(ROOT / "flatsystem.py")]
CLEAR = b"\x1b[2J"
STATUS = b"  ? status"
INSERT = b"-- INSERT --"
PROMPT = b"\r\n> "


def flat(work, *args):
    return subprocess.check_output([*FLAT, *args], cwd=work, timeout=15)


class Console:
    def __init__(self, process, selector):
        self.process = process
        self.selector = selector
        selector.register(process.stdout, selectors.EVENT_READ)
        self.output = bytearray()
        self.offset = 0

    def expect(self, marker, timeout=15):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            at = self.output.find(marker, self.offset)
            if at >= 0:
                chunk = self.output[self.offset:at + len(marker)]
                self.offset = at + len(marker)
                return chunk
            for key, _ in self.selector.select(0.2):
                data = os.read(key.fileobj.fileno(), 65536)
                if not data:
                    raise AssertionError(bytes(self.output[-3000:]))
                self.output.extend(data)
                if any(error in self.output for error in
                       (b"TRAP #", b"LEDs=OO.O.O.O", b"fetch undefined", b"address out of range")):
                    raise AssertionError(bytes(self.output[-3000:]))
        raise AssertionError((marker, bytes(self.output[-3000:])))

    def type(self, data):
        self.process.stdin.write(data)
        self.process.stdin.flush()

    def command(self, data, marker):
        self.type(data)
        return self.expect(marker)


def exercise(console):
    console.expect(b"> ", timeout=60)
    console.command(b"Edit\r", b"Usage: Edit <filename>")
    console.expect(PROMPT)
    listing = console.command(b"ShowModules\r", PROMPT)
    assert b"SEditor" not in listing and b"VT100" not in listing, listing
    console.command(b"Edit notes.txt\r\n", CLEAR)
    console.expect(STATUS)
    console.command(b"\x1b[B\x1bOF", b"\x1b[2;4H")
    console.command(b"A", INSERT)
    console.command(b"!", b"beta!")
    console.command(b"\x1b", STATUS)
    console.command(b":w\r\n", b"Written")
    console.command(b"q", CLEAR)
    console.expect(PROMPT)

    listing = console.command(b"ShowModules\r", PROMPT)
    assert b"SEditor\r\n" in listing and b"VT100\r\n" in listing, listing
    console.command(b"SEditor.Edit new file.txt\r", b"New file")
    console.command(b"i", INSERT)
    console.command(b"hello\r\nworld", b"world")
    console.command(b"\x1b", STATUS)
    console.command(b":wq\r", CLEAR)
    console.expect(PROMPT)

    console.command(b"Edit moves.txt\r", STATUS)
    console.command(b"dd", STATUS)
    console.command(b"u", STATUS)
    console.command(b"2g", b"\x1b[2;1H")
    console.command(b".", STATUS)
    console.command(b"yy", b"Yanked")
    console.command(b"P", STATUS)
    console.command(b"/one\r", b"\x1b[1;1H")
    console.command(b"rO", b"One")
    console.command(b"q", b"Discard changes?")
    console.command(b"n", STATUS)
    console.command(b"ZZ", CLEAR)
    console.expect(PROMPT)

    console.command(b"Edit notes.txt\r", STATUS)
    console.command(b":R append.txt\r", b"Read")
    console.command(b":w\r", b"Written")
    console.command(b"q", PROMPT)

    console.command(b"Edit format.txt\r", STATUS)
    console.command(b"mj10#", b"blue white")
    console.command(b":w2g slice.txt\r", b"Written")
    console.command(b":w notes.txt\r", b"Overwrite file?")
    console.command(b"n", b"File not written")
    console.command(b":wq\r", CLEAR)
    console.expect(PROMPT)

    console.command(b"Edit repeat.txt\r", STATUS)
    console.command(b"/cat\r", b"\x1b[1;5H")
    console.command(b"0rC", b"Cat cat cat")
    console.command(b"*", b"Matches edited")
    console.command(b"u", b"Cat cat cat")
    console.command(b"u", b"Cat Cat Cat")
    console.command(b"?", b"line 1 of 1")
    console.command(b"ZZ", CLEAR)
    console.expect(PROMPT)

    console.command(b"Edit full.txt\r", STATUS)
    console.command(b"A", INSERT)
    console.command(b"!", b"Buffer full")
    console.command(b"\x1b", b"\x1b[1;72H")
    console.command(b"q", PROMPT)

    console.command(b"Edit empty.txt\r", b"New file")
    console.command(b":wq\r", CLEAR)
    console.expect(PROMPT)

    console.command(b"Edit large.txt\r", b"File exceeds 4096 bytes")
    console.expect(PROMPT)
    console.command(b"Edit binary.txt\r", b"File is not ASCII text")
    console.expect(PROMPT)


def verify_image(boot):
    with tempfile.TemporaryDirectory(prefix="comstime-editor-") as tmp:
        work = Path(tmp)
        for name in ("DynamicConsole.bin", "SEditor.rsc", "VT100.rsc"):
            shutil.copy(ROOT / name, work)
        flat(work, "mkfs", "--sectors", "128")
        for name in ("SEditor.rsc", "VT100.rsc"):
            flat(work, "put", name)
        fixtures = {
            "notes.txt": b"alpha\r\nbeta\r\ngamma",
            "moves.txt": b"one\ntwo\nthree\n",
            "append.txt": b"first",
            "format.txt": b"red green blue\nwhite   gray\nleave me\n",
            "repeat.txt": b"cat cat cat\n",
            "full.txt": b"x" * 4096,
            "large.txt": b"x" * 4097,
            "binary.txt": b"text\x1b[2J",
        }
        for name, contents in fixtures.items():
            path = work / name
            path.write_bytes(contents)
            flat(work, "put", name)
            path.unlink()
        command = [SIM, "Execute", "DynamicConsole.bin/ismu"]
        if boot:
            shutil.copy(ROOT / "prom.mem", work)
            flat(work, "boot", "DynamicConsole.bin")
            command = [SIM, "Execute", "prom.mem/isuw", "1"]
        with subprocess.Popen(command, cwd=work,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as process, selectors.DefaultSelector() as sel:
            try:
                exercise(Console(process, sel))
            finally:
                process.kill()
        for name, expected in {
            "notes.txt": b"first\r\nalpha\r\nbeta!\r\ngamma",
            "new file.txt": b"hello\nworld",
            "moves.txt": b"One\nthree\nthree\n",
            "format.txt": b"red green\nblue white\ngray\nleave me\n",
            "slice.txt": b"red green\nblue white\n",
            "repeat.txt": b"Cat Cat Cat\n",
            "empty.txt": b"",
            "full.txt": fixtures["full.txt"],
            "large.txt": fixtures["large.txt"],
            "binary.txt": fixtures["binary.txt"],
        }.items():
            flat(work, "get", name, name)
            actual = (work / name).read_bytes()
            assert actual == expected, (name, actual[:120], expected[:120])
        path = "PROM boot" if boot else "direct boot"
        print(f"SEditor {path}, VT100 input, edits and Flat SD persistence PASS")


verify_image(boot=False)
verify_image(boot=True)
