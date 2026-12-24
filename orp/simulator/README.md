# ORTool0 RAM sizes

Apply `ORTool0-large-ram.patch` at the root of Oberon07-tools and rebuild
ORTool0. The patch targets commit `8b4e0bea867ad07d60d33d712ca25fd544f9ac16`,
which uses LF line endings in `ORTool0.Mod` and `WAddress.Mod`. That
checkout already includes 8 MiB RAM support, UDP, and the TCP listener.
The patch adds the heap layout and the `/n` alias.

```sh
git apply /path/to/simulator/ORTool0-large-ram.patch
make -B -C Oberon0 ORTool0
ORTool0 Execute ComsTime.bin/il
ORTool0 Execute prom.mem/ls
```

The default is 112 KiB. Add `l` to the filename's flags for 8 MiB of RAM.
For a directly loaded `.bin`, ORTool0 writes the RAM limit at byte offset
12 and the initial SP at byte offset 24. The heap starts at the initial SP
and grows upward. The stack grows downward. Both `n` and `m` select no heap.

| Flags for a linked binary | RAM limit | Initial SP | Heap |
| --- | ---: | ---: | ---: |
| Default | `1C000H` | `18000H` | 16 KiB |
| `n` or `m` | `1C000H` | `1C000H` | 0 |
| `l` | `800000H` | `30000H` | 8,000 KiB |
| `ln` or `lm` | `800000H` | `800000H` | 0 |

With `l` and heap enabled, ORTool0 reserves the first 128 KiB for the
statically linked image and the next 64 KiB for the stack. The rest of
RAM is heap. The loader checks that the image fits the static region.

When running `prom.mem`, the PROM probes the last word of the 8 MiB
window. In the 112 KiB BRAM build that address maps to the unpopulated
eighth bank, where reads return zero and writes have no effect. ORTool0
models this behavior when starting from the PROM with the default RAM
size. On the PSRAM build the probe word is writable. The PROM restores
the probed word, writes the detected limit at offsets 12 and 24, and sets
SP to the same limit before jumping to address zero. BootChain passes
that RAM limit to each chained image. The serial and SD boot image limit
is still 112 KiB, and the paired SD slot layout is unchanged.

To verify the boot header, initial SP, heap allocation and upper RAM access, compile
`simulator/MaxMemoryTest.Mod/as` with the package's module symbols, then
link it with `ORL Link MaxMemoryTest/i`.

```sh
ORTool0 Execute MaxMemoryTest.bin
ORTool0 Execute MaxMemoryTest.bin/nw 1
ORTool0 Execute MaxMemoryTest.bin/lw 2
ORTool0 Execute MaxMemoryTest.bin/lcnw 3
```

Switch bit 0 expects the stack at the RAM limit. Switch bit 1 expects
8 MiB. For SD boot of the same test image, use `prom.mem/sw 1` or
`prom.mem/lsw 3`, with the image installed on a disposable `risk.img`.

## UDP through the ESP-AT UART

The tested upstream revision in `oberon07-tools-revision.txt` includes UDP.
For a legacy build, apply `ORTool0-udp.patch` to Oberon07-tools commit
`8a24cf1662fbeebc54625cdbade5b75c55390815` and rebuild `Oberon0/ORTool0`.
See [UDPNet.md](../../doc/UDPNet.md) for the build and integration test.

## TCP listener through the ESP-AT UART

For that older checkout, apply `ORTool0-tcp-listener.patch` after `ORTool0-udp.patch` and rebuild
ORTool0. The listener binds to IPv4 loopback and emulates one accepted
ESP-AT server peer alongside outbound TCP links. The Modbus master test
uses this path for its controller connection.

## Optional DS3234 test support

The existing SPI control map uses WORD at bit 4 and FAST at bit 3. The RTC
is selected with bit 1 and is present by default. SD uses bit 0 and the
`s` flag. Use `TZ=UTC ORTool0 Execute ComsTime.bin/i` on POSIX.

For DS3234 status-register emulation and the `r` option to simulate missing
hardware, apply `ORTool0-spi-rtc.patch` after the large-RAM patch described
above, then rebuild ORTool0. This patch leaves the SPI control map intact.

```sh
git apply /path/to/simulator/ORTool0-spi-rtc.patch
make -B -C Oberon0 ORTool0
TZ=UTC ORTool0 Execute ComsTime.bin/ir
```
