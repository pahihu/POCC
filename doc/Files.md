# Files wrapper for the ComsTime flat filesystem

The production package builds the wrapper with `make all` and links it
when an application imports `Files`. Link with module initialization enabled.
`Files.Old` and `Files.New` allocate descriptors through `Storage`. Use a
heap-enabled configuration for these operations, such as ORTool0 `/ls`.
Both return NIL with `FlatDrive.NoSpace` when the heap is exhausted.

- `Files.Init` mounts the existing Flat volume if it is not already mounted.
  Format new media separately.
- `Old` opens a registered file by its exact Flat name. Flat names are
  case-sensitive and have at most 19 characters.
- `New(name)` creates a staged file. Riders can use it immediately after the
  volume is mounted. `Old(name)` continues to see the previous registered
  version until `Register` publishes the new one. `New("")` creates a
  scratch file. `DiscardStaged` releases an abandoned staging file and
  invalidates its handle. It preserves the preceding operation's result
  and leaves registered files intact if publication already completed.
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
- `OpenReader(desc, name)` opens an exact read-only file using a caller-owned
  descriptor. Use `CloseReader(desc)` when finished to release the volume
  lease and invalidate its riders. Module loading uses this API and can run
  with the heap disabled.
- The registered list retains cached file handles. `RestoreList` remains a
  compatibility hook. Close or purge open handles before discarding them
  to release volume leases and staged data.

`make test-dynamic` runs the wrapper regression against a disposable Flat SD
image, alongside the loader and collector tests.
