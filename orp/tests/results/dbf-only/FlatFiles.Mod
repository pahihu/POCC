MODULE FlatFiles;
  IMPORT D := FlatDrive, Dir := FlatDir, SYSTEM;
  CONST MaxName* = Dir.MaxName; MaxFileSize* = Dir.MaxFileSize;
  TYPE Name* = Dir.Name; File* = Dir.File; FilePtr* = POINTER TO File;
  VAR res*: INTEGER;

  PROCEDURE FileView*(VAR f: File): FilePtr;
    (*Borrow the caller's descriptor for as long as it remains alive.*)
  BEGIN RETURN SYSTEM.VAL(FilePtr, SYSTEM.ADR(f))
  END FileView;

  PROCEDURE ReadByte*(VAR f: File; VAR value: BYTE): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE; n: INTEGER;
  BEGIN n := Dir.Read(f, b, 1); IF n = 1 THEN value := b[0] END; res := D.res
    RETURN n = 1
  END ReadByte;

  PROCEDURE WriteByte*(VAR f: File; value: BYTE): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE; n: INTEGER;
  BEGIN b[0] := value; n := Dir.Write(f, b, 1); res := D.res
    RETURN n = 1
  END WriteByte;

  PROCEDURE ReadInt*(VAR f: File; VAR value: INTEGER): BOOLEAN;
    VAR b: ARRAY 4 OF BYTE; n: INTEGER;
  BEGIN n := 0;
    D.SetResult(D.OK);
    IF Dir.Valid(f) THEN
      IF f.size - f.pos < 4 THEN D.SetResult(D.EndOfFile)
      ELSE n := Dir.Read(f, b, 4); IF n = 4 THEN value := D.Get32(b, 0) END
      END
    END; res := D.res
    RETURN n = 4
  END ReadInt;

  PROCEDURE WriteInt*(VAR f: File; value: INTEGER): BOOLEAN;
    VAR b: ARRAY 4 OF BYTE; n: INTEGER;
  BEGIN D.Put32(b, 0, value); n := Dir.Write(f, b, 4); res := D.res
    RETURN n = 4
  END WriteInt;

  PROCEDURE ReadChar*(VAR f: File; VAR value: CHAR): BOOLEAN;
    VAR b: BYTE; good: BOOLEAN;
  BEGIN good := ReadByte(f, b); IF good THEN value := CHR(b) END; res := D.res
    RETURN good
  END ReadChar;

  PROCEDURE WriteChar*(VAR f: File; value: CHAR): BOOLEAN;
    VAR b: BYTE;
  BEGIN b := ORD(value)
    RETURN WriteByte(f, b)
  END WriteChar;

  PROCEDURE ReadBoolean*(VAR f: File; VAR value: BOOLEAN): BOOLEAN;
    VAR b: BYTE; good: BOOLEAN;
  BEGIN good := ReadByte(f, b);
    IF good THEN
      IF b > 1 THEN D.SetResult(D.Corrupt); good := FALSE ELSE value := b = 1 END
    END; res := D.res
    RETURN good
  END ReadBoolean;

  PROCEDURE WriteBoolean*(VAR f: File; value: BOOLEAN): BOOLEAN;
    VAR b: BYTE;
  BEGIN IF value THEN b := 1 ELSE b := 0 END
    RETURN WriteByte(f, b)
  END WriteBoolean;

  PROCEDURE ReadReal*(VAR f: File; VAR value: REAL): BOOLEAN;
    VAR bits: INTEGER; good: BOOLEAN;
  BEGIN good := ReadInt(f, bits); IF good THEN value := SYSTEM.VAL(REAL, bits) END; res := D.res
    RETURN good
  END ReadReal;

  PROCEDURE WriteReal*(VAR f: File; value: REAL): BOOLEAN;
  BEGIN RETURN WriteInt(f, SYSTEM.VAL(INTEGER, value)) END WriteReal;

  PROCEDURE ReadSet*(VAR f: File; VAR value: SET): BOOLEAN;
    VAR bits: INTEGER; good: BOOLEAN;
  BEGIN good := ReadInt(f, bits); IF good THEN value := SYSTEM.VAL(SET, bits) END; res := D.res
    RETURN good
  END ReadSet;

  PROCEDURE WriteSet*(VAR f: File; value: SET): BOOLEAN;
  BEGIN RETURN WriteInt(f, SYSTEM.VAL(INTEGER, value)) END WriteSet;

BEGIN res := D.res
END FlatFiles.
