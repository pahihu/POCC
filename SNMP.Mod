MODULE SNMP;

  CONST MaxMessage* = 512; MaxOID* = 32; MaxValue* = 96; MaxObjects = 16;
    MaxBindings = MaxMessage DIV 7;
    Get = 0A0H; GetNext = 0A1H; Response = 0A2H; SetRequest = 0A3H; GetBulk = 0A5H;
    Sequence = 30H; Null = 5; NoSuchObject = 80H; NoSuchInstance = 81H; EndOfMibView = 82H;
    Integer* = 2; Octets* = 4; ObjectID* = 6;
    NoAccess = 6; NoCreation = 11; NotWritable = 17;
    WrongType* = 7; WrongLength* = 8; WrongValue* = 10;
    Counter32* = 41H; Gauge32* = 42H; TimeTicks* = 43H;

  TYPE OctetBuffer* = ARRAY MaxValue OF BYTE;
    Value* = RECORD
      tag*, number*, length*: INTEGER;
      bytes*: OctetBuffer
    END;
    Reader* = PROCEDURE (VAR value: Value);
    Validator* = PROCEDURE (tag: INTEGER; data: ARRAY OF BYTE;
                            first, last: INTEGER): INTEGER;
    Writer* = PROCEDURE (data: ARRAY OF BYTE; first, last: INTEGER);
    Entry = RECORD
      oid: ARRAY MaxOID OF BYTE;
      length: INTEGER;
      read: Reader; validate: Validator; write: Writer
    END;
    Binding = RECORD
      first, last, current: INTEGER
    END;
    Message = RECORD
      communityFirst, communityLast, pdu, id, nonRepeaters, repetitions,
      listFirst, listLast, count: INTEGER; writable: BOOLEAN
    END;
    Agent* = RECORD
      objects: ARRAY MaxObjects OF Entry;
      count: INTEGER;
      bindings: ARRAY MaxBindings OF Binding
    END;

  PROCEDURE ArcEnd(data: ARRAY OF BYTE; pos, end: INTEGER): INTEGER;
  BEGIN
    WHILE (pos < end) & (data[pos] >= 128) DO INC(pos) END;
    IF pos < end THEN INC(pos) END
    RETURN pos
  END ArcEnd;

  PROCEDURE ValidOID(data: ARRAY OF BYTE; pos, end: INTEGER): BOOLEAN;
    VAR next, width, arcs: INTEGER; valid: BOOLEAN;
  BEGIN
    valid := (0 <= pos) & (pos < end) & (end <= LEN(data)); arcs := 1;
    WHILE valid & (pos < end) DO
      next := ArcEnd(data, pos, end); width := next - pos; INC(arcs);
      valid := (arcs <= 128) & (data[next-1] < 128) & (data[pos] # 128) & (width <= 5);
      IF valid & (width = 5) THEN
        valid := data[pos] <= 8FH;
        IF (arcs = 2) & (data[pos] = 90H) THEN
          valid := (data[pos+1] = 80H) & (data[pos+2] = 80H) &
                  (data[pos+3] = 80H) & (data[pos+4] < 80)
        END
      END;
      pos := next
    END
    RETURN valid
  END ValidOID;

  PROCEDURE Compare(a: ARRAY OF BYTE; pos, end: INTEGER;
                    b: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR i, stopA, stopB, diff: INTEGER;
  BEGIN
    i := 0; diff := 0;
    WHILE (pos < end) & (i < length) & (diff = 0) DO
      stopA := ArcEnd(a, pos, end); stopB := ArcEnd(b, i, length);
      diff := (stopA - pos) - (stopB - i);
      WHILE (pos < stopA) & (diff = 0) DO
        diff := a[pos] - b[i]; INC(pos); INC(i)
      END
    END;
    IF diff = 0 THEN diff := (end - pos) - (length - i) END
    RETURN diff
  END Compare;

  PROCEDURE Init*(VAR agent: Agent);
  BEGIN agent.count := 0
  END Init;

  PROCEDURE AddObject(VAR agent: Agent; oid: ARRAY OF BYTE; length: INTEGER;
                       read: Reader; validate: Validator; write: Writer): BOOLEAN;
    (*BER OBJECT IDENTIFIER contents, including the final instance arc .0.*)
    VAR i, slot: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := (agent.count < MaxObjects) & (length >= 2) & (length <= MaxOID) &
          ValidOID(oid, 0, length) & (oid[length-1] = 0) &
          (oid[length-2] < 128) & (read # NIL);
    slot := 0;
    IF ok THEN
      WHILE (slot < agent.count) &
        (Compare(oid, 0, length, agent.objects[slot].oid, agent.objects[slot].length) > 0) DO INC(slot) END;
      ok := (slot = agent.count) OR
            (Compare(oid, 0, length, agent.objects[slot].oid, agent.objects[slot].length) # 0)
    END;
    IF ok THEN
      FOR i := agent.count TO slot+1 BY -1 DO agent.objects[i] := agent.objects[i-1] END;
      agent.objects[slot].length := length; agent.objects[slot].read := read;
      agent.objects[slot].validate := validate; agent.objects[slot].write := write;
      FOR i := 0 TO length-1 DO agent.objects[slot].oid[i] := oid[i] END;
      INC(agent.count)
    END
    RETURN ok
  END AddObject;

  PROCEDURE AddScalar*(VAR agent: Agent; oid: ARRAY OF BYTE; length: INTEGER;
                       read: Reader): BOOLEAN;
  BEGIN RETURN AddObject(agent, oid, length, read, NIL, NIL)
  END AddScalar;

  PROCEDURE AddWritableScalar*(VAR agent: Agent; oid: ARRAY OF BYTE; length: INTEGER;
                               read: Reader; validate: Validator; write: Writer): BOOLEAN;
    (*Validate without side effects. Commit must be infallible and must not yield.*)
  BEGIN
    RETURN (validate # NIL) & (write # NIL) & AddObject(agent, oid, length, read, validate, write)
  END AddWritableScalar;

  PROCEDURE TLV(data: ARRAY OF BYTE; VAR pos: INTEGER; limit: INTEGER;
                VAR tag, first, last: INTEGER): BOOLEAN;
    VAR n, width: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := limit - pos >= 2;
    IF ok THEN
      tag := data[pos]; n := data[pos+1]; INC(pos, 2);
      ok := tag MOD 32 # 31;
      IF n >= 128 THEN
        width := n - 128; n := 0;
        ok := ok & (width > 0) & (width < 127) & (width <= limit - pos);
        WHILE ok & (width > 0) DO
          n := n * 256 + data[pos]; INC(pos); DEC(width);
          ok := n <= limit - pos
        END
      END;
      ok := ok & (n <= limit - pos);
      IF ok THEN first := pos; INC(pos, n); last := pos END
    END
    RETURN ok
  END TLV;

  PROCEDURE ReadInt(data: ARRAY OF BYTE; VAR pos: INTEGER; limit: INTEGER;
                    VAR number: INTEGER): BOOLEAN;
    VAR tag, first, last, i: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := TLV(data, pos, limit, tag, first, last) & (tag = Integer) &
          (last > first) & (last - first <= 4);
    IF ok THEN
      number := 0;
      IF data[first] >= 128 THEN number := -1 END;
      FOR i := first TO last-1 DO number := LSL(number, 8) + data[i] END
    END
    RETURN ok
  END ReadInt;

  PROCEDURE Matches(data: ARRAY OF BYTE; first, last: INTEGER; community: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < last-first) & (i < LEN(community)) &
          (community[i] # 0X) & (community[i] = CHR(data[first+i])) DO INC(i) END
    RETURN (i > 0) & (i = last-first) & (i < LEN(community)) & (community[i] = 0X)
  END Matches;

  PROCEDURE Parse(VAR agent: Agent; data: ARRAY OF BYTE; length: INTEGER;
                  community, writeCommunity: ARRAY OF CHAR; VAR msg: Message): BOOLEAN;
    VAR tag, pos, first, last, end, vbFirst, vbEnd, oidFirst, oidLast, version: INTEGER;
      ok: BOOLEAN;
  BEGIN
    pos := 0; msg.count := 0;
    ok := (length <= MaxMessage) & (length <= LEN(data)) &
          TLV(data, pos, length, tag, first, last) & (tag = Sequence) & (pos = length);
    IF ok THEN
      pos := first;
      ok := ReadInt(data, pos, last, version) & (version = 1) &
            TLV(data, pos, last, tag, msg.communityFirst, msg.communityLast) & (tag = Octets)
    END;
    IF ok THEN
      ok := Matches(data, msg.communityFirst, msg.communityLast, community);
      msg.writable := ~ok & Matches(data, msg.communityFirst, msg.communityLast, writeCommunity);
      ok := (ok OR msg.writable) &
            TLV(data, pos, last, msg.pdu, first, end) & (pos = last) &
            ((msg.pdu = Get) OR (msg.pdu = GetNext) OR (msg.pdu = GetBulk) OR (msg.pdu = SetRequest))
    END;
    IF ok THEN
      pos := first; ok := ReadInt(data, pos, end, msg.id) &
        ReadInt(data, pos, end, msg.nonRepeaters) & ReadInt(data, pos, end, msg.repetitions) &
        TLV(data, pos, end, tag, msg.listFirst, msg.listLast) & (tag = Sequence) & (pos = end)
    END;
    IF ok THEN
      pos := msg.listFirst;
      WHILE ok & (pos < msg.listLast) DO
        ok := (msg.count < MaxBindings) &
              TLV(data, pos, msg.listLast, tag, vbFirst, vbEnd) & (tag = Sequence) &
              TLV(data, vbFirst, vbEnd, tag, oidFirst, oidLast) & (tag = ObjectID) &
              ValidOID(data, oidFirst, oidLast) &
              TLV(data, vbFirst, vbEnd, tag, first, last) & (vbFirst = vbEnd) &
              ((msg.pdu = SetRequest) OR ((tag = Null) & (first = last)));
        IF ok THEN
          agent.bindings[msg.count].first := oidFirst; agent.bindings[msg.count].last := oidLast;
          agent.bindings[msg.count].current := -1; INC(msg.count)
        END
      END
    END
    RETURN ok
  END Parse;

  PROCEDURE PutTLV(VAR dest: ARRAY OF BYTE; VAR pos: INTEGER; tag: INTEGER;
                   data: ARRAY OF BYTE; first, last: INTEGER): BOOLEAN;
    VAR length, i, header: INTEGER; ok: BOOLEAN;
  BEGIN
    length := last - first; header := 2;
    IF length >= 256 THEN header := 4 ELSIF length >= 128 THEN header := 3 END;
    ok := length + header <= LEN(dest) - pos;
    IF ok THEN
      dest[pos] := tag; INC(pos);
      IF header = 4 THEN dest[pos] := 82H; dest[pos+1] := length DIV 256; INC(pos, 2)
      ELSIF header = 3 THEN dest[pos] := 81H; INC(pos)
      END;
      dest[pos] := length MOD 256; INC(pos);
      FOR i := first TO last-1 DO dest[pos] := data[i]; INC(pos) END
    END
    RETURN ok
  END PutTLV;

  PROCEDURE PutInt(VAR dest: ARRAY OF BYTE; VAR pos: INTEGER; tag, number: INTEGER): BOOLEAN;
    VAR data: ARRAY 5 OF BYTE; i, first: INTEGER;
  BEGIN
    data[0] := 0;
    FOR i := 1 TO 4 DO data[i] := ROR(number, (4-i)*8) MOD 256 END;
    first := 1;
    IF tag = Integer THEN
      WHILE (first < 4) &
        (((data[first] = 0) & (data[first+1] < 128)) OR
         ((data[first] = 255) & (data[first+1] >= 128))) DO INC(first) END
    ELSE
      WHILE (first < 4) & (data[first] = 0) DO INC(first) END;
      IF data[first] >= 128 THEN DEC(first) END
    END
    RETURN PutTLV(dest, pos, tag, data, first, 5)
  END PutInt;

  PROCEDURE Finish(VAR dest: ARRAY OF BYTE; first, last: INTEGER);
    VAR length: INTEGER;
  BEGIN
    (*Definite long-form BER length. The three enclosing headers reserve four bytes each.*)
    length := last - first - 4; dest[first+1] := 82H;
    dest[first+2] := length DIV 256; dest[first+3] := length MOD 256
  END Finish;

  PROCEDURE Find(VAR agent: Agent; data: ARRAY OF BYTE; first, last: INTEGER;
                 next: BOOLEAN; VAR missing: INTEGER): INTEGER;
    VAR i, diff, found, length: INTEGER;
  BEGIN
    i := 0; found := -1; missing := NoSuchObject;
    WHILE (i < agent.count) & (found < 0) DO
      length := agent.objects[i].length;
      diff := Compare(data, first, last, agent.objects[i].oid, length);
      IF (~next & (diff = 0)) OR (next & (diff < 0)) THEN found := i
      ELSIF ~next & (last - first >= length-1) &
        (Compare(data, first, first+length-1, agent.objects[i].oid, length-1) = 0) THEN
        IF (last - first = length-1) OR (data[first+length-2] < 128) THEN missing := NoSuchInstance END
      END;
      INC(i)
    END
    RETURN found
  END Find;

  PROCEDURE Emit(VAR agent: Agent; request: ARRAY OF BYTE; VAR dest: ARRAY OF BYTE;
                 VAR pos: INTEGER; idx: INTEGER; next: BOOLEAN;
                 VAR ended: BOOLEAN): BOOLEAN;
    VAR value: Value; start, found, prev, first, last, missing: INTEGER; ok: BOOLEAN;
  BEGIN
    start := pos; prev := agent.bindings[idx].current;
    first := agent.bindings[idx].first; last := agent.bindings[idx].last;
    IF prev < 0 THEN found := Find(agent, request, first, last, next, missing)
    ELSIF prev+1 < agent.count THEN found := prev+1
    ELSE found := -1
    END;
    ended := next & (found < 0); ok := LEN(dest) - pos >= 2;
    IF ok THEN
      dest[pos] := Sequence; INC(pos, 2);
      IF found >= 0 THEN
        ok := PutTLV(dest, pos, ObjectID, agent.objects[found].oid, 0, agent.objects[found].length);
        IF ok THEN
          value.tag := -1; value.length := 0; value.number := 0;
          agent.objects[found].read(value);
          IF (value.tag = Integer) OR (value.tag = Counter32) OR
             (value.tag = Gauge32) OR (value.tag = TimeTicks) THEN
            ok := PutInt(dest, pos, value.tag, value.number)
          ELSIF ((value.tag = Octets) & (0 <= value.length) & (value.length <= MaxValue)) OR
                ((value.tag = ObjectID) & ValidOID(value.bytes, 0, value.length)) THEN
            ok := PutTLV(dest, pos, value.tag, value.bytes, 0, value.length)
          ELSE
            ok := FALSE
          END
        END
      ELSE
        IF prev >= 0 THEN
          ok := PutTLV(dest, pos, ObjectID, agent.objects[prev].oid, 0, agent.objects[prev].length)
        ELSE
          ok := PutTLV(dest, pos, ObjectID, request, first, last)
        END;
        IF next THEN missing := EndOfMibView END;
        ok := ok & (LEN(dest) - pos >= 2);
        IF ok THEN dest[pos] := missing; dest[pos+1] := 0; INC(pos, 2) END
      END
    END;
    IF ok THEN
      (*A missing instance can echo a long OID. Insert its sequence length octets.*)
      IF pos-start-2 >= 128 THEN
        last := pos-start-2;
        IF last >= 256 THEN first := 2 ELSE first := 1 END;
        ok := LEN(dest) - pos >= first;
        IF ok THEN
          WHILE pos > start+2 DO DEC(pos); dest[pos+first] := dest[pos] END;
          dest[start+1] := 80H + first;
          IF first = 2 THEN dest[start+2] := last DIV 256 END;
          dest[start+1+first] := last MOD 256; pos := start + 2 + first + last
        END
      ELSE dest[start+1] := pos-start-2
      END
    END;
    IF ok THEN
      IF found >= 0 THEN agent.bindings[idx].current := found END
    ELSE pos := start
    END
    RETURN ok
  END Emit;

  PROCEDURE SetValues(VAR agent: Agent; request: ARRAY OF BYTE; msg: Message;
                      VAR status, index: INTEGER);
    VAR i, found, missing, tag, first, last, pos: INTEGER; ok: BOOLEAN;
  BEGIN
    i := 0;
    WHILE (i < msg.count) & (status = 0) DO
      found := Find(agent, request, agent.bindings[i].first, agent.bindings[i].last, FALSE, missing);
      IF ~msg.writable THEN
        status := NoAccess;
        IF (found >= 0) & (agent.objects[found].write = NIL) THEN status := NotWritable END
      ELSIF found < 0 THEN status := NoCreation
      ELSIF agent.objects[found].write = NIL THEN status := NotWritable
      ELSE
        pos := agent.bindings[i].last;
        ok := TLV(request, pos, msg.listLast, tag, first, last); ASSERT(ok);
        status := agent.objects[found].validate(tag, request, first, last);
        agent.bindings[i].current := found
      END;
      INC(i)
    END;
    IF status # 0 THEN index := i
    ELSE
      (*The request buffer is unchanged between validation and commit.*)
      FOR i := 0 TO msg.count-1 DO
        pos := agent.bindings[i].last;
        ok := TLV(request, pos, msg.listLast, tag, first, last); ASSERT(ok);
        found := agent.bindings[i].current;
        agent.objects[found].write(request, first, last)
      END
    END
  END SetValues;

  PROCEDURE RespondWithWrite*(VAR agent: Agent; request: ARRAY OF BYTE; length: INTEGER;
                     community, writeCommunity: ARRAY OF CHAR; VAR response: ARRAY OF BYTE): INTEGER;
    (*Pass distinct request and response buffers. Zero means silently discard.*)
    VAR msg: Message;
      pos, pduAt, statusAt, listAt, status, index, i, r: INTEGER;
      ok, ended, allEnded: BOOLEAN;
  BEGIN
    pos := 0;
    IF (LEN(response) = MaxMessage) &
       Parse(agent, request, length, community, writeCommunity, msg) THEN
      response[0] := Sequence; pos := 4;
      ok := PutInt(response, pos, Integer, 1) &
            PutTLV(response, pos, Octets, request, msg.communityFirst, msg.communityLast);
      pduAt := pos;
      IF ok & (LEN(response) - pos >= 20) THEN
        response[pos] := Response; INC(pos, 4);
        ok := PutInt(response, pos, Integer, msg.id);
        statusAt := pos;
        response[pos] := Integer; response[pos+1] := 1; response[pos+2] := 0;
        response[pos+3] := Integer; response[pos+4] := 1; response[pos+5] := 0;
        INC(pos, 6); listAt := pos; response[pos] := Sequence; INC(pos, 4);
        status := 0; index := 0;
        IF msg.pdu = SetRequest THEN
          IF msg.listLast-msg.listFirst <= LEN(response) - pos THEN
            SetValues(agent, request, msg, status, index);
            FOR i := msg.listFirst TO msg.listLast-1 DO response[pos] := request[i]; INC(pos) END
          ELSE status := 1; index := 0 (*tooBig*)
          END
        ELSIF msg.pdu = GetBulk THEN
          i := 0;
          IF msg.nonRepeaters < 0 THEN msg.nonRepeaters := 0
          ELSIF msg.nonRepeaters > msg.count THEN msg.nonRepeaters := msg.count END;
          WHILE ok & (i < msg.nonRepeaters) DO
            ok := Emit(agent, request, response, pos, i, TRUE, ended); INC(i)
          END;
          r := 0; allEnded := msg.nonRepeaters = msg.count;
          WHILE ok & ~allEnded & (r < msg.repetitions) DO
            i := msg.nonRepeaters; allEnded := TRUE;
            WHILE ok & (i < msg.count) DO
              ok := Emit(agent, request, response, pos, i, TRUE, ended);
              allEnded := allEnded & ended; INC(i)
            END;
            INC(r)
          END
        ELSE
          i := 0;
          WHILE ok & (i < msg.count) DO
            ok := Emit(agent, request, response, pos, i, msg.pdu = GetNext, ended); INC(i)
          END;
          IF ~ok THEN status := 1; pos := listAt+4 END
        END;
        response[statusAt+2] := status; response[statusAt+5] := index;
        Finish(response, listAt, pos); Finish(response, pduAt, pos); Finish(response, 0, pos)
      ELSE pos := 0
      END
    END
    RETURN pos
  END RespondWithWrite;

  PROCEDURE Respond*(VAR agent: Agent; request: ARRAY OF BYTE; length: INTEGER;
                     community: ARRAY OF CHAR; VAR response: ARRAY OF BYTE): INTEGER;
  BEGIN RETURN RespondWithWrite(agent, request, length, community, "", response)
  END Respond;
END SNMP.
