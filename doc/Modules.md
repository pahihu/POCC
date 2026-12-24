# Dynamic RISC5 modules

Build the SD-backed console with `make dynamic-shell`. Compile loadable
modules with ORP and the same symbol files used to build the console.
Copy each resulting regular (version 1) `.rsc` object onto the Flat v3 volume.

```sh
make dynamic-shell
ORP Compile MyModule.Mod/as
python3 flatsystem.py put MyModule.rsc
ORTool0 Execute DynamicConsole.bin/isu
```

At the console, type `Load MyModule`, then use `ShowCommands MyModule` or
invoke a command with `MyModule.Command`. Use `Storage.Collect` for an
explicit collection. `make shell` builds the metadata-only serial console.
To use `Edit <filename>`, install both objects built by `make dynamic-shell`
as described in [SEditor.md](SEditor.md).

Applications can import `Modules` and call
`Modules.Load(name, module)`. `Modules.res` gives the result and
`Modules.importing` and `Modules.imported` identify the relevant module
names on an import key mismatch. `ModuleInfo` provides command lookup for
applications that only need linked metadata.

| `Modules.res` | Meaning |
| ---: | --- |
| 0 | Loaded successfully or already resident |
| 1 | Invalid module name or name too long for the Flat filename |
| 2 | Object unavailable on the volume |
| 3 | Import symbol key mismatch |
| 4 | Unsupported object version |
| 5 | Malformed object, including invalid relocation metadata |
| 6 | Import cycle |
| 7 | Module arena, table, or dependency depth exhausted |
| 8 | A load is already in progress |

The loader first looks up resident modules. It recursively stages missing
imports from exact, case-sensitive names ending in `.rsc`. Flat filenames
can hold up to 15 characters before that suffix. ORL reserves table slots
for at most 55 modules total, including the statically linked modules.
A load can descend through at most 16 new modules. Allow approximately
6 KiB of stack for the loader when calling it from a coroutine, plus
whatever stack the module initializer itself needs.

After validating the object graph, the loader installs module table entries
and initializes new modules in dependency order. A read, format, key or
space failure before initialization leaves the published module list and
allocation pointer unchanged. Initializers execute native RISC5 code with
the application's privileges. Load objects you built or trust. Loaded
modules remain resident until restart, so command addresses and heap type
tags remain valid.

## RAM layout

On an address-zero ORL image, the word at byte 16 records the end of the
static image. The runtime appends module descriptors and objects from
there, stopping below the reserved main stack or any heap below that
stack. The default reservation is 32 KiB. DynamicConsole reserves 4 KiB for its main stack on 112 KiB systems
and 16 KiB on larger systems. Its console and loader share a separate 6 KiB
coroutine stack.

A directly loaded ORTool0 binary can receive a heap above the initial SP
from the simulator. The PROM starts with SP at the physical RAM limit.
In that configuration, DynamicConsole reserves a below-stack heap at startup.
The reservation uses at most half the free space above the image and below
the stack. Its cap is 3.75 KiB on 112 KiB systems and 1 MiB on larger systems. An application that only loads code through the Files reader
can run without a heap.

`Storage` installs the allocator via Main's NEW/DISPOSE trap hooks.
It preserves the type tag and two-word object header, reuses free blocks,
and runs mark-and-sweep on allocation pressure or `Storage.Collect`.
The mark phase scans the main stack and module data, including static and
dynamic globals and caller-owned coroutine stacks. It follows reachable
heap data conservatively, including interior pointers from VAR parameters.
An integer or stale stack word that happens to address a live allocation
can delay reclamation. Sweep coalesces adjacent free blocks. The heap page
index uses about 1.6% of the reserved heap. When allocation still cannot
fit, NEW returns NIL.

Use ORTool0's `u` flag when running the collector. Its stack and memory
scans can read ORL's uninitialized-memory sentinel, which ORTool0 flags
in its default diagnostic mode. Use `s` for SD and `i` for the console
scheduler. `make test-dynamic` uses disposable SD media. The tests use numeric-case ORP and ORTool0 from
Oberon07-tools `8b4e0bea867ad07d60d33d712ca25fd544f9ac16`, with
`orp/simulator/ORTool0-large-ram.patch` applied.

## Descriptor ABI

| Byte offset | Field |
| ---: | --- |
| 0 | name, 32 CHARs |
| 32 | next |
| 36 | key |
| 40 | num |
| 44 | size |
| 48 | refcnt |
| 52 | data |
| 56 | code |
| 60 | imp |
| 64 | cmd |
| 68 | ent |
| 72 | ptr |
| 76 | unused |

ORL writes the descriptor-list head at byte 20. The module table starts at
byte 32. Module numbers descend when walking from the head through `next`.
The command table contains zero-terminated names aligned to four bytes and
32-bit offsets relative to each module's `code` address. A blank name ends
the table.
