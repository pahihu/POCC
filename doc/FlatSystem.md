# Flat filesystem image tool

`flatsystem.py` edits raw POCC Flat filesystem v3 images from the host.
It needs Python 3.8 or later and uses the standard library. The image
defaults to `risk.img` in the current working directory. To select another
image, place `-i IMAGE` before the command.

| Command | Operation |
| --- | --- |
| `python3 flatsystem.py ls -l 'pub.*'` | List matching names with their byte sizes and UTC modification times. |
| `python3 flatsystem.py put index.html pub.index.html` | Import a file under an exact Flat name. Omit the name to use the host basename. |
| `python3 flatsystem.py put web/` | Import all regular files in the directory and its subdirectories using their basenames. |
| `python3 flatsystem.py get pub.index.html saved.html` | Extract a file to a host path. |
| `python3 flatsystem.py rm pub.index.html pub.info.txt` | Delete exact names and reclaim their file and index sectors. |
| `python3 flatsystem.py cp public.dbf backup.dbf` | Copy a file inside the image. |
| `python3 flatsystem.py mv backup.dbf archived.dbf` | Rename a file inside the image. |
| `python3 flatsystem.py -i new.img mkfs` | Create an empty 384 MiB image. |
| `python3 flatsystem.py -i new.img mkfs 512m` | Create a 512 MiB image with a Flat volume that fills it. |
| `python3 flatsystem.py boot ComsTime.bin` | Install or replace the raw SD boot program. |

`put` and `get` copy bytes exactly by default, including plain text files,
DBFs, and RISC5 binaries. Use `--text` on either command to normalize CRLF
and bare CR to LF without changing the encoding. Flat files store raw bytes.
Flat names are case-sensitive and contain 1–19 Latin-1 bytes. They have no
directory components or implicit task prefix. Imports record the host file's
modification time in the Flat directory.

When the source is a directory, omit the optional Flat filename. The import
skips symbolic links, special files, and the destination image itself.
Basenames must be unique across the source tree, even with `--force`.
`--text` and `--force` apply to every file. The whole import is published
in one edit, so a name conflict, invalid filename, or full volume leaves the
original image unchanged.

`put`, `get`, `cp`, and `mv` require `--force` to replace an existing
destination. `mkfs --force` replaces an entire image. `mkfs --sectors N`
sets the volume size in 1,024-byte sectors. Add `--image-sectors M` to make
the backing image larger than the volume. The optional positional size accepts
whole numbers with `m` for MiB or `g` for GiB, so `mkfs 1g` creates a
1,073,741,824-byte image. With a positional size, use `--sectors N` if
you want a smaller Flat volume within that image.

## Booting

Build the combined GateMate PROM with `make prom` (ORP and ORX from
Oberon07-tools). The build checks the 512-word limit and emits a padded
`prom.mem`. Prepare and boot an SD image as follows.

```sh
python3 flatsystem.py mkfs
python3 flatsystem.py boot ComsTime.bin
ORTool0 Execute prom.mem/s
```

An existing Flat v3 image only needs the `boot` command. It writes the
ORL-linked, address-zero `.bin` at byte offset `capacity * 1024`
(512-byte SD block `capacity * 2`) just beyond the Flat volume. It overwrites
the program's occupied blocks there and extends the image as needed to
provide a 112 KiB boot area. A marker at byte offset 28 in the reserved
portion of the Flat superblock tells the PROM that a boot area exists.
The Flat directory and allocator use the original volume capacity.
The PROM uses block-addressed SDHC/SDXC cards.

After reset the PROM advertises the serial upload protocol for 10 seconds.
Use `python3 upload.py PORT PROGRAM.bin` at 115200 baud during that window
with pySerial installed.
The PROM runs a completed upload automatically after the final ACK. If the
serial window expires it tries the SD image. If the SD attempt fails it
advertises serial upload again. Add `i` to the simulator flags for programs
that require timer interrupts, for example `ORTool0 Execute prom.mem/is`.

Both paths accept up to 112 KiB of image data. The PROM detects 112 KiB
or 8 MiB of RAM, writes that limit to the boot header at offsets 12 and 24,
sets SP to that limit, and enters at address zero. Leave room for startup
and runtime stack frames below SP. To emulate the 8 MiB board, add `l`,
for example `ORTool0 Execute prom.mem/ils`.

Close ORTool0 before editing its image. Each image edit builds a replacement
beside the original and publishes it atomically after success. The edit may
need temporary disk space comparable to the image's allocated space.
Concurrent host edits use an exclusive `.flatsystem.lock` sidecar. If a
process is killed and leaves that sidecar, remove it after confirming that
no editor is still running.

Run `make test-flat-host` with the normal ORP, ORL, and ORTool0 toolchain
to verify host commands and bidirectional I/O across the second FlatDir
index root using a disposable image.
