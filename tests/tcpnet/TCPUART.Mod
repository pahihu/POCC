MODULE TCPUART;
  CONST size = 8192; TCP* = 1;
  TYPE CommandText = ARRAY 256 OF CHAR;
  VAR ring: ARRAY size OF BYTE;
    head, count, n, payload, link: INTEGER;
    LastCommand*: CommandText;
    Stall*, Silent*, Error*, BadHeader*: BOOLEAN;
    Commands*, Bytes*: INTEGER;
    Hash*: INTEGER;

  PROCEDURE Claim*(client: INTEGER): BOOLEAN;
  BEGIN RETURN client = TCP
  END Claim;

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
        LastCommand[n] := 0X; INC(Commands); n := 0;
        IF ~Silent THEN
          IF Error THEN Error := FALSE; Line("ERROR")
          ELSIF (LastCommand[0] = "A") & (LastCommand[3] = "C") & (LastCommand[4] = "I") &
              (LastCommand[5] = "P") & (LastCommand[6] = "S") & (LastCommand[7] = "E") & (LastCommand[8] = "N") THEN
            link := ORD(LastCommand[11]) - 30H; i := 13; payload := 0;
            WHILE LastCommand[i] # 0X DO payload := payload * 10 + ORD(LastCommand[i]) - 30H; INC(i) END;
            Line("OK"); Text("> ")
          ELSIF (LastCommand[0] = "A") & (LastCommand[6] = "S") & (LastCommand[7] = "T") THEN
            Feed(ORD(LastCommand[12])); Line(",CONNECT"); Line("OK")
          ELSIF (LastCommand[0] = "A") & (LastCommand[6] = "C") & (LastCommand[7] = "L") THEN
            Feed(ORD(LastCommand[12])); Line(",CLOSED"); Line("OK")
          ELSE Line("OK") END
        END
      ELSIF b # 13 THEN
        ASSERT(n < LEN(LastCommand) - 1); LastCommand[n] := CHR(b); INC(n)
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
