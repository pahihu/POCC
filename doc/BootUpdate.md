# Paired SD boot and application updates

The fixed PROM loads `BootSelector.bin` from the existing Flat v3 boot sector. The selector reads the SD journal and starts the selected `BootManager.bin`. The manager offers TCP updates on port 1503 for eight seconds of inactivity and then starts the selected application. `AppName` in `BootManager.Mod` defines the application name the manager loads. If you change it, use the same name with `provision --app-name`. Application images occupy the paired application slots on the card.

## Provision an image

Build with `make boot-update`. Compile and link your application with ORP and `ORL Link YourApplication/i`. Each boot and application image must be an ORL-linked, address-zero RISC5 binary of at most 110 KiB. The handoff runs from the 2 KiB region at `1B800H` and passes the detected RAM limit to the incoming image as its memory ceiling and initial SP. Interrupts are disabled during the handoff. The example and the boot manager enable interrupts through their normal startup.

```sh
umask 077
python3 -c 'import secrets, sys; sys.stdout.buffer.write(secrets.token_bytes(32))' > update.key
python3 flatsystem.py -i risk.img mkfs 512m
python3 sd_update.py provision risk.img --selector BootSelector.bin \
  --boot BootManager.bin --app BootAppExample.bin --key-file update.key
ORTool0 Execute prom.mem/ims
```

Provisioning can also use an existing Flat v3 image and preserves its directory and files. It extends the image as needed. When copying the resulting image to a card, ensure the card has room for the complete image. The manager uses the ESP8266's existing Wi-Fi configuration by default. To join a network explicitly, set `SSID` and `WiFiPassword` in `BootManager.Mod` before building.

## Start a dynamic application

Set `AppName` in `BootManager.Mod` to `MyApp.rsc` and rebuild with `make boot-update`. Compile `MyApp.Mod` with `ORP Compile MyApp.Mod/as` using the same symbol files as the boot manager. Copy the object and each dependency that is absent from the manager to the Flat volume:

```sh
python3 flatsystem.py -i risk.img put MyApp.rsc
```

The `.rsc` suffix is case-sensitive. Use the module's exact name, up to 15 characters before the suffix. `Modules.Load` initializes the imports and runs the application body in the boot manager's low-priority task. The body can install its own tasks with `COberon.InstallLo` or `COberon.InstallHi` and return. The scheduler is already running. See [Modules.md](Modules.md) for object compatibility and RAM limits.

Paired provisioning still takes a linked `.bin` for the application slot. The manager reads `.rsc` applications from the Flat volume, so `stage-app` and `swap` govern the binary slots only. Use `--app-name MyApp.rsc` when provisioning to match the manager. If a dynamic application fails to load during a trial, the board reboots so the selector can restore the permanent pair. A permanent manager with a failed load enters the recovery window if TCP is available.

## Update and promote

```sh
python3 sd_update.py status device
python3 sd_update.py stage-boot device NewBoot.bin --key-file update.key
python3 sd_update.py stage-app device NewApp.bin --key-file update.key
python3 sd_update.py trial device --key-file update.key
python3 sd_update.py status device
python3 sd_update.py swap device --key-file update.key
```

Stage either image or both. The trial command fills an unstaged slot by copying its permanent counterpart, verifies the pair, and restarts the board. The selector records the trial attempt before launching it. The new application calls `BootSlots.Confirm()` after its startup checks pass. This marks the pair healthy. The remote `swap` command promotes both images together only after confirmation and retains the former permanent pair on the other side. The next update can overwrite that side.

A trial that resets before confirmation is marked failed and the permanent pair boots. A hang requires a board reset or an independent watchdog that resets the board. A confirmed trial that reboots before promotion also returns to the permanent pair and remains eligible for promotion.

`BootAppExample.Mod` illustrates exposing the updater from a running application. Call `BootUpdate.Window(port, 0, AppName)` from a dedicated low-priority COberon task after confirming health to keep TCP management available during normal operation. An application that leaves TCP port 1503 to the boot manager can be managed during the next boot window. The `reboot` command is also available. Allow the PROM's serial wait and the update window to complete when checking which application started.

Update operations use a 32-byte shared key and authenticate commands with HMAC-SHA256. The binary digest is covered by the command and checked against the bytes read back from SD. TCP payloads and status are visible to peers that can observe the connection. Use a unique key for each card and keep a copy with the host tools.

## On-card layout

Addresses below use Flat v3 logical sectors of 1024 bytes relative to the volume capacity. Flat filesystem operations stop at the capacity boundary.

| Relative sectors | Contents |
| --- | --- |
| 0–111 | Fixed selector loaded by the existing PROM |
| 112–113 | Alternating journal records with generation and CRC-32 |
| 114 | Per-card update key and application name |
| 115–224 | A boot |
| 225–334 | A application |
| 335–444 | B boot |
| 445–554 | B application |

Staging invalidates a temporary slot in the journal before overwriting it. Journal updates preserve a previously valid record and promotion changes one pointer for both images. Avoid replacing the fixed selector with the standalone `flatsystem.py boot` command on a provisioned card.
