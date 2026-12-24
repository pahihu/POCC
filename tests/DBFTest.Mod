MODULE DBFTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DateTime, DBF;
  VAR t: DBF.Table; def: ARRAY 6 OF DBF.Field;
    date, actualDate: DateTime.Date;
    text: ARRAY 1025 OF CHAR; memo: ARRAY 1025 OF CHAR;
    small: ARRAY 3 OF CHAR; raw: ARRAY 512 OF BYTE;
    file: F.File; i, n, value: INTEGER; real: REAL; yes: BOOLEAN;

  PROCEDURE Field(index: INTEGER; name: ARRAY OF CHAR; kind: CHAR; length, precision: INTEGER);
  BEGIN def[index].name := name; def[index].type := kind;
    def[index].length := length; def[index].precision := precision
  END Field;

  PROCEDURE Dump(name: ARRAY OF CHAR);
    VAR f: F.File; b: BYTE; good: BOOLEAN; i: INTEGER;
  BEGIN Raw.Open(f, name); ASSERT(f.open); Out.String("FILE "); Out.String(name); Out.Ln;
    FOR i := 0 TO f.size-1 DO
      good := F.ReadByte(f, b); ASSERT(good);
      Out.Char(CHR(ORD("A") + b DIV 16)); Out.Char(CHR(ORD("A") + b MOD 16))
    END;
    Out.Ln; Out.String("END FILE"); Out.Ln; Raw.Close(f)
  END Dump;

