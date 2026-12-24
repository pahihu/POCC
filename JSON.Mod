MODULE JSON;
  IMPORT Riders, StringRiders, P := JSONParser;
  CONST done* = P.done; partial* = P.partial; maxDepth* = 2; illegal* = P.illegal; notFound* = 4; ioError* = 5;
    invalid* = P.invalid; string* = P.string; number* = P.number; true* = P.true; false* = P.false; null* = P.null;
    object* = P.object; array* = P.array;
    MaxDepth = 32;

  TYPE Pair* = RECORD
    keyPos*, keyLen*, valuePos*, valueLen*, type*: INTEGER
  END;

  VAR res*: INTEGER;

  PROCEDURE KeyColon(VAR text: Riders.Rider; VAR pos: INTEGER);
  BEGIN
    P.ScanString(text, pos, res);
    IF res = done THEN P.Skip(text, pos); P.Require(text, pos, ":", res) END
  END KeyColon;

  PROCEDURE Scan(VAR text: Riders.Rider; VAR pos: INTEGER): INTEGER;
    (*The SET holds the kinds of all open containers. Each level uses one bit.*)
    VAR objects: SET; depth, root, kind: INTEGER; ch, close: CHAR; wantValue: BOOLEAN; parts: P.NumberParts;
  BEGIN
    P.Skip(text, pos); root := P.Kind(P.At(text, pos));
    objects := {}; depth := 0; wantValue := TRUE;
    WHILE (res = done) & (wantValue OR (depth > 0)) DO
      P.Skip(text, pos); ch := P.At(text, pos);
      IF wantValue THEN
        kind := P.Kind(ch); wantValue := FALSE;
        CASE kind OF
          invalid: IF ch = 0X THEN res := partial ELSE res := illegal END
        | string: P.ScanString(text, pos, res)
        | number: P.ScanNumber(text, pos, 7FFFFFFFH, parts, res)
        | true: P.Literal(text, pos, "true", res)
        | false: P.Literal(text, pos, "false", res)
        | null: P.Literal(text, pos, "null", res)
        | object, array:
            IF depth = MaxDepth THEN res := maxDepth
            ELSE
              close := "]";
              IF kind = object THEN INCL(objects, depth); close := "}"
              ELSE EXCL(objects, depth)
              END;
              INC(depth); INC(pos); P.Skip(text, pos);
              IF P.At(text, pos) = close THEN INC(pos); DEC(depth)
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
          INC(pos); P.Skip(text, pos);
          IF close = "}" THEN KeyColon(text, pos) END;
          wantValue := TRUE
        ELSIF ch = 0X THEN res := partial
        ELSE res := illegal
        END
      END
    END
    RETURN root
  END Scan;

  PROCEDURE Validate*(VAR json: Riders.Rider);
    VAR pos, kind: INTEGER;
  BEGIN
    Riders.Set(json, json.pos); res := done; pos := json.pos; kind := Scan(json, pos);
    IF res = done THEN P.Skip(json, pos); IF P.At(json, pos) # 0X THEN res := illegal END END;
    IF json.failed THEN res := ioError END
  END Validate;

  PROCEDURE NextPair(VAR json: Riders.Rider; VAR pos: INTEGER; VAR pair: Pair);
    VAR p, start, kind, keyEnd, keyPos, keyLen, valueType, valueLen: INTEGER;
      ch, close: CHAR; first, readValue: BOOLEAN;
  BEGIN
    pair.keyPos := -1; pair.keyLen := 0;
    pair.valuePos := -1; pair.valueLen := 0; pair.type := invalid;
    res := illegal;
    IF (pos >= 0) & (pos <= json.length) THEN
      res := done; p := pos; P.Skip(json, p); ch := P.At(json, p);
      kind := P.Kind(ch); first := (kind = array) OR (kind = object); close := 0X;
      IF first OR (ch = ",") THEN
        IF kind = array THEN close := "]" ELSIF kind = object THEN close := "}" END;
        INC(p); P.Skip(json, p); ch := P.At(json, p);
        IF first & (ch = close) THEN res := notFound; pos := p
        ELSE
          start := p; readValue := TRUE; keyPos := -1; keyLen := 0;
          IF (kind = object) OR (~first & (ch = 22X)) THEN
            P.ScanString(json, p, res); keyEnd := p; P.Skip(json, p);
            IF (kind = object) OR (P.At(json, p) = ":") THEN
              IF res = done THEN P.Require(json, p, ":", res) END;
              IF res = done THEN
                keyPos := start+1; keyLen := keyEnd-start-2;
                P.Skip(json, p); start := p; close := "}"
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
              P.Skip(json, p); ch := P.At(json, p);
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
  END NextPair;

  PROCEDURE Iterate*(VAR json: Riders.Rider; VAR pos: INTEGER; VAR pair: Pair);
  BEGIN
    Riders.Set(json, json.pos); NextPair(json, pos, pair);
    IF json.failed THEN res := ioError END
  END Iterate;

  PROCEDURE NameChar(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch # 0X) & (ch # ".") & (ch # "[") & (ch # "]")
  END NameChar;

  PROCEDURE KeyMatches(VAR json, query: Riders.Rider; key, keyEnd, name, nameEnd: INTEGER): BOOLEAN;
    VAR code, queryCode, low, next: INTEGER; match: BOOLEAN;
  BEGIN
    match := TRUE;
    WHILE match & (res = done) & (key < keyEnd) & (name < nameEnd) DO
      code := P.StringCode(json, key, res);
      IF (code >= 0D800H) & (code <= 0DBFFH) & (key < keyEnd) THEN
        next := key; low := P.StringCode(json, next, res);
        IF (low >= 0DC00H) & (low <= 0DFFFH) THEN
          code := 10000H + (code-0D800H)*1024 + low-0DC00H; key := next
        END
      END;
      queryCode := P.Rune(query, name, res); match := code = queryCode
    END
    RETURN match & (res = done) & (key = keyEnd) & (name = nameEnd)
  END KeyMatches;

  PROCEDURE Find(VAR json, query: Riders.Rider; start, name, nameEnd, index: INTEGER; VAR pair: Pair);
    VAR matched: BOOLEAN;
  BEGIN
    matched := FALSE;
    REPEAT
      NextPair(json, start, pair);
      IF res = done THEN
        IF index > 0 THEN DEC(index); matched := index = 0
        ELSE
          matched := KeyMatches(json, query, pair.keyPos, pair.keyPos+pair.keyLen, name, nameEnd);
          IF res # done THEN res := notFound END
        END
      END
    UNTIL matched OR (res # done)
  END Find;

  PROCEDURE Index(VAR query: Riders.Rider; VAR q: INTEGER): INTEGER;
    VAR result, n: INTEGER; ch: CHAR;
  BEGIN
    result := 0; INC(q); ch := P.At(query, q);
    WHILE (res = done) & P.Digit(ch) DO
      n := ORD(ch)-ORD("0");
      IF result <= (7FFFFFFFH-n) DIV 10 THEN result := result*10+n; INC(q); ch := P.At(query, q)
      ELSE res := notFound
      END
    END;
    IF (ch = "]") & (result > 0) THEN INC(q) ELSE res := notFound END
    RETURN result
  END Index;

  PROCEDURE RootEnd(VAR json: Riders.Rider; start: INTEGER): INTEGER;
    VAR end: INTEGER; ch: CHAR;
  BEGIN
    end := json.length; ch := P.At(json, end-1);
    WHILE (end > start) & ((ch = " ") OR (ch = 09X) OR (ch = 0AX) OR (ch = 0DX)) DO
      DEC(end); ch := P.At(json, end-1)
    END
    RETURN end
  END RootEnd;

  PROCEDURE Search*(VAR json: Riders.Rider; query: ARRAY OF CHAR; VAR pos, len, type: INTEGER);
    VAR start, size, kind, q, name, index: INTEGER; pair: Pair; ch: CHAR;
      path: StringRiders.Rider;
  BEGIN
    Riders.Set(json, json.pos); StringRiders.Open(path, query);
    res := done; start := json.pos; P.Skip(json, start); kind := P.Kind(P.At(json, start));
    size := 0; q := 0;
    IF kind = invalid THEN res := notFound
    ELSIF path.length = 0 THEN size := RootEnd(json, start)-start
    END;
    WHILE (res = done) & (P.At(path, q) # 0X) DO
      ch := P.At(path, q); name := q; index := 0;
      IF ch = "[" THEN
        IF kind = array THEN index := Index(path, q) ELSE res := notFound END
      ELSIF kind = object THEN
        WHILE NameChar(P.At(path, q)) DO INC(q) END;
        IF name = q THEN res := notFound END
      ELSE res := notFound
      END;
      IF res = done THEN
        Find(json, path, start, name, q, index, pair);
        IF res = done THEN
          start := pair.valuePos; size := pair.valueLen; kind := pair.type;
          ch := P.At(path, q);
          IF ch = "." THEN
            INC(q); IF ~NameChar(P.At(path, q)) THEN res := notFound END
          ELSIF (ch # 0X) & (ch # "[") THEN res := notFound
          END
        END
      END
    END;
    IF json.failed THEN res := ioError END;
    pos := -1; len := 0; type := invalid;
    IF res = done THEN pos := start; len := size; type := kind END
  END Search;

  PROCEDURE Extract*(VAR json: Riders.Rider; pos, len: INTEGER; VAR dest: ARRAY OF CHAR);
    VAR i, code: INTEGER;
  BEGIN
    Riders.Set(json, json.pos); res := illegal;
    IF (pos >= 0) & (pos <= json.length) & (len >= 0) & (len <= json.length-pos) THEN
      IF len < LEN(dest) THEN
        i := 0;
        WHILE (i < len) & ~json.failed DO
          code := Riders.At(json, pos+i);
          IF code >= 0 THEN dest[i] := CHR(code); INC(i) END
        END;
        IF ~json.failed THEN dest[len] := 0X; res := done END
      ELSE res := partial
      END
    END;
    IF json.failed THEN res := ioError END
  END Extract;

BEGIN res := done
END JSON.
