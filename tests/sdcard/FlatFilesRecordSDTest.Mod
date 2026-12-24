MODULE FlatFilesRecordSDTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, Raw := FlatDir, F := FlatFiles, D := FlatDrive, SYSTEM, UART;
  TYPE
    Header = RECORD
      magic, version, sectorSize, capacity, freeHead, nextUnused, directory: INTEGER;
      reserved: ARRAY 996 OF BYTE
    END;
    Entry = RECORD
      name: ARRAY 20 OF CHAR;
      size, modified, head: INTEGER
    END;
    Directory = RECORD
      magic, next: INTEGER;
      entries: ARRAY 31 OF Entry;
      reserved: ARRAY 24 OF BYTE
    END;
  VAR header: Header; directory: Directory; f: F.File; value: INTEGER;
BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  ASSERT(SYSTEM.SIZE(Header) = SDDrive.SectorSize);
  ASSERT(SYSTEM.SIZE(Entry) = 32);
  ASSERT(SYSTEM.SIZE(Directory) = SDDrive.SectorSize);
  WatchDog.Disable; SDDrive.Init; D.Format(32); ASSERT(D.res = D.OK);
  WatchDog.SetSeconds(456);
  Raw.Create(f, "structured"); ASSERT(f.open);
  ASSERT(F.WriteInt(f, 42)); Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);

  (*Read the filesystem's native records directly through the BYTE-array API.*)
  SDDrive.GetSector(0, header); SDDrive.GetSector(1, directory);
  ASSERT((header.magic = 3153464FH) & (header.version = 3));
  ASSERT((header.sectorSize = 1024) & (header.capacity = 32));
  ASSERT((header.freeHead = 0) & (header.nextUnused = 5) & (header.directory = 1));
  ASSERT((directory.magic = 32524944H) & (directory.next = 0));
  ASSERT(directory.entries[0].name = "structured");
  ASSERT((directory.entries[0].size = 4) & (directory.entries[0].modified = 456));
  ASSERT(directory.entries[0].head = 2);

  (*Reject the old directory layout before interpreting its entries.*)
  header.version := 1; SDDrive.PutSector(0, header);
  D.Mount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Corrupt);
  header.version := 2; SDDrive.PutSector(0, header);
  D.Mount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Corrupt); header.version := 3;

  (*Write native records back and verify that FlatFiles reads those fields.*)
  directory.entries[0].name := "renamed"; directory.entries[0].modified := 789;
  SDDrive.PutSector(0, header); SDDrive.PutSector(1, directory);
  D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "structured");
  ASSERT((~f.open) & (D.res = D.NotFound)); Raw.Open(f, "renamed");
  ASSERT((f.open) & (f.size = 4) & (f.modified = 789));
  ASSERT(F.ReadInt(f, value)); ASSERT(value = 42);
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("FlatFilesRecordSDTest PASS"); Out.Ln; Main.Abort
END FlatFilesRecordSDTest.
