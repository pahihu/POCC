MODULE DBFTypes;
  (*Shared static layout; applications use DBF and DBFIndex. No executable code.*)
  IMPORT F := FlatDir;
  CONST
    MaxFields* = 128; MaxRecord* = 4000; MaxKey* = 100;
    OK* = 0; IOError* = 1; BadArgument* = 2; Closed* = 3;
    Corrupt* = 4; Unsupported* = 5; WrongType* = 6; NoRecord* = 7;
    Empty* = 8; Overflow* = 9; BufferSmall* = 10; NotFound* = 11;
    StaleIndex* = 12; NoIndex* = 13;
    LoadedBit* = 0; DeletedBit* = 1; IndexValidBit* = 2;
  TYPE
    FieldName* = ARRAY 11 OF CHAR;
    Field* = RECORD
      name*: FieldName;
      type*: CHAR;
      length*, precision*: INTEGER
    END;
    Definition* = ARRAY MaxFields OF Field;
    FieldDesc* = RECORD
      name*: FieldName;
      type*: CHAR;
      length*, precision*: BYTE
    END;
    Table* = RECORD
      fields*: ARRAY MaxFields OF FieldDesc;
      fieldCount*, recordCount*, recordSize*, recordNo*: INTEGER;
      flags*: SET;
      dbf*, dbt*, idx*: F.File;
      indexName*: F.Name;
      indexCount*, indexPos*: INTEGER;
      keyProc*: PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
      offsets*: ARRAY MaxFields OF INTEGER;
      headerSize*, nextBlock*: INTEGER;
      (*Optional per-table extension hooks; NIL means no extension.*)
      beforeWrite*, afterWrite*, onClose*: PROCEDURE(VAR table: Table): INTEGER;
      onSelect*: PROCEDURE(VAR table: Table);
      indexKey*: ARRAY MaxKey+1 OF CHAR;
      data*: ARRAY MaxRecord OF BYTE
    END;
    Hook* = PROCEDURE(VAR table: Table): INTEGER;
    Notification* = PROCEDURE(VAR table: Table);
    Key* = ARRAY MaxKey+1 OF CHAR;
    KeyProc* = PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
END DBFTypes.
