# Flat filesystem image tool

`flatsystem.py` edits raw ComsTime Flat filesystem v3 images from the host.
It needs Python 3.8 or later and uses the standard library. The image
defaults to `risk.img` in the current working directory. To select another
image, place `-i IMAGE` before the command.

| Command | Operation |
| --- | --- |
| `python3 flatsystem.py ls -l 'pub.*'` | List matching names with their byte sizes and UTC modification times. |
| `python3 flatsystem.py put index.html pub.index.html` | Import a file under an exact Flat name. Omit the name to use the host basename. |
| `python3 flatsystem.py get pub.index.html saved.html` | Extract a file to a host path. |
| `python3 flatsystem.py rm pub.index.html pub.info.txt` | Delete exact names and reclaim their file and index sectors. |
| `python3 flatsystem.py cp public.dbf backup.dbf` | Copy a file inside the image. |
| `python3 flatsystem.py mv backup.dbf archived.dbf` | Rename a file inside the image. |
| `python3 flatsystem.py -i new.img mkfs` | Create an empty 384 MiB image. |

`put` and `get` copy bytes exactly by default, including plain text files,
DBFs, and RISC5 binaries. Use `--text` on either command to normalize CRLF
and bare CR to LF without changing the encoding. Flat files store raw bytes.
Flat names are case-sensitive and contain 1–19 Latin-1 bytes. They have no
directory components or implicit task prefix. Imports record the host file's
modification time in the Flat directory.

`put`, `get`, `cp`, and `mv` require `--force` to replace an existing
destination. `mkfs --force` replaces an entire image. `mkfs --sectors N`
sets the volume size in 1,024-byte sectors. Add `--image-sectors M` to make
the backing image larger than the volume.

Close ORTool0 before editing its image. Each image edit builds a replacement
beside the original and publishes it atomically after success. The edit may
need temporary disk space comparable to the image's allocated space.
Concurrent host edits use an exclusive `.flatsystem.lock` sidecar. If a
process is killed and leaves that sidecar, remove it after confirming that
no editor is still running.

Run `make test-flat-host` with the normal ORP, ORL, and ORTool0 toolchain
to verify host commands and bidirectional I/O across the second FlatDir
index root using a disposable image.
