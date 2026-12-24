# Self-contained SPI SD/MMC driver

SDCard.Mod accesses the same data/control registers as BootSPI (-48/-44), uses
CARD0 selection and the existing fast/word control bits, and has no SPI module
dependency. InitSPI is called automatically in the module body.

The attached interface is retained: SectorLength = 1024, Sector = ARRAY 1024 OF
BYTE, GetSector(src: INTEGER; VAR dst: Sector), and PutSector(dst: INTEGER;
VAR src: Sector). Each logical sector maps to two consecutive 512-byte card
blocks. Additional package compatibility exports are SectorSize, Init,
SetVerify, and SizeToSectors. Init is idempotent; normal callers need not call it.

Initialization emits at least 80 clocks with the card deselected at slow SPI
speed, enters idle with CMD0, and checks the complete CMD8 voltage/echo response.
SD v2 uses HCS in ACMD41; legacy SD uses ACMD41 without HCS. Illegal CMD55 on a
legacy card selects MMC CMD1 initialization. CMD58 OCR distinguishes SDHC block
addressing from SDSC byte addressing; byte-addressed cards receive CMD16(512).
Each control/response/token/busy wait has a finite retry limit and asserts on
failure, matching the original driver's assertion-based interface.

Reads issue CMD17, wait for FE, transfer exactly 512 payload bytes in word mode,
then switch to byte mode for both CRC bytes. Writes issue CMD24, send a gap byte
and FE, transfer 512 bytes in byte mode, send both CRC bytes, consume a fresh
accepted data-response token, and wait until the card is no longer busy before
deselecting. Byte writes work with controllers whose WORD acceleration only
applies to reads. Dummy clocks follow deselection. SetVerify(TRUE) rereads and
compares both written blocks without allocating another sector buffer; this is
readback verification, not CRC16 validation.

The legacy driver's stale write-response variable and CRC transfers left in
word mode are corrected. Commands still use CRC7 values 95H/87H for CMD0/CMD8
and dummy CRC otherwise, with the normal SPI-mode default of CRC disabled.
Existing logical sector data/file formats are unchanged.

Verification uses the ComsTime production SDDrive/FlatDrive/FlatDir/FlatFiles
and DBF stack. The simulator patch in tests/sdcard supplies complete R7/OCR
responses and selectable SDHC/SDSC/legacy-MMC fixtures. The default upstream
emulator's abbreviated initialization responses are insufficient for validating
real-card negotiation. See tests/sdcard/README.md for applying the patch.
No physical board/card was available; results establish simulator behavior,
not electrical timing or compatibility with every card/controller variant.
