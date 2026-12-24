#!/usr/bin/env python3
"""Build and load separately linked ORPC modules using the POCC Host driver."""
import os
from pathlib import Path
import subprocess
import tempfile

PKG = Path(__file__).resolve().parents[2]


def build(source, output, *, module=False):
    mode = "--module" if module else "--shared"
    command = ["sh", str(PKG / "host/build.sh"), mode, str(source), str(output)]
    result = subprocess.run(command, env={**os.environ, "HOST_SHARED": "0"},
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError(result.stdout)


with tempfile.TemporaryDirectory(prefix="pocc-shared-") as directory:
    work = Path(directory)
    sources = {
        "SharedBase": """MODULE SharedBase;
TYPE Base* = RECORD END; BasePtr* = POINTER TO Base;
VAR count*: INTEGER;
PROCEDURE Bump*;
BEGIN INC(count)
END Bump;
BEGIN count := 40
END SharedBase.
""",
        "SharedState": """MODULE SharedState;
IMPORT SharedBase;
TYPE Extended* = RECORD (SharedBase.Base) END;
     ExtendedPtr* = POINTER TO Extended;
VAR current*: SharedBase.BasePtr;
PROCEDURE Set*(p: SharedBase.BasePtr);
BEGIN current := p
END Set;
END SharedState.
""",
        "AddOn": """MODULE AddOn;
IMPORT Base := SharedBase, SharedState;
TYPE PluginType = RECORD (SharedState.Extended) END;
     PluginPtr = POINTER TO PluginType;
VAR p: PluginPtr;
PROCEDURE Hidden;
BEGIN ASSERT(FALSE)
END Hidden;
PROCEDURE WithArgument*(n: INTEGER);
BEGIN IF n = 0 THEN Hidden END
END WithArgument;
PROCEDURE Run*;
BEGIN Base.Bump
END Run;
BEGIN NEW(p); SharedState.Set(p); Base.Bump
END AddOn.
""",
        "Versioned": """MODULE Versioned;
PROCEDURE DoIt*;
END DoIt;
END Versioned.
""",
        "Rejected": """MODULE Rejected;
IMPORT Versioned;
BEGIN Versioned.DoIt
END Rejected.
""",
        "SharedHost": """MODULE SharedHost;
IMPORT MI := ModuleInfo, Modules, SharedBase, SharedState;
VAR m, again: Modules.Module; cmd: Modules.Command;
    name: Modules.ModuleName; pos: INTEGER;
BEGIN
  ASSERT(SharedBase.count = 40);
  Modules.Load("SharedBase", m);
  ASSERT((m = MI.Find("SharedBase")) & (Modules.res = Modules.OK));
  name := "Bump"; cmd := Modules.FindCommand(m, name); ASSERT(cmd # NIL);
  Modules.Load("Missing", m); ASSERT((m = NIL) & (Modules.res = Modules.NoFile));
  Modules.Load("../AddOn", m); ASSERT((m = NIL) & (Modules.res = Modules.BadName));
  Modules.Load("Rejected", m); ASSERT((m = NIL) & (Modules.res = Modules.BadObject));
  Modules.Load("AddOn", m);
  ASSERT((m # NIL) & (m = MI.Find("AddOn")) & (SharedBase.count = 41));
  ASSERT(SharedState.current IS SharedState.ExtendedPtr);
  Modules.Load("AddOn", again); ASSERT((m = again) & (SharedBase.count = 41));
  pos := m.cmd; cmd := Modules.NextCommand(m, pos, name);
  ASSERT((cmd # NIL) & (name = "Run")); cmd;
  ASSERT(Modules.NextCommand(m, pos, name) = NIL);
  ASSERT(SharedBase.count = 42)
END SharedHost.
""",
    }
    for name, code in sources.items():
        (work / f"{name}.Mod").write_text(code, encoding="ascii")

    out = work / "output with spaces"
    build(work / "SharedHost.Mod", out)
    build(work / "AddOn.Mod", out, module=True)
    build(work / "Rejected.Mod", out, module=True)
    # Replace the imported module while leaving its old importer on disk.
    (work / "Versioned.Mod").write_text(
        sources["Versioned"].replace("PROCEDURE DoIt*", "CONST Changed* = 42;\nPROCEDURE DoIt*"),
        encoding="ascii",
    )
    build(work / "Versioned.Mod", out, module=True)
    executable = out / "SharedHost"
    if not executable.exists():
        executable = executable.with_suffix(".exe")
    subprocess.run([str(executable)], cwd=work, check=True, timeout=30)
    print("Host shared modules passed")
