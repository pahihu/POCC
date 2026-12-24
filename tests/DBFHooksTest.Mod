MODULE DBFHooksTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, UART;
  VAR a, b: DBF.Table; def: ARRAY 1 OF DBF.Field;
    before, after, selected, closing, failBefore, failAfter, failClose: INTEGER;

  PROCEDURE Before(VAR t: DBF.Table): INTEGER;
  BEGIN INC(before)
    RETURN failBefore
  END Before;

  PROCEDURE After(VAR t: DBF.Table): INTEGER;
  BEGIN INC(after)
    RETURN failAfter
  END After;

  PROCEDURE Selected(VAR t: DBF.Table);
  BEGIN INC(selected) END Selected;

  PROCEDURE Closing(VAR t: DBF.Table): INTEGER;
  BEGIN INC(closing)
    RETURN failClose
  END Closing;

BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Reset(64); D.Format(64); ASSERT(D.res = D.OK);
  before := 0; after := 0; selected := 0; closing := 0;
  failBefore := DBF.OK; failAfter := DBF.OK; failClose := DBF.OK;
  DBF.Init(a); DBF.Init(b);
  DBF.AttachHooks(a, Before, After, Closing, Selected); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.Closed);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  DBF.Create(a, "hooked", def); ASSERT(DBF.res = DBF.OK); DBF.Create(b, "plain", def); ASSERT(DBF.res = DBF.OK);
  DBF.AttachHooks(a, Before, After, Closing, Selected); ASSERT(DBF.res = DBF.OK);
  DBF.AttachHooks(a, Before, After, Closing, Selected); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.BadArgument);
  DBF.Blank(b); ASSERT(DBF.res = DBF.OK); DBF.WriteString(b, 0, "plain"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(b); ASSERT(DBF.res = DBF.OK);
  ASSERT((before = 0) & (after = 0) & (selected = 0));
  DBF.Blank(a); ASSERT(DBF.res = DBF.OK); ASSERT(selected = 1); DBF.WriteString(a, 0, "blocked"); ASSERT(DBF.res = DBF.OK);
  failBefore := DBF.BadArgument;
  DBF.WriteRecord(a); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT((a.recordCount = 0) & (before = 1) & (after = 0));
  failBefore := DBF.OK; DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  ASSERT((a.recordCount = 1) & (before = 2) & (after = 1));
  DBF.Blank(a); ASSERT(DBF.res = DBF.OK); DBF.WriteString(a, 0, "after error"); ASSERT(DBF.res = DBF.OK);
  failAfter := DBF.IOError; DBF.WriteRecord(a); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.IOError);
  ASSERT((a.recordCount = 2) & (before = 3) & (after = 2)); failAfter := DBF.OK;
  DBF.ReadRecord(a, 0); ASSERT(DBF.res = DBF.OK); ASSERT(selected = 3);
  failClose := DBF.IOError; DBF.Close(a); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.IOError);
  ASSERT(closing = 1); DBF.ReadRecord(a, 1); ASSERT(DBF.res = DBF.OK); ASSERT(selected = 4);
  failClose := DBF.OK; DBF.Close(a); ASSERT(DBF.res = DBF.OK); ASSERT(closing = 2);
  ASSERT(a.beforeWrite = NIL); ASSERT(a.afterWrite = NIL); ASSERT(a.onClose = NIL); ASSERT(a.onSelect = NIL);
  DBF.Close(b); ASSERT(DBF.res = DBF.OK); ASSERT(closing = 2);
  DBF.Open(a, "hooked"); ASSERT(DBF.res = DBF.OK); DBF.ReadRecord(a, 0); ASSERT(DBF.res = DBF.OK); ASSERT(selected = 4);
  DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK); ASSERT((before = 3) & (after = 2)); DBF.Close(a); ASSERT(DBF.res = DBF.OK);
  D.Unmount(); ASSERT(D.res = D.OK); Out.String("DBFHooksTest PASS"); Out.Ln; Main.Abort
END DBFHooksTest.
