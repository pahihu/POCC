MODULE AESCTR;
  IMPORT SYSTEM;
  CONST
    SBox = $
    63 7C 77 7B F2 6B 6F C5 30 01 67 2B FE D7 AB 76
    CA 82 C9 7D FA 59 47 F0 AD D4 A2 AF 9C A4 72 C0
    B7 FD 93 26 36 3F F7 CC 34 A5 E5 F1 71 D8 31 15
    04 C7 23 C3 18 96 05 9A 07 12 80 E2 EB 27 B2 75
    09 83 2C 1A 1B 6E 5A A0 52 3B D6 B3 29 E3 2F 84
    53 D1 00 ED 20 FC B1 5B 6A CB BE 39 4A 4C 58 CF
    D0 EF AA FB 43 4D 33 85 45 F9 02 7F 50 3C 9F A8
    51 A3 40 8F 92 9D 38 F5 BC B6 DA 21 10 FF F3 D2
    CD 0C 13 EC 5F 97 44 17 C4 A7 7E 3D 64 5D 19 73
    60 81 4F DC 22 2A 90 88 46 EE B8 14 DE 5E 0B DB
    E0 32 3A 0A 49 06 24 5C C2 D3 AC 62 91 95 E4 79
    E7 C8 37 6D 8D D5 4E A9 6C 56 F4 EA 65 7A AE 08
    BA 78 25 2E 1C A6 B4 C6 E8 DD 74 1F 4B BD 8B 8A
    70 3E B5 66 48 03 F6 0E 61 35 57 B9 86 C1 1D 9E
    E1 F8 98 11 69 D9 8E 94 9B 1E 87 E9 CE 55 28 DF
    8C A1 89 0D BF E6 42 68 41 99 2D 0F B0 54 BB 16$;
  TYPE
    Block = ARRAY 16 OF BYTE;
    State* = RECORD
      key: ARRAY 176 OF BYTE;
      counter, stream: Block;
      used: INTEGER
    END;

  VAR Cipher*: ARRAY 11 OF CHAR;

  PROCEDURE Xor(a, b: INTEGER): INTEGER;
  BEGIN RETURN SYSTEM.VAL(INTEGER, SYSTEM.VAL(SET, a) / SYSTEM.VAL(SET, b))
  END Xor;

  PROCEDURE Sub(a: INTEGER): INTEGER;
    VAR b: BYTE; n: INTEGER;
  BEGIN SYSTEM.GET(SYSTEM.ADR(SBox) + a, b); n := b
    RETURN n
  END Sub;

  PROCEDURE Double(a: INTEGER): INTEGER;
  BEGIN RETURN Xor(a * 2 MOD 256, (a DIV 128) * 27)
  END Double;

  PROCEDURE Init*(VAR s: State; key, iv: ARRAY OF BYTE);
    VAR i, j, rc, t: INTEGER; w: ARRAY 4 OF BYTE;
  BEGIN ASSERT((LEN(key) >= 16) & (LEN(iv) >= 16));
    FOR i := 0 TO 15 DO s.key[i] := key[i]; s.counter[i] := iv[i] END;
    rc := 1;
    FOR i := 4 TO 43 DO
      j := 4*i;
      IF i MOD 4 = 0 THEN
        w[0] := Xor(Sub(s.key[j-3]), rc); rc := Double(rc);
        w[1] := Sub(s.key[j-2]); w[2] := Sub(s.key[j-1]); w[3] := Sub(s.key[j-4])
      ELSE
        FOR t := 0 TO 3 DO w[t] := s.key[j-4+t] END
      END;
      FOR t := 0 TO 3 DO s.key[j+t] := Xor(s.key[j-16+t], w[t]); w[t] := 0 END
    END;
    s.used := 16
  END Init;

  PROCEDURE Next(VAR s: State);
    VAR round, i, j, a, b, c, d, total, carry: INTEGER;
      shifted: Block;
  BEGIN
    FOR i := 0 TO 15 DO s.stream[i] := Xor(s.counter[i], s.key[i]) END;
    FOR round := 1 TO 10 DO
      FOR i := 0 TO 15 DO
        j := ((i DIV 4 + i MOD 4) MOD 4)*4 + i MOD 4;
        shifted[i] := Sub(s.stream[j])
      END;
      IF round # 10 THEN
        FOR i := 0 TO 12 BY 4 DO
          a := shifted[i]; b := shifted[i+1]; c := shifted[i+2]; d := shifted[i+3];
          total := Xor(Xor(a,b), Xor(c,d));
          shifted[i] := Xor(Xor(a,total), Double(Xor(a,b)));
          shifted[i+1] := Xor(Xor(b,total), Double(Xor(b,c)));
          shifted[i+2] := Xor(Xor(c,total), Double(Xor(c,d)));
          shifted[i+3] := Xor(Xor(d,total), Double(Xor(d,a)))
        END
      END;
      FOR i := 0 TO 15 DO s.stream[i] := Xor(shifted[i], s.key[16*round+i]) END
    END;
    carry := 1;
    FOR i := 15 TO 0 BY -1 DO
      j := s.counter[i] + carry; s.counter[i] := j MOD 256; carry := j DIV 256;
      shifted[i] := 0
    END;
    s.used := 0
  END Next;

  PROCEDURE Apply*(VAR s: State; VAR data: ARRAY OF BYTE; start, n: INTEGER);
    VAR i: INTEGER;
  BEGIN ASSERT((start >= 0) & (n >= 0) & (start <= LEN(data)) & (n <= LEN(data)-start));
    FOR i := start TO start+n-1 DO
      IF s.used = 16 THEN Next(s) END;
      data[i] := Xor(data[i], s.stream[s.used]); INC(s.used)
    END
  END Apply;

  PROCEDURE Clear*(VAR s: State);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO SYSTEM.SIZE(State) DIV 4 - 1 DO SYSTEM.PUT(SYSTEM.ADR(s)+4*i, 0) END
  END Clear;
BEGIN Cipher := "aes128-ctr"
END AESCTR.
