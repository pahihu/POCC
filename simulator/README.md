# ORTool0 RAM sizes

Apply `ORTool0-large-ram.patch` at the root of Oberon07-tools and rebuild
ORTool0. The patch was tested at `b2fdeed14e85eb9beece693a57ea3e782e9dcba4`,
which already includes `/m`, UDP and the TCP listener. On the older
revision in `oberon07-tools-revision.txt`, apply the UDP and TCP listener
patches before the large-RAM patch.

```sh
git apply /path/to/simulator/ORTool0-large-ram.patch
make -B -C Oberon0 ORTool0
ORTool0 Execute ComsTime.bin/ilm
ORTool0 Execute prom.mem/ls
```

The default is 112 KiB. Add `l` to the filename's flags for 8 MiB of RAM.
For a directly loaded `.bin`, the simulator writes the selected RAM
limit in bytes at offset 12. It reserves 16 KiB for heap above the initial
SP unless `m` is present. The initial SP is also written at offset 24.

| Flags for a linked binary | RAM limit | Initial SP |
| --- | ---: | ---: |
| Default | `1C000H` | `18000H` |
| `m` | `1C000H` | `1C000H` |
| `l` | `800000H` | `7FC000H` |
| `lm` | `800000H` | `800000H` |

When running `prom.mem`, the PROM probes the last word of the 8 MiB
window. In the 112 KiB BRAM build that address maps to the unpopulated
eighth bank, where reads return zero and writes have no effect. ORTool0
models this behavior when starting from the PROM with the default RAM
size. On the PSRAM build the probe word is writable. The PROM restores
the probed word, writes the detected limit at offsets 12 and 24, and sets
SP to the same limit before jumping to address zero. BootChain passes
that RAM limit to each chained image. The serial and SD boot image limit
is still 112 KiB, and the paired SD slot layout is unchanged.

To verify the two header values, actual SP and upper RAM access, compile
`simulator/MaxMemoryTest.Mod/as` with the package's module symbols, then
link it with `ORL Link MaxMemoryTest/i`.

```sh
ORTool0 Execute MaxMemoryTest.bin
ORTool0 Execute MaxMemoryTest.bin/mw 1
ORTool0 Execute MaxMemoryTest.bin/lw 2
ORTool0 Execute MaxMemoryTest.bin/lcmw 3
```

Switch bit 0 expects the stack at the RAM limit. Switch bit 1 expects
8 MiB. For SD boot of the same test image, use `prom.mem/sw 1` or
`prom.mem/lsw 3`, with the image installed on a disposable `risk.img`.

## UDP through the ESP-AT UART

Apply `ORTool0-udp.patch` to the Oberon07-tools revision in
`oberon07-tools-revision.txt` and rebuild `Oberon0/ORTool0`. The patch adds
nonblocking host IPv4 UDP sockets to the existing ESP-AT emulator. See
[UDPNet.md](../UDPNet.md) for the build and integration test.

## TCP listener through the ESP-AT UART

Apply `ORTool0-tcp-listener.patch` after `ORTool0-udp.patch` and rebuild
ORTool0. The listener binds to IPv4 loopback and emulates one accepted
ESP-AT server peer alongside outbound TCP links. The Modbus master test
uses this path for its controller connection.
