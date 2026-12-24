MODULE Storage; (*Phu 11.9.26*)

  IMPORT Main, SYSTEM;

  VAR allocated*: INTEGER;
    heapOrg*, heapLim*: LONGINT;

  PROCEDURE New(VAR ptr: LONGINT; tag: LONGINT);
    (*called by NEW via MT[0]; ptr and tag are pointers*)
    VAR p, size, lim: LONGINT;
  BEGIN
    SYSTEM.GET(tag, size);
    IF heapOrg + size < heapLim THEN
      p := heapOrg; INC(heapOrg, size);
    ELSE
      Main.Abort
    END ;
    ptr := p + 8;
    SYSTEM.PUT(p, tag);
    lim := p + size;
    INC(p, 4);
    INC(allocated, size);
    WHILE p < lim DO
      SYSTEM.PUT(p, 0);
      INC(p, 4)
    END
  END New;

  PROCEDURE Free(VAR ptr: LONGINT; tag: LONGINT);
    VAR size: LONGINT;
  BEGIN ASSERT(ptr # 0);
    SYSTEM.GET(tag, size);
    IF ptr - 8 + size = heapOrg THEN DEC(heapOrg, size) END ;
    ptr := 0
  END Free;

  PROCEDURE Dispose*(VAR ptr: LONGINT);
    VAR tag: LONGINT;
  BEGIN ASSERT(ptr # 0);
    SYSTEM.GET(ptr - 8, tag);
    Free(ptr, tag)
  END Dispose;

BEGIN Main.SetAllocFree(New, Free);
  heapOrg := Main.stackOrg;
  heapLim := Main.MemLim;
  allocated := 0
END Storage.
(* vim:set ts=2 sw=2 et: *)
