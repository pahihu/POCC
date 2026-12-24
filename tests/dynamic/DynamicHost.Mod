MODULE DynamicHost;
  TYPE Link* = POINTER TO LinkDesc;
    LinkDesc* = RECORD next*: Link; value*: INTEGER END;
  VAR count*: INTEGER;
  PROCEDURE Add*(n: INTEGER);
  BEGIN INC(count, n) END Add;
BEGIN count := 0
END DynamicHost.
