MODULE DBFTypes;
  (*Shared static layout; applications use DBF and DBFIndex. No executable code.*)
  IMPORT F := FlatFiles;
  CONST
    MaxFields* = 128; MaxRecord* = 4000; MaxKey* = 100;
    OK* = 0; IOError* = 1; BadArgument* = 2; Closed* = 3;
    Corrupt* = 4; Unsupported* = 5; WrongType* = 6; NoRecord* = 7;
    Empty* = 8; Overflow* = 9; BufferSmall* = 10; NotFound* = 11;
    StaleIndex* = 12; NoIndex* = 13;
  TYPE
    FieldName* = ARRAY 11 OF CHAR;
    Field* = RECORD
      name*: FieldName;
      type*: CHAR;
      length*, precision*: INTEGER
    END;
    Definition* = ARRAY MaxFields OF Field;
    Table* = RECORD
      fields*: Definition;
      fieldCount*, recordCount*, recordSize*, recordNo*: INTEGER;
      deleted*: BOOLEAN;
      dbf*, dbt*, idx*: F.File;
      indexName*: F.Name;
      indexCount*, indexPos*: INTEGER;
      indexValid*: BOOLEAN;
      keyProc*: PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
      offsets*: ARRAY MaxFields OF INTEGER;
      headerSize*, nextBlock*: INTEGER;
      loaded*: BOOLEAN;
      readRecord*: PROCEDURE(VAR table: Table; number: INTEGER): INTEGER;
      calculateKey*: PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR): INTEGER;
      data*: ARRAY MaxRecord OF BYTE
    END;
    Key* = ARRAY MaxKey+1 OF CHAR;
    KeyProc* = PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
END DBFTypes.
