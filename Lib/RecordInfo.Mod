MODULE RecordInfo; (* ORPC record ABI, used on Cortex-M and the host. *)
  IMPORT Machine, SYSTEM;

  TYPE Base* = RECORD END;

  PROCEDURE Describe*(value: Base; VAR tag, words: INTEGER);
    VAR size: INTEGER;
  BEGIN
    (* The first record word points to the descriptor. *)
    SYSTEM.GET(SYSTEM.ADR(value), tag);
    SYSTEM.GET(tag + Machine.WordSize, size);
    words := size DIV Machine.WordSize
  END Describe;

END RecordInfo.
