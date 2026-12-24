MODULE HostNumericBuffers;
  IMPORT DBF, D := FlatDrive, Machine, Out, Texts, UART;

  VAR output: ARRAY Machine.BitsPerWord + 2 OF CHAR; count: INTEGER;
    buffer: ARRAY 32 OF CHAR; desc: Texts.TextDesc; view: Texts.Text; writer: Texts.Writer;
    table: DBF.Table; fields: ARRAY 2 OF DBF.Field; i: INTEGER;
    decimal: ARRAY 21 OF CHAR;

  PROCEDURE Capture(ch: CHAR);
  BEGIN
    ASSERT(count < LEN(output)-1);
    output[count] := ch; INC(count); output[count] := 0X
  END Capture;

BEGIN
  Out.Init(Capture); count := 0;
  Out.IntB(Machine.MostPos, 0, 2);
  ASSERT(count = Machine.BitsPerWord - 1);
  FOR i := 0 TO count-1 DO ASSERT(output[i] = "1") END;
  count := 0; Out.IntB(Machine.MostNeg, 0, 2);
  ASSERT((count = Machine.BitsPerWord + 1) & (output[0] = "-") & (output[1] = "1"));
  FOR i := 2 TO count-1 DO ASSERT(output[i] = "0") END;

  IF Machine.WordSize = 4 THEN decimal := "-2147483648" ELSE decimal := "-9223372036854775808" END;
  view := Texts.TextView(desc); Texts.OpenArray(view, buffer, 0);
  Texts.OpenWriter(writer, view, 0); Texts.WriteInt(writer, Machine.MostNeg, 0);
  ASSERT((writer.res = Texts.OK) & (writer.pos = Machine.IntegerDigits + 1));
  FOR i := 0 TO writer.pos-1 DO ASSERT(buffer[i] = decimal[i]) END;

  D.Mount; ASSERT(D.res = D.OK);
  fields[0].name := "WIDE"; fields[0].type := "N"; fields[0].length := 20; fields[0].precision := 0;
  fields[1].name := "NARROW"; fields[1].type := "N"; fields[1].length := 1; fields[1].precision := 0;
  DBF.Init(table); DBF.Create(table, "num-buffer", fields); ASSERT(DBF.res = DBF.OK);
  DBF.Blank(table); ASSERT(DBF.res = DBF.OK);
  DBF.WriteInteger(table, 0, Machine.MostNeg); ASSERT(DBF.res = DBF.OK);
  FOR i := 0 TO Machine.IntegerDigits DO ASSERT(table.data[20-Machine.IntegerDigits+i] = ORD(decimal[i])) END;
  DBF.WriteInteger(table, 1, 7); ASSERT(DBF.res = DBF.OK);
  DBF.WriteInteger(table, 1, Machine.MostNeg); ASSERT(DBF.res = DBF.Overflow);
  ASSERT(table.data[21] = ORD("7"));
  DBF.Close(table); ASSERT(DBF.res = DBF.OK);
  D.Unmount; ASSERT(D.res = D.OK);
  Out.Init(UART.PutCh); Out.String("HostNumericBuffers PASS"); Out.Ln
END HostNumericBuffers.
