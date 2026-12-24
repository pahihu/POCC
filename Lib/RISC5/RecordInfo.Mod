MODULE RecordInfo; (* ORP record ABI. Compile with /h. *)
  IMPORT Machine, SYSTEM;

  TYPE Base* = RECORD END;

  PROCEDURE Describe*(value: Base; VAR tag, words: INTEGER);
    VAR descriptor, size: INTEGER;
  BEGIN
    descriptor := SYSTEM.REG(1); (* R0 is the record address, R1 its dynamic type tag. *)
    SYSTEM.GET(descriptor, size);
    tag := descriptor; words := (size - Machine.RecordOverhead) DIV Machine.WordSize
  END Describe;

END RecordInfo.
