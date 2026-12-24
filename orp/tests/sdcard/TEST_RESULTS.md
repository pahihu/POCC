# Self-contained SDCard validation

The replacement SDCard.Mod was compiled with ORP 84094a3 and tested through
the production SDDrive/FlatDrive/FlatDir/FlatFiles/DBF/DBFIndex stack. SPI.Mod
is absent from the production build and SDCardIOTest's linked module list.

- All 10 SD/SPI integration programs passed, including the new
  SDCardAutoInitTest, which never calls SDCard.Init.
- All 4 host checks passed: raw-sector bytes, filesystem directory/data layout,
  linked-root/leaf boundary append, and DBF sidecar index contents.
- Separate SD v1/SDSC and legacy MMC simulator fixtures passed SDCardIOTest,
  including initialization, byte addressing, first/last sectors, both 512-byte
  blocks, write acceptance/busy completion, and readback verification.
- All 26 normal unit tests and 7 expected-trap tests passed, along with
  7 DBF memory checks and the isolated DBF-only build.

The simulator was built in an isolated local copy using simulator-r7-ocr.patch.
That patch provides complete CMD8 R7/CMD58 OCR replies and CardMode fixtures.
The target driver does not special-case the emulator. Native hardware/card
behavior was not tested. Default fixture CardMode is 0 (SDHC).

See results/sd-replacement-integration.log, sd-replacement-unit.log,
sd-replacement-build.log, sd-legacy-validation.log and SDCardIOTest-sdsc.log /
SDCardIOTest-mmc.log. Disposable risk.img files are not included in the package.
