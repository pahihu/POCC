MODULE DynamicApp;
  IMPORT DynamicHost, DynamicDep, Storage;
  VAR root: DynamicDep.Child; literal: ARRAY 5 OF CHAR;
  PROCEDURE Check*;
    VAR p: DynamicHost.Link;
  BEGIN
    Storage.Collect;
    IF Storage.heapLim > Storage.heapOrg THEN
      p := root;
      ASSERT((p # NIL) & (p IS DynamicDep.Child));
      ASSERT((p.value = DynamicDep.base) & (p(DynamicDep.Child).extra = 17));
      ASSERT(p.next = p)
    END;
    ASSERT(literal = "test");
    DynamicHost.Add(4)
  END Check;
BEGIN
  ASSERT(DynamicHost.count = 1);
  literal := "test";
  IF Storage.heapLim > Storage.heapOrg THEN DynamicDep.Create(root); root.next := root END;
  DynamicHost.Add(2)
END DynamicApp.