BEGIN
  Raw.Init(file);
  WatchDog.Disable; SDDrive.Reset(256); D.Format(256); ASSERT(D.res = D.OK);
  DateTime.SetEpoch(2026, 11, 16, 0, 0, 0); WatchDog.SetSeconds(0);
  Field(0, "NAME", "C", 12, 0); Field(1, "COUNT", "N", 11, 0);
  Field(2, "PRICE", "N", 12, 2); Field(3, "ACTIVE", "L", 1, 0);
  Field(4, "BIRTH", "D", 8, 0); Field(5, "NOTE", "M", 10, 0);
  DBF.Init(t); ASSERT(DBF.Create(t, "people", def)); ASSERT(t.fieldCount = 6);
  ASSERT(t.recordSize = 55); ASSERT(t.recordCount = 0);
  ASSERT(DBF.FieldIndex(t, "price") = 2); ASSERT(DBF.FieldIndex(t, "absent") = -1);
  ASSERT(DBF.res = DBF.NotFound); ASSERT(~DBF.ReadRecord(t, 0));
  ASSERT(DBF.Blank(t)); ASSERT(~DBF.ReadInteger(t, 1, value)); ASSERT(DBF.res = DBF.Empty);
  ASSERT(~DBF.ReadBoolean(t, 3, yes)); ASSERT(DBF.res = DBF.Empty);
  ASSERT(~DBF.ReadDate(t, 4, actualDate)); ASSERT(DBF.res = DBF.Empty);
  ASSERT(DBF.ReadMemo(t, 5, text)); ASSERT(text = "");
  ASSERT(~DBF.WriteInteger(t, 2, 1)); ASSERT(DBF.res = DBF.WrongType);
  ASSERT(~DBF.WriteString(t, 6, "x")); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.WriteString(t, 0, "Alice"));
  ASSERT(~DBF.WriteString(t, 0, "too many characters")); ASSERT(DBF.res = DBF.Overflow);
  ASSERT(DBF.ReadString(t, 0, text)); ASSERT(text = "Alice");
  ASSERT(~DBF.ReadString(t, 0, small)); ASSERT(DBF.res = DBF.BufferSmall);
  FOR i := -11 TO 11 DO
    ASSERT(DBF.WriteInteger(t, 1, i)); ASSERT(DBF.ReadInteger(t, 1, value)); ASSERT(value = i)
  END;
  ASSERT(DBF.WriteInteger(t, 1, 80000000H));
  ASSERT(DBF.ReadInteger(t, 1, value)); ASSERT(value = 80000000H);
  ASSERT(DBF.WriteReal(t, 2, -123.25));
  ASSERT(DBF.ReadReal(t, 2, real)); ASSERT(ABS(real + 123.25) < 0.001);
  ASSERT(DBF.WriteBoolean(t, 3, TRUE)); ASSERT(DBF.ReadBoolean(t, 3, yes)); ASSERT(yes);
  date.year := 2000; date.month := 2; date.day := 29;
  ASSERT(DBF.WriteDate(t, 4, date)); date.year := 1900;
  ASSERT(~DBF.WriteDate(t, 4, date)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.ReadDate(t, 4, actualDate)); ASSERT(actualDate.year = 2000);
  ASSERT(actualDate.month = 2); ASSERT(actualDate.day = 29);
  FOR i := 0 TO 1022 DO memo[i] := CHR(ORD("a") + i MOD 26) END; memo[1023] := 0X;
  ASSERT(DBF.WriteMemo(t, 5, memo)); ASSERT(DBF.ReadMemo(t, 5, text)); ASSERT(text = memo);
  ASSERT(~DBF.ReadMemo(t, 5, small)); ASSERT(DBF.res = DBF.BufferSmall);
  ASSERT(DBF.WriteRecord(t)); ASSERT(DBF.Sync(t)); ASSERT(t.recordCount = 1);
  ASSERT(DBF.Close(t)); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  ASSERT(DBF.Open(t, "people")); ASSERT(DBF.ReadRecord(t, 0));
  ASSERT(DBF.ReadString(t, 0, text)); ASSERT(text = "Alice");
  ASSERT(DBF.ReadInteger(t, 1, value)); ASSERT(value = 80000000H);
  ASSERT(DBF.ReadReal(t, 2, real)); ASSERT(ABS(real+123.25) < 0.001);
  ASSERT(DBF.ReadDate(t, 4, actualDate)); ASSERT(actualDate.year = 2000);
  ASSERT(DBF.ReadMemo(t, 5, text)); ASSERT(text = memo);
  (*Replacement allocates fresh blocks, including a terminator across a block boundary.*)
  memo[511] := 0X; ASSERT(DBF.WriteMemo(t, 5, memo));
  ASSERT(DBF.ReadMemo(t, 5, text)); ASSERT(text = memo);
  ASSERT(DBF.WriteRecord(t)); ASSERT(DBF.Blank(t));
  ASSERT(DBF.WriteString(t, 0, "Bob")); ASSERT(DBF.WriteInteger(t, 1, 7FFFFFFFH));
  ASSERT(DBF.WriteReal(t, 2, 12.34)); ASSERT(DBF.WriteBoolean(t, 3, FALSE));
  ASSERT(DBF.WriteMemo(t, 5, "Second memo")); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(DBF.ReadInteger(t, 1, value)); ASSERT(value = 7FFFFFFFH);
  ASSERT(DBF.ReadReal(t, 2, real)); ASSERT(ABS(real-12.34) < 0.001);
  ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(t.deleted);
  ASSERT(DBF.SetDeleted(t, FALSE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.Close(t));
  (*Inspect actual disk layout independently of DBF decoding.*)
  Raw.Open(file, "people.DBF"); ASSERT(file.open); n := Raw.Read(file, raw, 32); ASSERT(n = 32);
  ASSERT(raw[0] = 83H); ASSERT(raw[1] = 126); ASSERT(raw[2] = 11); ASSERT(raw[3] = 16);
  ASSERT(raw[4] = 2); ASSERT(raw[8] = 225); ASSERT(raw[10] = 55);
  Raw.Seek(file, 224); ASSERT(D.res = D.OK); ASSERT(F.ReadByte(file, raw[0])); ASSERT(raw[0] = 0DH);
  ASSERT(F.ReadByte(file, raw[0])); ASSERT(raw[0] = 20H);
  Raw.Seek(file, 225+1+12); ASSERT(D.res = D.OK); n := Raw.Read(file, raw, 11); ASSERT(n = 11);
  ASSERT(raw[0] = ORD("-")); ASSERT(raw[1] = ORD("2"));
  Raw.Seek(file, 335); ASSERT(D.res = D.OK); ASSERT(F.ReadByte(file, raw[0])); ASSERT(raw[0] = 1AH);
  Raw.Close(file);
  Raw.Open(file, "people.DBT"); ASSERT(file.open); ASSERT(file.size = 3584);
  ASSERT(F.ReadInt(file, value)); ASSERT(value = 7);
  Raw.Seek(file, 4*512+511); ASSERT(D.res = D.OK); ASSERT(F.ReadByte(file, raw[0])); ASSERT(raw[0] = 1AH);
  ASSERT(F.ReadByte(file, raw[0])); ASSERT(raw[0] = 1AH); Raw.Close(file);
  Dump("people.DBF"); Dump("people.DBT");
  (*Externally produced text variants and malformed field data.*)
  Raw.Open(file, "people.DBF"); Raw.Seek(file, 225+36); ASSERT(D.res = D.OK); ASSERT(F.WriteChar(file, "y"));
  Raw.Seek(file, 225+13); ASSERT(D.res = D.OK);
  FOR i := 0 TO 10 DO ASSERT(F.WriteChar(file, "9")) END;
  Raw.Close(file); ASSERT(DBF.Open(t, "people")); ASSERT(DBF.ReadRecord(t, 0));
  ASSERT(DBF.ReadBoolean(t, 3, yes)); ASSERT(yes);
  value := 42; ASSERT(~DBF.ReadInteger(t, 1, value)); ASSERT(DBF.res = DBF.Overflow); ASSERT(value = 42);
  ASSERT(DBF.Close(t));
  (*Create must not remove an existing memo sidecar if it fails.*)
  Raw.Create(file, "occupied.DBT"); ASSERT(file.open); ASSERT(F.WriteInt(file, 123)); Raw.Close(file);
  ASSERT(~DBF.Create(t, "occupied", def)); ASSERT(DBF.res = DBF.IOError);
  Raw.Open(file, "occupied.DBT"); ASSERT(file.open); ASSERT(F.ReadInt(file, value)); ASSERT(value = 123); Raw.Close(file);
  Raw.Open(file, "occupied.DBF"); ASSERT(~file.open); ASSERT(D.res = D.NotFound);
  (*The 20-byte Name leaves 15 basename characters plus .DBF/.DBT and NUL.*)
  ASSERT(~DBF.Create(t, "1234567890123456", def)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.Create(t, "123456789012345", def)); ASSERT(DBF.Close(t));
  Raw.Delete("123456789012345.DBF"); ASSERT(D.res = D.OK); Raw.Delete("123456789012345.DBT"); ASSERT(D.res = D.OK);
  (*No-memo schema, duplicate names, invalid lengths and repeated opens.*)
  Field(5, "NOTE", "C", 10, 0); ASSERT(DBF.Create(t, "plain", def)); ASSERT(DBF.Close(t));
  ASSERT(DBF.Open(t, "plain")); ASSERT(~DBF.Open(t, "people")); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.Close(t)); Field(1, "name", "N", 11, 0);
  ASSERT(~DBF.Create(t, "bad", def)); ASSERT(DBF.res = DBF.BadArgument);
  Field(1, "COUNT", "N", 11, 0); Field(5, "NOTE", "M", 9, 0);
  ASSERT(~DBF.Create(t, "bad", def)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(~DBF.ReadRecord(t, 0)); ASSERT(DBF.res = DBF.Closed);
  D.Unmount(); ASSERT(D.res = D.OK); Out.String("DBFTest PASS"); Out.Ln; Main.Abort
END DBFTest.
