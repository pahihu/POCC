# Collatz benchmark

`CollatzBench.Mod` defaults to four workers, starts 1 through 100, and
slices of eight starts. Set `Workers`, `Maximum`, and `SliceSize` in the
module and rebuild to change the workload.

The master hands out another slice whenever a worker requests one. A worker
queries the storage task before each Collatz transition. On a cache hit it
adds the stored tail length, then replays the uncached prefix to publish the
step count for every visited number. The table starts with `1, 0`. It can
also contain intermediate numbers above `Maximum`.

The storage task owns the DBF handle and serializes every lookup and write.
The two numeric columns in `collatz.DBF` are `NUMBER` and `STEPS` on disk. An
in-memory hash index maps numbers to DBF record positions. Step counts are
read from the DBF on a hit. Raise `IndexSlots` if a larger workload uses more
distinct numbers than the index can hold, and account for eight bytes of
RAM per slot. Odd transitions that would exceed signed INTEGER range trap.

The output reports the worker count, starts completed, slice size, sum of
steps, cached row count, and elapsed simulated milliseconds from the first
work request through closing the table and unmounting.

## Build and run

Build with the package's usual ORP and ORL tools.

```sh
make collatz-bench
```

For ORTool0, create a fresh directory, copy `CollatzBench.bin` into it,
and run these commands in that directory. Use the path to `flatsystem.py`
from the package. A repeat run needs a fresh image or removal of the old
`collatz.DBF` file.

```sh
python3 path/to/flatsystem.py mkfs
ORTool0 Execute CollatzBench.bin/ims
```

`make test-collatz` runs the benchmark on a disposable SD image and
verifies every saved row against a host calculation.

The benchmark uses [record rendezvous](Channels.md) for work distribution,
lookups, and writes. The Makefile compiles `CollatzBench.Mod` with
`/ash` so its message types have unrounded ORP type descriptors.
