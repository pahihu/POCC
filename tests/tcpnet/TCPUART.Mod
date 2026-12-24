MODULE TCPUART;
  CONST size = 8192;
  VAR ring: ARRAY size OF BYTE;
    head, count, n, payload, link: INTEGER;
    text: ARRAY 256 OF CHAR;
    Stall*, Silent*, Error*, BadHeader*: BOOLEAN;
    Commands*, Bytes*: INTEGER;
    Hash*: INTEGER;

  PROCEDURE Feed*(b: BYTE);
  BEGIN ASSERT(count < size); ring[(head + count) MOD size] := b; INC(count) END Feed;

  PROCEDURE Text*(s: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN i := 0; WHILE s[i] # 0X DO Feed(ORD(s[i])); INC(i) END END Text;

  PROCEDURE Line(s: ARRAY OF CHAR);
  BEGIN Text(s); Feed(13); Feed(10) END Line;

  PROCEDURE Read*(VAR b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN ready := count > 0;
    IF ready THEN b := ring[head]; head := (head + 1) MOD size; DEC(count) END
    RETURN ready
  END Read;

  PROCEDURE Write*(b: BYTE): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    IF ~Stall THEN
      IF payload > 0 THEN
        INC(Bytes); Hash := (Hash + b) MOD 65536; DEC(payload);
        IF (payload = 0) & ~Silent THEN Line("SEND OK") END
      ELSIF b = 10 THEN
        text[n] := 0X; INC(Commands); n := 0;
        IF ~Silent THEN
          IF Error THEN Error := FALSE; Line("ERROR")
          ELSIF (text[0] = "A") & (text[3] = "C") & (text[4] = "I") &
              (text[5] = "P") & (text[6] = "S") & (text[7] = "E") THEN
            link := ORD(text[11]) - 30H; i := 13; payload := 0;
            WHILE text[i] # 0X DO payload := payload * 10 + ORD(text[i]) - 30H; INC(i) END;
            Line("OK"); Text("> ")
          ELSIF (text[0] = "A") & (text[6] = "S") & (text[7] = "T") THEN
            Feed(ORD(text[12])); Line(",CONNECT"); Line("OK")
          ELSIF (text[0] = "A") & (text[6] = "C") & (text[7] = "L") THEN
            Feed(ORD(text[12])); Line(",CLOSED"); Line("OK")
          ELSE Line("OK") END
        END
      ELSIF b # 13 THEN
        ASSERT(n < LEN(text) - 1); text[n] := CHR(b); INC(n)
      END
    END
    RETURN ~Stall
  END Write;

  PROCEDURE Configure*(stall, silent, error: BOOLEAN);
  BEGIN Stall := stall; Silent := silent; Error := error END Configure;

  PROCEDURE Reset*;
  BEGIN head := 0; count := 0; n := 0; payload := 0;
    Stall := FALSE; Silent := FALSE; Error := FALSE; Bytes := 0; Hash := 0; Commands := 0
  END Reset;
BEGIN Reset
END TCPUART.
