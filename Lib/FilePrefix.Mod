MODULE FilePrefix;
  TYPE
    Name* = ARRAY 4 OF CHAR;  (*up to three characters followed by 0X*)
    Source* = PROCEDURE(VAR prefix: Name);

  VAR source*: Source;

  PROCEDURE SetSource*(read: Source);
  BEGIN source := read
  END SetSource;

BEGIN source := NIL
END FilePrefix.
