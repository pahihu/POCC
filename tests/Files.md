# Files wrapper for the ComsTime flat filesystem

Copy `Files.Mod` and `FlatDir.Mod` into the root of the ComsTime package.
Recompile `FlatDir`, `FlatFiles`, and the other modules that depend on
`FlatDir` so their symbol keys match. The Flat v3 on-disk format is unchanged.

```sh
make filesystem
ORP Compile Files.Mod/as
```

Link the application with module initialization enabled. `Files` imports
`Storage` for its pointer-based file descriptors. Use a heap-enabled
configuration, such as ORTool0 `/ls` for 8 MiB with SD emulation.

- `Files.Init` mounts the existing Flat volume if it is not already mounted.
  Format new media separately.
- `Old` opens a registered file by its exact Flat name. Flat names are
  case-sensitive and have at most 19 characters.
- `New(name)` creates a staged file. Riders can use it immediately after the
  volume is mounted. `Old(name)` continues to see the previous registered
  version until `Register` publishes the new one. `New("")` creates a
  scratch file. Use `Purge` to release the sectors of a discarded staged file.
  An interrupted session can leave unregistered sectors allocated.
- `Close` flushes pending writes and releases a registered file's SD lease.
  Its handle and Riders can resume I/O. `Register` also flushes and closes
  the backing file. `Purge` truncates a file to zero bytes.
- `Rename` replaces an existing destination and keeps the source handle
  usable under the new name. Delete and replacement invalidate handles to the
  deleted or replaced file. Use the wrapper for mutations to names managed
  by the wrapper.
- Each Rider has its own position. `Set` clamps the position to the file
  bounds. `eof` reports an attempt to read past the end, and `res` reports
  the bytes not transferred for bulk and fixed-width I/O. `FlatDrive.res`
  carries the underlying status, including for `Register`, `Close` and
  `Purge`.
- Integers, sets, and reals use little-endian 32-bit values. Strings are
  zero-terminated. `ReadNum` and `WriteNum` use Oberon's signed
  variable-length encoding. `Date` returns the packed Oberon timestamp
  converted from the Flat timestamp through `DateTime`.
- `RestoreList` is a compatibility hook. ComsTime's `Storage` allocator
  has no garbage collector.

## Simulator test

Copy `tests/FilesWrapperTest.Mod` into your build directory and compile and
link it with the wrapper. Run it in a temporary directory with a disposable
`risk.img`. The test formats the image.

```sh
ORP Compile FilesWrapperTest.Mod/as
ORL Link FilesWrapperTest/i
truncate -s 384M risk.img
ORTool0 Execute FilesWrapperTest.bin/ls
```
