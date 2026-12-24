MODULE Storage; (*ComsTime heap and mark/sweep collector*)
  IMPORT Main, SYSTEM;

  CONST Quantum = 32; PageSize = 256; Header = 8;
    ImageEnd = 16; RootAdr = 20; NextOffset = 32; SizeOffset = 44; DataOffset = 52; CodeOffset = 56;
    FreeBlock = -1; Marked = -2; EndOfQueue = 1;

  VAR allocated*, heapOrg*, heapLim*, stackReserve*: INTEGER;
    free, pages, pending: INTEGER;

  PROCEDURE Round(size: INTEGER): INTEGER;
  BEGIN RETURN (size + Quantum - 1) DIV Quantum * Quantum
  END Round;

  PROCEDURE BlockSize(p: INTEGER): INTEGER;
    VAR size, mark: INTEGER;
  BEGIN
    SYSTEM.GET(p, size); SYSTEM.GET(p + 4, mark);
    IF mark # FreeBlock THEN SYSTEM.GET(size, size); size := Round(size) END
    RETURN size
  END BlockSize;

  PROCEDURE PutFree(p, size, next: INTEGER);
  BEGIN SYSTEM.PUT(p, size); SYSTEM.PUT(p + 4, FreeBlock); SYSTEM.PUT(p + 8, next)
  END PutFree;

  PROCEDURE Init(lo, hi: INTEGER);
    VAR count: INTEGER;
  BEGIN
    heapOrg := Round(lo); heapLim := heapOrg; free := 0;
    count := (hi - heapOrg) DIV PageSize + 1;
    pages := (hi - count * 4) DIV Quantum * Quantum;
    IF pages - heapOrg >= Quantum THEN
      heapLim := pages; free := heapOrg; PutFree(free, heapLim - heapOrg, 0)
    END
  END Init;

  PROCEDURE SetStackReserve*(bytes: INTEGER);
    (*Configure the main-stack reservation during application startup.*)
    VAR imageEnd: INTEGER;
  BEGIN
    SYSTEM.GET(ImageEnd, imageEnd);
    ASSERT((bytes >= 4096) & (bytes MOD 32 = 0) & (bytes <= stackReserve));
    ASSERT((SYSTEM.REG(14) >= Main.stackOrg - bytes) & (imageEnd <= Main.stackOrg - bytes));
    stackReserve := bytes
  END SetStackReserve;

  PROCEDURE ReserveBelowStack*(bytes: INTEGER);
    (*For a PROM handoff with SP at the physical RAM limit. Leave at least
      half the space below the reserved main stack available to the loader.*)
    VAR imageEnd, top, room, root, size: INTEGER;
  BEGIN
    IF (heapOrg = heapLim) & (heapOrg = Main.stackOrg) & (bytes > 0) &
        (Main.memoryBusy = 0) THEN
      SYSTEM.GET(ImageEnd, imageEnd); SYSTEM.GET(RootAdr, root);
      IF root >= imageEnd THEN SYSTEM.GET(root + SizeOffset, size); imageEnd := root + size END;
      top := Main.stackOrg - stackReserve;
      room := (top - imageEnd) DIV 2;
      IF bytes < room THEN room := bytes END;
      IF room >= PageSize THEN Init(top - room, top) END
    END
  END ReserveBelowStack;

  PROCEDURE IndexHeap;
    VAR p, e, page: INTEGER;
  BEGIN p := heapOrg; page := heapOrg;
    WHILE p < heapLim DO
      e := p + BlockSize(p);
      WHILE page < e DO
        SYSTEM.PUT(pages + (page - heapOrg) DIV PageSize * 4, p); INC(page, PageSize)
      END;
      p := e
    END
  END IndexHeap;

  PROCEDURE Mark(value: INTEGER);
    VAR p, e, state: INTEGER;
  BEGIN
    IF (value >= heapOrg + Header) & (value < heapLim) THEN
      SYSTEM.GET(pages + (value - heapOrg) DIV PageSize * 4, p);
      e := p + BlockSize(p);
      WHILE value >= e DO p := e; INC(e, BlockSize(p)) END;
      IF value >= p + Header THEN
        SYSTEM.GET(p + 4, state);
        IF state = 0 THEN SYSTEM.PUT(p + 4, pending); pending := p END
      END
    END
  END Mark;

  PROCEDURE MarkRange(p, end: INTEGER);
    VAR value: INTEGER;
  BEGIN
    WHILE p < end DO SYSTEM.GET(p, value); Mark(value); INC(p, 4) END
  END MarkRange;

  PROCEDURE Sweep;
    VAR p, start, mark, size: INTEGER;
  BEGIN p := heapOrg; free := 0; start := p; allocated := 0;
    WHILE p < heapLim DO
      size := BlockSize(p); SYSTEM.GET(p + 4, mark);
      IF mark = Marked THEN
        IF p > start THEN PutFree(start, p - start, free); free := start END;
        SYSTEM.PUT(p + 4, 0); INC(allocated, size); start := p + size
      END;
      INC(p, size)
    END;
    IF p > start THEN PutFree(start, p - start, free); free := start END
  END Sweep;

  PROCEDURE Collect*;
    VAR m, lo, hi, sp, p: INTEGER;
  BEGIN
    IF heapOrg < heapLim THEN
      Main.EnterMemory;
      sp := SYSTEM.REG(14); IndexHeap; pending := EndOfQueue;
      (*ORL descriptors. Scan static data, which also holds caller-owned
        coroutine stacks and SYSTEM views. Loaded descriptors use the same ABI.*)
      SYSTEM.GET(RootAdr, m);
      WHILE m # 0 DO
        SYSTEM.GET(m + DataOffset, lo); SYSTEM.GET(m + CodeOffset, hi);
        MarkRange(lo, hi); SYSTEM.GET(m + NextOffset, m)
      END;
      lo := Main.stackOrg - stackReserve;
      IF (sp >= lo) & (sp < Main.stackOrg) THEN lo := sp END;
      MarkRange(lo, Main.stackOrg); Mark(sp);
      (*A pending block's second header word links it to the next block.
        Conservative payload scanning also covers heap-owned stacks and
        interior addresses passed as VAR parameters.*)
      WHILE pending # EndOfQueue DO
        p := pending; SYSTEM.GET(p + 4, pending); SYSTEM.PUT(p + 4, Marked);
        MarkRange(p + Header, p + BlockSize(p))
      END;
      Sweep; Main.LeaveMemory
    END
  END Collect;

  PROCEDURE GetBlock(size: INTEGER): INTEGER;
    VAR link, p, next, capacity, rest: INTEGER;
  BEGIN
    link := SYSTEM.ADR(free); SYSTEM.GET(link, p); capacity := 0;
    WHILE (p # 0) & (capacity < size) DO
      SYSTEM.GET(p, capacity);
      IF capacity < size THEN link := p + 8; SYSTEM.GET(link, p) END
    END;
    IF p # 0 THEN
      SYSTEM.GET(p + 8, next);
      IF capacity > size THEN
        rest := p + size; PutFree(rest, capacity - size, next); next := rest
      END;
      SYSTEM.PUT(link, next)
    END
    RETURN p
  END GetBlock;

  PROCEDURE New(VAR ptr: LONGINT; tag: LONGINT);
    VAR p, size, end: INTEGER;
  BEGIN
    SYSTEM.GET(tag, size); size := Round(size); p := 0;
    IF (size > 0) & (size <= heapLim - heapOrg) THEN
      p := GetBlock(size);
      IF p = 0 THEN Collect; p := GetBlock(size) END
    END;
    ptr := 0;
    IF p # 0 THEN
      ptr := p + Header; SYSTEM.PUT(p, tag); end := p + size; INC(p, 4);
      WHILE p < end DO SYSTEM.PUT(p, 0); INC(p, 4) END;
      INC(allocated, size)
    END
  END New;

  PROCEDURE Dispose*(VAR ptr: LONGINT);
    VAR p, size, mark: INTEGER;
  BEGIN
    IF ptr # 0 THEN
      p := ptr - Header; ASSERT((p >= heapOrg) & (p < heapLim) & ((p - heapOrg) MOD Quantum = 0));
      SYSTEM.GET(p + 4, mark); ASSERT(mark = 0);
      size := BlockSize(p); PutFree(p, size, free); free := p;
      DEC(allocated, size); ptr := 0
    END
  END Dispose;

  PROCEDURE Free(VAR ptr: LONGINT; tag: LONGINT);
  BEGIN Dispose(ptr)
  END Free;

BEGIN
  allocated := 0; pending := EndOfQueue; stackReserve := Main.stackSize;
  Init(Main.stackOrg, Main.MemLim); Main.SetAllocFree(New, Free)
END Storage.
