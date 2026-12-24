MODULE JSON;
  CONST done* = 0; partial* = 1; maxDepth* = 2; illegal* = 3; notFound* = 4;
    invalid* = 0; string* = 1; number* = 2; true* = 3; false* = 4; null* = 5;
    object* = 6; array* = 7;
    MaxDepth = 32;

  TYPE Pair* = RECORD
    keyPos*, keyLen*, valuePos*, valueLen*, type*: INTEGER
  END;

  VAR res*: INTEGER;

  PROCEDURE At(text: ARRAY OF CHAR; pos: INTEGER): CHAR;
    VAR ch: CHAR;
  BEGIN
    ch := 0X;
    IF pos < LEN(text) THEN ch := text[pos] END
    RETURN ch
  END At;

  PROCEDURE Skip(text: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    WHILE (ch = " ") OR (ch = 09X) OR (ch = 0AX) OR (ch = 0DX) DO
      INC(pos); ch := At(text, pos)
    END
  END Skip;

  PROCEDURE Require(text: ARRAY OF CHAR; VAR pos: INTEGER; expected: CHAR);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    IF ch = expected THEN INC(pos)
    ELSIF ch = 0X THEN res := partial
    ELSE res := illegal
    END
  END Require;

  PROCEDURE Hex(ch: CHAR): INTEGER;
    VAR digit: INTEGER;
  BEGIN
    digit := -1;
    IF (ch >= "0") & (ch <= "9") THEN digit := ORD(ch) - ORD("0")
    ELSIF (ch >= "A") & (ch <= "F") THEN digit := ORD(ch) - ORD("A") + 10
    ELSIF (ch >= "a") & (ch <= "f") THEN digit := ORD(ch) - ORD("a") + 10
    END
    RETURN digit
  END Hex;

  PROCEDURE Escape(text: ARRAY OF CHAR; VAR pos: INTEGER): INTEGER;
    VAR code, digit, count: INTEGER; ch: CHAR;
  BEGIN
    ch := At(text, pos); code := -1;
    IF ch = 0X THEN res := partial
    ELSE
      INC(pos);
      IF (ch = 22X) OR (ch = 5CX) OR (ch = "/") THEN code := ORD(ch)
      ELSIF ch = "b" THEN code := 8
      ELSIF ch = "f" THEN code := 12
      ELSIF ch = "n" THEN code := 10
      ELSIF ch = "r" THEN code := 13
      ELSIF ch = "t" THEN code := 9
      ELSIF ch = "u" THEN
        code := 0; count := 0;
        WHILE (count < 4) & (res = done) DO
          ch := At(text, pos); digit := Hex(ch);
          IF digit >= 0 THEN code := code*16 + digit; INC(pos); INC(count)
          ELSIF ch = 0X THEN res := partial
          ELSE res := illegal
          END
        END
      ELSE res := illegal
      END
    END
    RETURN code
  END Escape;

  PROCEDURE Rune(text: ARRAY OF CHAR; VAR pos: INTEGER): INTEGER;
    VAR lead, code, low, high, count, next: INTEGER;
  BEGIN
    lead := ORD(At(text, pos)); code := lead; count := 0; low := 80H; high := 0BFH;
    IF lead = 0 THEN res := partial
    ELSE
      INC(pos);
      IF lead >= 80H THEN
        IF (lead >= 0C2H) & (lead <= 0DFH) THEN code := lead MOD 32; count := 1
        ELSIF (lead >= 0E0H) & (lead <= 0EFH) THEN
          code := lead MOD 16; count := 2;
          IF lead = 0E0H THEN low := 0A0H ELSIF lead = 0EDH THEN high := 9FH END
        ELSIF (lead >= 0F0H) & (lead <= 0F4H) THEN
          code := lead MOD 8; count := 3;
          IF lead = 0F0H THEN low := 90H ELSIF lead = 0F4H THEN high := 8FH END
        ELSE res := illegal
        END;
        WHILE (count > 0) & (res = done) DO
          next := ORD(At(text, pos));
          IF (next >= low) & (next <= high) THEN
            code := code*64 + next - 80H; INC(pos); DEC(count); low := 80H; high := 0BFH
          ELSIF next = 0 THEN res := partial
          ELSE res := illegal
          END
        END
      END
    END
    RETURN code
  END Rune;

  PROCEDURE StringCode(text: ARRAY OF CHAR; VAR pos: INTEGER): INTEGER;
    VAR ch: CHAR; code: INTEGER;
  BEGIN
    ch := At(text, pos); code := -1;
    IF ch = 5CX THEN INC(pos); code := Escape(text, pos)
    ELSIF ch = 0X THEN res := partial
    ELSIF ch < 20X THEN res := illegal
    ELSE code := Rune(text, pos)
    END
    RETURN code
  END StringCode;

  PROCEDURE ScanString(text: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR code: INTEGER;
  BEGIN
    Require(text, pos, 22X);
    WHILE (res = done) & (At(text, pos) # 22X) DO code := StringCode(text, pos) END;
    IF res = done THEN INC(pos) END
  END ScanString;

  PROCEDURE Digit(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "0") & (ch <= "9")
  END Digit;

  PROCEDURE Digits(text: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    IF Digit(ch) THEN
      REPEAT INC(pos); ch := At(text, pos) UNTIL ~Digit(ch)
    ELSIF ch = 0X THEN res := partial
    ELSE res := illegal
    END
  END Digits;

  PROCEDURE ScanNumber(text: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR ch: CHAR;
  BEGIN
    IF At(text, pos) = "-" THEN INC(pos) END;
    IF At(text, pos) = "0" THEN INC(pos) ELSE Digits(text, pos) END;
    IF (res = done) & (At(text, pos) = ".") THEN INC(pos); Digits(text, pos) END;
    IF res = done THEN
      ch := At(text, pos);
      IF (ch = "e") OR (ch = "E") THEN
        INC(pos); ch := At(text, pos);
        IF (ch = "+") OR (ch = "-") THEN INC(pos) END;
        Digits(text, pos)
      END
    END
  END ScanNumber;

  PROCEDURE Literal(text: ARRAY OF CHAR; VAR pos: INTEGER; word: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (res = done) & (word[i] # 0X) DO Require(text, pos, word[i]); INC(i) END
  END Literal;

  PROCEDURE Kind(ch: CHAR): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF ch = 22X THEN result := string
    ELSIF (ch = "-") OR Digit(ch) THEN result := number
    ELSIF ch = "t" THEN result := true
    ELSIF ch = "f" THEN result := false
    ELSIF ch = "n" THEN result := null
    ELSIF ch = "{" THEN result := object
    ELSIF ch = "[" THEN result := array
    ELSE result := invalid
    END
    RETURN result
  END Kind;

  PROCEDURE KeyColon(text: ARRAY OF CHAR; VAR pos: INTEGER);
  BEGIN
    ScanString(text, pos);
    IF res = done THEN Skip(text, pos); Require(text, pos, ":") END
  END KeyColon;

  PROCEDURE Scan(text: ARRAY OF CHAR; VAR pos: INTEGER): INTEGER;
    (*The SET holds the kinds of all open containers. Each level uses one bit.*)
    VAR objects: SET; depth, root, kind: INTEGER; ch, close: CHAR; wantValue: BOOLEAN;
  BEGIN
    Skip(text, pos); root := Kind(At(text, pos));
    objects := {}; depth := 0; wantValue := TRUE;
    WHILE (res = done) & (wantValue OR (depth > 0)) DO
      Skip(text, pos); ch := At(text, pos);
      IF wantValue THEN
        kind := Kind(ch); wantValue := FALSE;
        CASE kind OF
          invalid: IF ch = 0X THEN res := partial ELSE res := illegal END
        | string: ScanString(text, pos)
        | number: ScanNumber(text, pos)
        | true: Literal(text, pos, "true")
        | false: Literal(text, pos, "false")
        | null: Literal(text, pos, "null")
        | object, array:
            IF depth = MaxDepth THEN res := maxDepth
            ELSE
              close := "]";
              IF kind = object THEN INCL(objects, depth); close := "}"
              ELSE EXCL(objects, depth)
              END;
              INC(depth); INC(pos); Skip(text, pos);
              IF At(text, pos) = close THEN INC(pos); DEC(depth)
              ELSE
                IF kind = object THEN KeyColon(text, pos) END;
                wantValue := TRUE
              END
            END
        END
      ELSE
        close := "]";
        IF depth-1 IN objects THEN close := "}" END;
        IF ch = close THEN INC(pos); DEC(depth)
        ELSIF ch = "," THEN
          INC(pos); Skip(text, pos);
          IF close = "}" THEN KeyColon(text, pos) END;
          wantValue := TRUE
        ELSIF ch = 0X THEN res := partial
        ELSE res := illegal
        END
      END
    END
    RETURN root
  END Scan;

  PROCEDURE Document(text: ARRAY OF CHAR; VAR pos, len, type: INTEGER);
    VAR end: INTEGER;
  BEGIN
    res := done; pos := 0; Skip(text, pos); end := pos;
    type := Scan(text, end); len := end-pos;
    IF res = done THEN Skip(text, end); IF At(text, end) # 0X THEN res := illegal END END
  END Document;

  PROCEDURE Validate*(json: ARRAY OF CHAR);
    VAR pos, len, type: INTEGER;
  BEGIN Document(json, pos, len, type)
  END Validate;

  PROCEDURE Iterate*(json: ARRAY OF CHAR; VAR pos: INTEGER; VAR pair: Pair);
    VAR p, start, kind, keyEnd, keyPos, keyLen, valueType, valueLen: INTEGER;
      ch, close: CHAR; first, readValue: BOOLEAN;
  BEGIN
    pair.keyPos := -1; pair.keyLen := 0;
    pair.valuePos := -1; pair.valueLen := 0; pair.type := invalid;
    res := illegal;
    IF (pos >= 0) & (pos <= LEN(json)) THEN
      res := done; p := pos; Skip(json, p); ch := At(json, p);
      kind := Kind(ch); first := (kind = array) OR (kind = object); close := 0X;
      IF first OR (ch = ",") THEN
        IF kind = array THEN close := "]" ELSIF kind = object THEN close := "}" END;
        INC(p); Skip(json, p); ch := At(json, p);
        IF first & (ch = close) THEN res := notFound; pos := p
        ELSE
          start := p; readValue := TRUE; keyPos := -1; keyLen := 0;
          IF (kind = object) OR (~first & (ch = 22X)) THEN
            ScanString(json, p); keyEnd := p; Skip(json, p);
            IF (kind = object) OR (At(json, p) = ":") THEN
              IF res = done THEN Require(json, p, ":") END;
              IF res = done THEN
                keyPos := start+1; keyLen := keyEnd-start-2;
                Skip(json, p); start := p; close := "}"
              END
            ELSE
              readValue := FALSE; p := keyEnd; close := "]"
            END
          ELSIF ~first THEN close := "]"
          END;
          IF res = done THEN
            valueType := string;
            IF readValue THEN valueType := Scan(json, p) END;
            valueLen := p-start;
            IF res = done THEN
              Skip(json, p); ch := At(json, p);
              IF (ch = ",") OR (ch = close) THEN
                pos := p; pair.keyPos := keyPos; pair.keyLen := keyLen;
                pair.valuePos := start; pair.valueLen := valueLen; pair.type := valueType
              ELSIF ch = 0X THEN res := partial
              ELSE res := illegal
              END
            END
          END
        END
      ELSIF (ch = "]") OR (ch = "}") THEN res := notFound; pos := p
      ELSIF ch = 0X THEN res := partial
      ELSE res := illegal
      END
    END
  END Iterate;

  PROCEDURE NameChar(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch # 0X) & (ch # ".") & (ch # "[") & (ch # "]")
  END NameChar;

  PROCEDURE KeyMatches(json, query: ARRAY OF CHAR; key, keyEnd, name, nameEnd: INTEGER): BOOLEAN;
    VAR code, queryCode, low, next: INTEGER; match: BOOLEAN;
  BEGIN
    match := TRUE;
    WHILE match & (res = done) & (key < keyEnd) & (name < nameEnd) DO
      code := StringCode(json, key);
      IF (code >= 0D800H) & (code <= 0DBFFH) & (key < keyEnd) THEN
        next := key; low := StringCode(json, next);
        IF (low >= 0DC00H) & (low <= 0DFFFH) THEN
          code := 10000H + (code-0D800H)*1024 + low-0DC00H; key := next
        END
      END;
      queryCode := Rune(query, name); match := code = queryCode
    END
    RETURN match & (res = done) & (key = keyEnd) & (name = nameEnd)
  END KeyMatches;

  PROCEDURE Find(json, query: ARRAY OF CHAR; start, name, nameEnd, index: INTEGER; VAR pair: Pair);
    VAR matched: BOOLEAN;
  BEGIN
    matched := FALSE;
    REPEAT
      Iterate(json, start, pair);
      IF res = done THEN
        IF index > 0 THEN DEC(index); matched := index = 0
        ELSE
          matched := KeyMatches(json, query, pair.keyPos, pair.keyPos+pair.keyLen, name, nameEnd);
          IF res # done THEN res := notFound END
        END
      END
    UNTIL matched OR (res # done)
  END Find;

  PROCEDURE Index(query: ARRAY OF CHAR; VAR q: INTEGER): INTEGER;
    VAR result, n: INTEGER; ch: CHAR;
  BEGIN
    result := 0; INC(q); ch := At(query, q);
    WHILE (res = done) & Digit(ch) DO
      n := ORD(ch)-ORD("0");
      IF result <= (7FFFFFFFH-n) DIV 10 THEN result := result*10+n; INC(q); ch := At(query, q)
      ELSE res := notFound
      END
    END;
    IF (ch = "]") & (result > 0) THEN INC(q) ELSE res := notFound END
    RETURN result
  END Index;

  PROCEDURE Search*(json, query: ARRAY OF CHAR; VAR pos, len, type: INTEGER);
    VAR start, size, kind, q, name, index: INTEGER; pair: Pair; ch: CHAR;
  BEGIN
    Document(json, start, size, kind); q := 0;
    WHILE (res = done) & (At(query, q) # 0X) DO
      ch := At(query, q); name := q; index := 0;
      IF ch = "[" THEN
        IF kind = array THEN index := Index(query, q) ELSE res := notFound END
      ELSIF kind = object THEN
        WHILE NameChar(At(query, q)) DO INC(q) END;
        IF name = q THEN res := notFound END
      ELSE res := notFound
      END;
      IF res = done THEN
        Find(json, query, start, name, q, index, pair);
        IF res = done THEN
          start := pair.valuePos; size := pair.valueLen; kind := pair.type;
          ch := At(query, q);
          IF ch = "." THEN
            INC(q); IF ~NameChar(At(query, q)) THEN res := notFound END
          ELSIF (ch # 0X) & (ch # "[") THEN res := notFound
          END
        END
      END
    END;
    pos := -1; len := 0; type := invalid;
    IF res = done THEN pos := start; len := size; type := kind END
  END Search;

  PROCEDURE Extract*(json: ARRAY OF CHAR; pos, len: INTEGER; VAR dest: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    res := illegal;
    IF (pos >= 0) & (pos <= LEN(json)) & (len >= 0) & (len <= LEN(json)-pos) THEN
      IF len < LEN(dest) THEN
        FOR i := 0 TO len-1 DO dest[i] := json[pos+i] END;
        dest[len] := 0X; res := done
      ELSE res := partial
      END
    END
  END Extract;

BEGIN res := done
END JSON.
