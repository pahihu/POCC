# Native POCC with ORPC

Use a built ORPC from [Oberon07-tools](https://github.com/pahihu/Oberon07-tools),
a native C11 compiler, make, Python 3, and a POSIX shell. On Windows, use a
MinGW-w64 compiler and a shell such as MSYS2. The build uses the ORPC host ABI
and links directly to the system C and socket libraries. Use Oberon07-tools
`83d00bd6fb6f` or a descendant for shared-module support and the Host startup
command catalog. If you are using the older `f5a7de5b0d1f` checkout, apply the
[ORPC shared-module patch](orpc-shared-modules.patch) first.

```sh
make -C ORPC -f Makefile.ocg
```

For `$K` stack checks, keep `ORPC/host/stack.c` from the
[stack-check patch](../cortexm/toolchain/orpc-stack-check.patch). If the
upstream checkout lacks that file, apply just its patch entry with
`git apply --include=ORPC/host/stack.c /path/to/POCC/cortexm/toolchain/orpc-stack-check.patch`.

```sh
export OCG_RUNTIME_DIR=/path/to/Oberon07-tools/ORPC
make host-run
make host HOST_APP=POShellConsole
make host-test
```

The default application is the ComsTime benchmark. Set `ORPC` if the
compiler executable is elsewhere. The output is under
`build/host/<module>/`, with an `.exe` suffix on Windows. Use
`HOST_APP=path/to/Module.Mod` for an application outside the package root.
`host/build.sh` also accepts a module and an output directory directly.

`Lib/Host/` provides the native platform modules. The build selects host
variants before shared modules and gives ORPC the resulting source view using
`ORPRED`. This matters because ORPC also resolves imports beside the importing
source. `orpc.host.red` shows the directory order for manual builds.
The script adds the native adapter objects. ORPC generates the static shell
command tables for applications that import `ModuleInfo`.

## Shared modules

Compile a module with `ORPC Compile A.Mod/d`, then run `make -f A.mk`.
This translates the import graph from source and produces one library per module.
For `A` importing `B` and `C`, the generated makefile builds `libB.so` and
`libC.so` and links `libA.so` against them. The generated C headers declare
procedures, variables, and record tags defined in the importing module's
dependencies. The link also includes libraries that own types referenced
indirectly through imports. The file extensions are `.so` on Linux,
`.dylib` on macOS, and `.dll` with MinGW-w64 on Windows.

Use `./host/build.sh --shared Module [output-directory]` to build an
executable with shared imports using ORPC's `/bd` mode. Use
`./host/build.sh --module Module [output-directory]` to build a shared
module using `/d`. The executable
and add-ons use the same libraries for common imports, including module
variables, record type tags, and the POCC scheduler. An ordinary `/b`
executable still links its imports statically.

Build a POCC host and its add-on into the same directory. Here `MyHost.Mod`
imports `Modules` and calls `Modules.Load("MyAddOn", m)`.

```sh
make host HOST_APP=MyHost HOST_SHARED=1
make host-module HOST_APP=MyHost HOST_MODULE=MyAddOn
make host-run HOST_APP=MyHost HOST_SHARED=1
```

`HOST_MODULE` also accepts a source path. The default output for this
example is `build/host-shared/MyHost/`. Deploy the executable and libraries
together. Build them with the same compiler and dependency interfaces.
Rebuild importers after changing an exported interface. A stale interface
can cause the native linker or loader to reject the library.

`Modules.Load(name, m)` first looks in the startup and dynamic catalog.
For a new module, it opens the library beside the executable, runs the
module initializer, and publishes its exported parameterless procedures
through `ModuleInfo`. The native loader maps the dependencies and ORPC
initializes them in import order. Call `Modules.Load` on a dependency
by name if it needs its own dynamic command catalog entry. A successful
load leaves its library resident for the lifetime of the process.
`Modules.res` reports `OK`, `BadName`, `NoFile`, `BadVersion`, `BadObject`
(including missing or incompatible imports), `Busy` during a module
initializer, or `Disabled` for a new module in a static executable.

```oberon
PROCEDURE RunAddOn*;
  VAR m: Modules.Module; command: Modules.Command; name: Modules.ModuleName;
BEGIN
  Modules.Load("MyAddOn", m);
  IF m # NIL THEN
    name := "Run"; command := Modules.FindCommand(m, name);
    IF command # NIL THEN command END
  END
END RunAddOn;
```

## ARMv5TE Linux

Oberon07-tools `f5a7de5b0d1f` already includes the ARMv5TE compiler
target. On older checkouts, apply the ARMv5TE patch on top of the compiler
and its [stack-check and check-options patches](../cortexm/README.md#orpc-stack-checks),
then rebuild ORPC.

```sh
git apply /path/to/POCC/host/orpc-armv5te.patch
make -C ORPC -f Makefile.ocg
```

`ORPC Compile Main.Mod/bv5` generates C for the 32-bit Linux host ABI
and a Makefile that defaults to `arm-linux-gnueabi-gcc`. It applies
`-march=armv5te -marm -mfloat-abi=soft` to C compilation and linking.
Use `CC` or `CROSS_COMPILE` to select a compatible soft-float GCC toolchain
with a sysroot for the destination Linux system.

Build POCC host applications with `make host HOST_TARGET=armv5te`.
The binaries go under `build/host-armv5te/<module>/`. Run them on ARM
Linux or with a user-mode emulator and its matching sysroot.

## Syslog

Native ORPC applications can call
`SysLog.Write(facility, severity, app, message)` to write to the Unix syslog
daemon or the Windows Application event log. Windows falls back to standard
error if the event log write fails. Facilities are unshifted values from 0 to
23, and severities range from 0 to 7. The module supplies named severities and
the `User` and `Local0` facilities. Use 0X-terminated text. Tags are limited
to 48 bytes and messages to 768 bytes. The native adapter normalizes line
breaks and other control characters.

See [Telemetry](../doc/Telemetry.md) for the common remote syslog and
OTLP/HTTP exporters, including Host process metrics.

## Files

`FlatDrive.Mount` opens the directory named by `FLATDIR`, or the current
directory when the variable is empty or unset. Mount requires an existing
directory. Relative paths resolve at mount time. The shared `FlatFiles`,
`Files`, DBF and other library modules use ordinary native files there.

```sh
mkdir -p data
FLATDIR="$PWD/data" make host-run HOST_APP=CollatzBench
```

The Flat API keeps its 19-byte filename limit and 2 GiB minus one file-size
limit. It opens regular files by a single name. Directory components, symlink
entries, and Windows device names on Windows are rejected. Name case follows
the native filesystem. `Files.Register` publishes the staged file via a
same-directory rename. Native modification times are returned as Unix seconds.
Integer, set, real, and compressed number riders keep their 32-bit disk
encodings when ORPC uses 64-bit `INTEGER` and `REAL` in memory.

## Sockets and scheduling

`TCPNet` uses native nonblocking sockets with asynchronous DNS for outgoing
TCP. The IPv4 listener binds all local interfaces with `Listen` or only
loopback with `ListenLocal`. It supports one accepted
connection at a time, with five TCP connection slots in total. The listener
queues up to eight pending connections for bursts such as browser asset loads.
`UDPNet` provides one native IPv4 datagram endpoint with sender address and
port. The two modules can run at the same time. `Join` succeeds after
initialization for compatibility with applications that configure Wi-Fi.
The OS owns the receive buffers and queues.

[MemShareChannel](../doc/MemShareChannel.md) provides shared-memory rendezvous
between native POCC processes under the same user account.

The scheduler uses POSIX contexts on Linux/macOS and Windows fibers on Windows.
The host runtime aligns its coroutine data within the caller's byte array.
Preserve caller-owned task descriptor and stack storage for the task's lifetime.
A Windows fiber has its own OS-managed stack. Host time is monotonic and the
watchdog checks its deadline at scheduler checkpoints. The hardware boot and
flash applications continue to target their respective platforms.

Host applications can call `COberon.SetIdleWait(Timers.MSecDelay)` before
starting the scheduler. When neither priority has a
runnable task, the idle coroutine waits until the next timer deadline or
for up to 10 ms, whichever is sooner. The OS can round the wait to its
timer resolution.
