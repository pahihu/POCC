# ORTool0 maximum-memory mode

Oberon07-tools commit `8a24cf1` includes `/m`. For older checkouts, apply
`ORTool0-max-memory.patch` at the root of Oberon07-tools and rebuild ORTool0.
The patch was tested at `00ffda58db63fd5fd70a0c4acca2a21902e6f462`.

```sh
git apply /path/to/simulator/ORTool0-max-memory.patch
make -B -C Oberon0 ORTool0
ORTool0 Execute ComsTime.bin/im
```

The RAM limit is 112 KiB in both modes. For a linked binary, `/m` starts
RISC5 SP at `1C000H` and writes the same address to the boot header at byte
offset 24. Without `/m`, ORTool0 starts SP and writes the header at the 96 KiB
boundary for compatibility with programs using the 16 KiB heap. Byte offset
12 reports `1C000H` in both modes. Flags combine, for example `/ims` enables
interrupts, maximum memory, and SD card emulation.

To verify the boot header and SP, compile `MaxMemoryTest.Mod/as` with the
package's module symbols, then link it with `ORL Link MaxMemoryTest/i`.
Run `ORTool0 Execute MaxMemoryTest.bin` for the default and
`ORTool0 Execute MaxMemoryTest.bin/mw 1` for maximum memory.

On the board, configure the boot loader to start SP at `1C000H` and publish
that value at byte offsets 12 and 24 for a heap-free image. Leave space for the
startup and interrupt frames above the linked image.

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
