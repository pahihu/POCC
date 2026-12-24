MODULE DBFWeb;
  IMPORT O := COberon, D := FlatDrive, Dir := FlatDir, DBF, DBFText, HTTP;

  CONST Root = "/dbf/"; Catalog = "pub.tables.dbf"; ValueLimit = 512;
  VAR table: DBF.Table;
    form: Dir.File;
    filename: Dir.Name;
    url: ARRAY Dir.NameSize + 5 OF CHAR;
    value: ARRAY ValueLimit + 1 OF CHAR;
    input: ARRAY 128 OF BYTE;
    pos, count: INTEGER;
    readOK, hasMemo: BOOLEAN;

  PROCEDURE Lower(c: CHAR): CHAR;
  BEGIN
    IF (c >= "A") & (c <= "Z") THEN c := CHR(ORD(c)+32) END
    RETURN c
  END Lower;

  PROCEDURE Length(s: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := 0; WHILE (n < LEN(s)) & (s[n] # 0X) DO INC(n) END
    RETURN n
  END Length;

  PROCEDURE StaticFile(name: ARRAY OF CHAR): BOOLEAN;
    VAR n: INTEGER; a, b, c: CHAR; allowed: BOOLEAN;
  BEGIN
    n := Length(name); allowed := TRUE;
    IF (n >= 4) & (name[n-4] = ".") THEN
      a := Lower(name[n-3]); b := Lower(name[n-2]); c := Lower(name[n-1]);
      allowed := ~(((a = "d") & (b = "b") & ((c = "f") OR (c = "t"))) OR
                   ((a = "i") & (b = "d") & (c = "x")))
    END
    RETURN allowed
  END StaticFile;

  PROCEDURE ValidName(name: ARRAY OF CHAR): BOOLEAN;
    VAR n, i: INTEGER; c: CHAR; ok, reserved: BOOLEAN; catalog: Dir.Name;
  BEGIN
    n := Length(name); i := 0; catalog := Catalog;
    ok := (n > 4) & (n <= Dir.MaxName) & (n < LEN(name));
    reserved := n = Length(catalog);
    WHILE (i < n) & ok DO
      c := Lower(name[i]);
      ok := ((c >= "a") & (c <= "z")) OR ((c >= "0") & (c <= "9")) OR
            (c = "-") OR (c = "_") OR (c = ".");
      reserved := reserved & (c = catalog[i]); INC(i)
    END
    RETURN ok & ~reserved & (name[n-4] = ".") & (Lower(name[n-3]) = "d") &
      (Lower(name[n-2]) = "b") & (Lower(name[n-1]) = "f")
  END ValidName;

  PROCEDURE Escaped(text: ARRAY OF CHAR);
    VAR i: INTEGER; c: CHAR; one: ARRAY 2 OF CHAR;
  BEGIN
    i := 0; one[1] := 0X;
    WHILE (i < LEN(text)) & (text[i] # 0X) DO
      c := text[i];
      IF c = "&" THEN HTTP.WriteHTML("&amp;")
      ELSIF c = "<" THEN HTTP.WriteHTML("&lt;")
      ELSIF c = ">" THEN HTTP.WriteHTML("&gt;")
      ELSIF c = 22X THEN HTTP.WriteHTML("&quot;")
      ELSIF c = "'" THEN HTTP.WriteHTML("&#39;")
      ELSIF (c = 09X) OR (c = 0AX) OR (c = 0DX) THEN one[0] := c; HTTP.WriteHTML(one)
      ELSIF (c < " ") OR (c >= 7FX) THEN HTTP.WriteHTML("&#xfffd;")
      ELSE one[0] := c; HTTP.WriteHTML(one)
      END;
      INC(i)
    END
  END Escaped;

  PROCEDURE Number(n: INTEGER);
    VAR text: ARRAY 11 OF CHAR; i, j: INTEGER;
  BEGIN
    i := LEN(text)-1; text[i] := 0X;
    REPEAT
      DEC(i); text[i] := CHR(48 + n MOD 10); n := n DIV 10
    UNTIL n = 0;
    j := 0;
    WHILE text[i] # 0X DO text[j] := text[i]; INC(i); INC(j) END;
    text[j] := 0X; HTTP.WriteHTML(text)
  END Number;

  PROCEDURE RowNumber(text: ARRAY OF CHAR): INTEGER;
    VAR n, i, d: INTEGER;
  BEGIN
    i := 0; n := 0;
    WHILE (i < LEN(text)) & (text[i] # 0X) & (n >= 0) DO
      d := ORD(text[i]) - 48;
      IF (d < 0) OR (d > 9) OR (n > (7FFFFFFFH-d) DIV 10) THEN n := -1
      ELSE n := n*10+d; INC(i)
      END
    END;
    IF i = 0 THEN n := -1 END
    RETURN n
  END RowNumber;

  PROCEDURE Page(status: INTEGER; title: ARRAY OF CHAR);
  BEGIN
    HTTP.BeginHTML(status);
    HTTP.WriteHTML("<!doctype html><meta charset='us-ascii'><title>");
    Escaped(title); HTTP.WriteHTML("</title><h1>"); Escaped(title); HTTP.WriteHTML("</h1>")
  END Page;

  PROCEDURE Problem(status: INTEGER; title: ARRAY OF CHAR);
  BEGIN
    Page(status, title); HTTP.WriteHTML("<p><a href='/dbf/'>Tables</a>")
  END Problem;

  PROCEDURE FindName(): INTEGER;
    VAR n, i: INTEGER;
  BEGIN
    n := 0;
    IF HTTP.request.path # Root THEN
      i := 5;
      WHILE (n < Dir.MaxName) & (HTTP.request.path[i] # 0X) DO
        filename[n] := HTTP.request.path[i]; INC(i); INC(n)
      END;
      filename[n] := 0X;
      IF (HTTP.request.path[i] # 0X) OR ~ValidName(filename) THEN n := -1
      ELSE
        url := Root;
        FOR i := 0 TO n DO url[i+5] := filename[i] END
      END
    END
    RETURN n
  END FindName;

  PROCEDURE CatalogLookup(list: BOOLEAN): INTEGER;
    VAR catalog, entry: Dir.Name; i, field, status: INTEGER; found, valid: BOOLEAN;
  BEGIN
    catalog := Catalog; DBF.OpenFile(table, catalog); status := 503;
    IF DBF.res = DBF.OK THEN
      field := DBF.FieldIndex(table, "NAME");
      IF (field >= 0) & (table.fields[field].type = "C") THEN
        status := 200; i := 0; found := FALSE;
        IF list THEN Page(200, "Tables"); HTTP.WriteHTML("<ul>") END;
        WHILE (i < table.recordCount) & ~found & (status = 200) DO
          DBF.ReadRecord(table, i);
          IF DBF.res # DBF.OK THEN status := 503
          ELSIF ~(DBF.DeletedBit IN table.flags) THEN
            DBF.ReadString(table, field, entry);
            valid := (DBF.res = DBF.OK) & ValidName(entry);
            IF valid THEN
              IF list THEN
                HTTP.WriteHTML("<li><a href='/dbf/"); Escaped(entry);
                HTTP.WriteHTML("'>"); Escaped(entry); HTTP.WriteHTML("</a></li>")
              ELSE found := entry = filename
              END
            END
          END;
          INC(i); O.Pause
        END;
        IF list THEN HTTP.WriteHTML("</ul>")
        ELSIF (status = 200) & ~found THEN status := 404
        END
      END;
      DBF.Close(table)
    END
    RETURN status
  END CatalogLookup;

  PROCEDURE Writable(): BOOLEAN;
    VAR idx: Dir.Name; f: Dir.File; n: INTEGER; free: BOOLEAN;
  BEGIN
    idx := filename; n := Length(idx);
    idx[n-3] := "I"; idx[n-2] := "D"; idx[n-1] := "X";
    Dir.OpenExact(f, idx); free := D.res = D.NotFound;
    IF f.open THEN Dir.Close(f) END
    RETURN free
  END Writable;

  PROCEDURE Live(start, step: INTEGER): INTEGER;
    VAR row: INTEGER; found: BOOLEAN;
  BEGIN
    row := start; found := FALSE;
    WHILE (row >= 0) & (row < table.recordCount) & ~found DO
      DBF.ReadRecord(table, row);
      IF DBF.res # DBF.OK THEN row := -1
      ELSIF DBF.DeletedBit IN table.flags THEN INC(row, step); O.Pause
      ELSE found := TRUE
      END
    END;
    IF ~found THEN row := -1 END
    RETURN row
  END Live;

  PROCEDURE Editable(memo: BOOLEAN): BOOLEAN;
    VAR i: INTEGER; c: CHAR; ok: BOOLEAN;
  BEGIN
    i := 0; ok := TRUE;
    WHILE (value[i] # 0X) & ok DO
      c := value[i];
      ok := ((c >= " ") & (c < 7FX)) OR (memo & ((c = 09X) OR (c = 0AX) OR (c = 0DX)));
      INC(i)
    END
    RETURN ok
  END Editable;

  PROCEDURE Fields(edit: BOOLEAN);
    VAR i: INTEGER; memo, enabled: BOOLEAN;
  BEGIN
    FOR i := 0 TO table.fieldCount - 1 DO
      memo := table.fields[i].type = "M";
      DBFText.Read(table, i, value);
      enabled := (DBF.res = DBF.OK) & Editable(memo);
      HTTP.WriteHTML("<p><label>"); Escaped(table.fields[i].name); HTTP.WriteHTML(" ");
      IF DBF.res # DBF.OK THEN HTTP.WriteHTML("(value unavailable)")
      ELSIF ~edit OR ~enabled THEN Escaped(value)
      ELSIF memo THEN
        HTTP.WriteHTML("<textarea maxlength='512' name='f"); Number(i); HTTP.WriteHTML("'>");
        Escaped(value); HTTP.WriteHTML("</textarea>")
      ELSE
        HTTP.WriteHTML("<input name='f"); Number(i); HTTP.WriteHTML("' maxlength='");
        Number(table.fields[i].length); HTTP.WriteHTML("' value='");
        Escaped(value); HTTP.WriteHTML("'>")
      END;
      IF table.fields[i].type = "D" THEN HTTP.WriteHTML(" (YYYYMMDD)")
      ELSIF table.fields[i].type = "L" THEN HTTP.WriteHTML(" (T or F)")
      END;
      HTTP.WriteHTML("</label></p>"); O.Pause
    END
  END Fields;

  PROCEDURE RowLink(row: INTEGER; label: ARRAY OF CHAR);
  BEGIN
    IF row >= 0 THEN
      HTTP.WriteHTML("<a href='"); HTTP.WriteHTML(url); HTTP.WriteHTML("?row=");
      Number(row); HTTP.WriteHTML("'>"); HTTP.WriteHTML(label); HTTP.WriteHTML("</a> ")
    END
  END RowLink;

  PROCEDURE Show;
    VAR query: ARRAY 12 OF CHAR; row, prev, next: INTEGER; edit, add, valid: BOOLEAN;
  BEGIN
    edit := Writable(); add := FALSE; valid := TRUE; row := -1; prev := -1; next := -1;
    IF HTTP.Query("row", query) THEN
      add := query = "new"; row := RowNumber(query);
      IF (row >= 0) & (row < table.recordCount) THEN
        DBF.ReadRecord(table, row);
        IF (DBF.res # DBF.OK) OR (DBF.DeletedBit IN table.flags) THEN row := -1 END
      ELSE row := -1
      END;
      valid := add OR (row >= 0)
    ELSE row := Live(0, 1); add := (row < 0) & edit
    END;
    IF add OR (row >= 0) THEN
      IF ~add THEN
        prev := Live(row-1, -1); next := Live(row+1, 1);
        DBF.ReadRecord(table, row)
      ELSE DBF.Blank(table)
      END
    END;
    IF ~valid THEN Problem(404, "Row not found")
    ELSE
      Page(200, filename);
      HTTP.WriteHTML("<p><a href='/dbf/'>Tables</a> ");
      RowLink(prev, "Previous"); RowLink(next, "Next");
      IF edit THEN
        HTTP.WriteHTML("<a href='"); HTTP.WriteHTML(url); HTTP.WriteHTML("?row=new'>New row</a>")
      ELSE HTTP.WriteHTML("Indexed table (read-only)")
      END;
      IF ~add & (row >= 0) THEN HTTP.WriteHTML("<p>Record "); Number(row) END;
      IF add OR (row >= 0) THEN
        IF edit THEN
          HTTP.WriteHTML("<form method='post' action='"); HTTP.WriteHTML(url);
          IF add THEN HTTP.WriteHTML("?op=add'>")
          ELSE HTTP.WriteHTML("?op=update&amp;row="); Number(row); HTTP.WriteHTML("'>")
          END
        END;
        Fields(edit);
        IF edit THEN HTTP.WriteHTML("<button>Save</button></form>") END
      END;
      IF edit & (row >= 0) THEN
        HTTP.WriteHTML("<form method='post' action='"); HTTP.WriteHTML(url);
        HTTP.WriteHTML("?op=delete&amp;row="); Number(row);
        HTTP.WriteHTML("'><button>Delete</button></form>")
      END
    END
  END Show;

  PROCEDURE ByteIn(): INTEGER;
    VAR n, b: INTEGER;
  BEGIN
    b := -1;
    IF readOK & (pos = count) & (form.pos < form.size) THEN
      n := form.size - form.pos;
      IF n > LEN(input) THEN n := LEN(input) END;
      count := Dir.Read(form, input, n); pos := 0;
      readOK := (D.res = D.OK) & (count = n)
    END;
    IF readOK & (pos < count) THEN b := input[pos]; INC(pos) END
    RETURN b
  END ByteIn;

  PROCEDURE Hex(b: INTEGER): INTEGER;
  BEGIN
    IF (b >= 48) & (b <= 57) THEN b := b-48
    ELSIF (b >= 65) & (b <= 70) THEN b := b-55
    ELSIF (b >= 97) & (b <= 102) THEN b := b-87
    ELSE b := -1
    END
    RETURN b
  END Hex;

  PROCEDURE ReadForm(memos: BOOLEAN): INTEGER;
    VAR seen: ARRAY DBF.MaxFields OF BOOLEAN; b, field, n, hi, lo, status: INTEGER;
      kind: CHAR;
  BEGIN
    CLEAR(seen); Dir.Seek(form, 0); readOK := D.res = D.OK; pos := 0; count := 0;
    status := 200; b := ByteIn();
    WHILE (b >= 0) & (status = 200) DO
      IF b # ORD("f") THEN status := 400
      ELSE
        b := ByteIn(); field := 0;
        IF (b < 48) OR (b > 57) THEN status := 400 END;
        WHILE (b >= 48) & (b <= 57) & (field < DBF.MaxFields) DO
          field := 10*field + b-48; b := ByteIn()
        END;
        IF (b # ORD("=")) OR (field >= table.fieldCount) OR seen[field] THEN status := 400
        END
      END;
      IF status = 200 THEN
        seen[field] := TRUE; kind := table.fields[field].type; b := ByteIn(); n := 0;
        WHILE (b >= 0) & (b # ORD("&")) & (status = 200) DO
          IF b = ORD("+") THEN b := 32
          ELSIF b = ORD("%") THEN
            hi := Hex(ByteIn()); lo := Hex(ByteIn());
            IF (hi < 0) OR (lo < 0) THEN b := 0 ELSE b := 16*hi+lo END
          END;
          IF (n >= ValueLimit) OR
             ~(((b >= 32) & (b < 127)) OR ((kind = "M") & ((b = 9) OR (b = 10) OR (b = 13)))) THEN
            status := 400
          ELSE value[n] := CHR(b); INC(n); b := ByteIn()
          END
        END;
        value[n] := 0X;
        IF status = 200 THEN
          IF (kind = "M") THEN hasMemo := TRUE END;
          IF (memos & (kind = "M")) OR (~memos & (kind # "M")) THEN
            DBFText.Write(table, field, value);
            IF DBF.res = DBF.IOError THEN status := 503
            ELSIF DBF.res # DBF.OK THEN status := 400
            END
          END;
          IF b = ORD("&") THEN
            b := ByteIn(); IF b < 0 THEN status := 400 END
          END;
          O.Pause
        END
      END
    END;
    IF ~readOK THEN status := 503 END
    RETURN status
  END ReadForm;

  PROCEDURE Change(): INTEGER;
    VAR op: ARRAY 8 OF CHAR; query: ARRAY 12 OF CHAR; row, status: INTEGER;
  BEGIN
    status := 400; row := -1;
    IF ~Writable() THEN status := 409
    ELSIF HTTP.Query("op", op) THEN
      IF op = "add" THEN DBF.Blank(table); status := 200
      ELSIF (op = "update") OR (op = "delete") THEN
        IF HTTP.Query("row", query) THEN row := RowNumber(query) END;
        IF (row < 0) OR (row >= table.recordCount) THEN status := 404
        ELSE
          DBF.ReadRecord(table, row);
          IF DBF.res # DBF.OK THEN status := 503
          ELSIF DBF.DeletedBit IN table.flags THEN status := 404
          ELSE status := 200
          END
        END
      END;
      IF status = 200 THEN
        IF op = "delete" THEN
          IF HTTP.request.contentLength # 0 THEN status := 400
          ELSE DBF.SetDeleted(table, TRUE)
          END
        ELSE
          Dir.OpenExact(form, HTTP.request.bodyFile);
          IF ~form.open THEN status := 503
          ELSE
            hasMemo := FALSE; status := ReadForm(FALSE);
            IF (status = 200) & hasMemo THEN status := ReadForm(TRUE) END;
            Dir.Close(form)
          END
        END;
        IF status = 200 THEN DBF.WriteRecord(table); IF DBF.res # DBF.OK THEN status := 503 END END
      END
    END
    RETURN status
  END Change;

  PROCEDURE Handle;
    VAR n, status: INTEGER;
  BEGIN
    n := FindName();
    IF (n < 0) OR ((n = 0) & HTTP.request.post) THEN Problem(404, "Table not found")
    ELSE
      status := CatalogLookup(n = 0);
      IF (status # 200) THEN
        IF status = 404 THEN Problem(404, "Table not found")
        ELSE Problem(503, "Table catalog unavailable")
        END
      ELSIF n > 0 THEN
        DBF.OpenFile(table, filename);
        IF DBF.res # DBF.OK THEN Problem(503, "Table unavailable")
        ELSE
          IF HTTP.request.post THEN
            status := Change(); DBF.Close(table);
            IF (status = 200) & (DBF.res # DBF.OK) THEN status := 503 END;
            IF status = 200 THEN HTTP.Redirect(url)
            ELSIF status = 400 THEN Problem(400, "Invalid form")
            ELSIF status = 404 THEN Problem(404, "Row not found")
            ELSIF status = 409 THEN Problem(409, "Indexed table is read-only")
            ELSE Problem(503, "Table write failed")
            END
          ELSE Show; DBF.Close(table)
          END
        END
      END
    END
  END Handle;

  PROCEDURE Register*(): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := HTTP.Register(Root, Handle);
    IF ok THEN HTTP.SetFileFilter(StaticFile) END
    RETURN ok
  END Register;

BEGIN
  DBF.Init(table); Dir.Init(form)
END DBFWeb.
