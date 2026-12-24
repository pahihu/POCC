MODULE SDDrive;
  (*Adapter for the supplied SPI-backed SDCard driver. Call Init before use.*)
  IMPORT SDCard;
  CONST SectorSize* = SDCard.SectorSize;
  TYPE Sector* = SDCard.Sector;

  PROCEDURE Init*;
  BEGIN SDCard.Init() END Init;

  PROCEDURE GetSector*(sectorNumber: INTEGER; VAR sector: Sector);
  BEGIN SDCard.GetSector(sectorNumber, sector) END GetSector;

  PROCEDURE PutSector*(sectorNumber: INTEGER; VAR sector: Sector);
  BEGIN SDCard.PutSector(sectorNumber, sector) END PutSector;
END SDDrive.
