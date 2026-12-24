MODULE DBFHooksTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF;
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

BEGIN
  WatchDog.Disable; SDDrive.Reset(64); D.Format(64); ASSERT(D.res = D.OK);
  before := 0; after := 0; selected := 0; closing := 0;
  failBefore := DBF.OK; failAfter := DBF.OK; failClose := DBF.OK;
  DBF.Init(a); DBF.Init(b);
  ASSERT(~DBF.AttachHooks(a, Before, After, Closing, Selected)); ASSERT(DBF.res = DBF.Closed);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  ASSERT(DBF.Create(a, "hooked", def)); ASSERT(DBF.Create(b, "plain", def));
  ASSERT(DBF.AttachHooks(a, Before, After, Closing, Selected));
  ASSERT(~DBF.AttachHooks(a, Before, After, Closing, Selected)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.Blank(b)); ASSERT(DBF.WriteString(b, 0, "plain")); ASSERT(DBF.WriteRecord(b));
  ASSERT((before = 0) & (after = 0) & (selected = 0));
  ASSERT(DBF.Blank(a)); ASSERT(selected = 1); ASSERT(DBF.WriteString(a, 0, "blocked"));
  failBefore := DBF.BadArgument;
  ASSERT(~DBF.WriteRecord(a)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT((a.recordCount = 0) & (before = 1) & (after = 0));
  failBefore := DBF.OK; ASSERT(DBF.WriteRecord(a));
  ASSERT((a.recordCount = 1) & (before = 2) & (after = 1));
  ASSERT(DBF.Blank(a)); ASSERT(DBF.WriteString(a, 0, "after error"));
  failAfter := DBF.IOError; ASSERT(~DBF.WriteRecord(a)); ASSERT(DBF.res = DBF.IOError);
  ASSERT((a.recordCount = 2) & (before = 3) & (after = 2)); failAfter := DBF.OK;
  ASSERT(DBF.ReadRecord(a, 0)); ASSERT(selected = 3);
  failClose := DBF.IOError; ASSERT(~DBF.Close(a)); ASSERT(DBF.res = DBF.IOError);
  ASSERT(closing = 1); ASSERT(DBF.ReadRecord(a, 1)); ASSERT(selected = 4);
  failClose := DBF.OK; ASSERT(DBF.Close(a)); ASSERT(closing = 2);
  ASSERT(a.beforeWrite = NIL); ASSERT(a.afterWrite = NIL); ASSERT(a.onClose = NIL); ASSERT(a.onSelect = NIL);
  ASSERT(DBF.Close(b)); ASSERT(closing = 2);
  ASSERT(DBF.Open(a, "hooked")); ASSERT(DBF.ReadRecord(a, 0)); ASSERT(selected = 4);
  ASSERT(DBF.WriteRecord(a)); ASSERT((before = 3) & (after = 2)); ASSERT(DBF.Close(a));
  D.Unmount(); ASSERT(D.res = D.OK); Out.String("DBFHooksTest PASS"); Out.Ln; Main.Abort
END DBFHooksTest.
