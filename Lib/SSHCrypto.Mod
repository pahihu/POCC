MODULE SSHCrypto;
  IMPORT Word32, SYSTEM;

  CONST
    Limbs = 20; Radix = 8192;
    (*SHA-256 round constants in RISC5 little-endian word order.*)
    RoundConstants = $
      98 2F 8A 42 91 44 37 71 CF FB C0 B5 A5 DB B5 E9 5B C2 56 39 F1 11 F1 59 A4 82 3F 92 D5 5E 1C AB
      98 AA 07 D8 01 5B 83 12 BE 85 31 24 C3 7D 0C 55 74 5D BE 72 FE B1 DE 80 A7 06 DC 9B 74 F1 9B C1
      C1 69 9B E4 86 47 BE EF C6 9D C1 0F CC A1 0C 24 6F 2C E9 2D AA 84 74 4A DC A9 B0 5C DA 88 F9 76
      52 51 3E 98 6D C6 31 A8 C8 27 03 B0 C7 7F 59 BF F3 0B E0 C6 47 91 A7 D5 51 63 CA 06 67 29 29 14
      85 0A B7 27 38 21 1B 2E FC 6D 2C 4D 13 0D 38 53 54 73 0A 65 BB 0A 6A 76 2E C9 C2 81 85 2C 72 92
      A1 E8 BF A2 4B 66 1A A8 70 8B 4B C2 A3 51 6C C7 19 E8 92 D1 24 06 99 D6 85 35 0E F4 70 A0 6A 10
      16 C1 A4 19 08 6C 37 1E 4C 77 48 27 B5 BC B0 34 B3 0C 1C 39 4A AA D8 4E 4F CA 9C 5B F3 6F 2E 68
      EE 82 8F 74 6F 63 A5 78 14 78 C8 84 08 02 C7 8C FA FF BE 90 EB 6C 50 A4 F7 A3 F9 BE F2 78 71 C6$;

  TYPE
    Bytes32* = ARRAY 32 OF BYTE;
    Field = ARRAY Limbs OF INTEGER;
    Checkpoint* = PROCEDURE;
    Work* = RECORD
      u, x2, z2, x3, z3, a, b, c, d: Field;
      checkpoint: Checkpoint;
      wide: ARRAY 2*Limbs-1 OF INTEGER
    END;
    Hash* = RECORD
      h: ARRAY 8 OF INTEGER;
      block: ARRAY 16 OF INTEGER;
      length: INTEGER
    END;

  VAR
    KeyExchange*: ARRAY 18 OF CHAR;
    MACAlgorithm*: ARRAY 30 OF CHAR;

  PROCEDURE Normalize(VAR a: Field);
    VAR i, pass, carry: INTEGER;
  BEGIN
    (*First carry reduces wide coefficients, then fold the top at bit 255.
      A second carry can cross bit 255 by at most one. The last fold fits
      after that wrap. All three passes have a fixed, public iteration count.*)
    FOR pass := 0 TO 2 DO
      FOR i := 0 TO Limbs-2 DO
        carry := a[i] DIV Radix; a[i] := a[i] MOD Radix; INC(a[i+1], carry)
      END;
      carry := a[Limbs-1] DIV 256; a[Limbs-1] := a[Limbs-1] MOD 256;
      INC(a[0], 19*carry)
    END
  END Normalize;

  PROCEDURE Product(VAR w: Work; VAR value: Field; a, b: Field);
    VAR i, j, ai: INTEGER;
  BEGIN
    FOR i := 0 TO 2*Limbs-2 DO w.wide[i] := 0 END;
    (*At most twenty products of 13-bit digits per coefficient.*)
    FOR i := 0 TO Limbs-1 DO
      ai := a[i];
      FOR j := 0 TO Limbs-1 DO INC(w.wide[i+j], ai*b[j]) END
    END;
    FOR i := 0 TO 2*Limbs-3 DO
      INC(w.wide[i+1], w.wide[i] DIV Radix); w.wide[i] := w.wide[i] MOD Radix
    END;
    (*2^260 = 608 mod (2^255 - 19).*)
    FOR i := 0 TO Limbs-2 DO value[i] := w.wide[i] + 608*w.wide[i+Limbs] END;
    value[Limbs-1] := w.wide[Limbs-1]; Normalize(value);
    IF w.checkpoint # NIL THEN w.checkpoint END
  END Product;

  PROCEDURE Sum(VAR value: Field; a, b: Field; sign: INTEGER);
    VAR i: INTEGER;
  BEGIN
    value[0] := a[0] + sign*b[0] + 2*(Radix-19);
    FOR i := 1 TO Limbs-2 DO value[i] := a[i] + sign*b[i] + 2*(Radix-1) END;
    value[Limbs-1] := a[Limbs-1] + sign*b[Limbs-1] + 510;
    Normalize(value)
  END Sum;

  PROCEDURE Swap(VAR a, b: Field; bit: INTEGER);
    VAR i: INTEGER; mask, ai, bi, diff: SET;
  BEGIN
    mask := SYSTEM.VAL(SET, -bit);
    FOR i := 0 TO Limbs-1 DO
      ai := SYSTEM.VAL(SET, a[i]); bi := SYSTEM.VAL(SET, b[i]);
      diff := (ai / bi) * mask;
      a[i] := SYSTEM.VAL(INTEGER, ai / diff); b[i] := SYSTEM.VAL(INTEGER, bi / diff)
    END
  END Swap;

  PROCEDURE Decode(key: Bytes32; VAR a: Field);
    VAR i, j, bits, acc, byte: INTEGER;
  BEGIN
    j := 0; acc := 0; bits := 0;
    FOR i := 0 TO 31 DO
      byte := key[i]; IF i = 31 THEN byte := byte MOD 128 END;
      INC(acc, LSL(byte, bits)); INC(bits, 8);
      IF bits >= 13 THEN
        a[j] := acc MOD Radix; INC(j); acc := acc DIV Radix; DEC(bits, 13)
      END
    END;
    a[j] := acc
  END Decode;

  PROCEDURE Encode(VAR a, reduced: Field; VAR key: Bytes32): BOOLEAN;
    VAR i, j, bits, acc, p, d, borrow, nonzero: INTEGER;
  BEGIN
    borrow := 0;
    FOR i := 0 TO Limbs-1 DO
      p := Radix-1;
      IF i = 0 THEN p := Radix-19 ELSIF i = Limbs-1 THEN p := 255 END;
      d := a[i] - p - borrow; borrow := -ASR(d, 31); reduced[i] := d MOD Radix
    END;
    Swap(a, reduced, 1-borrow);
    j := 0; acc := 0; bits := 0; nonzero := 0;
    FOR i := 0 TO 31 DO
      IF bits < 8 THEN INC(acc, LSL(a[j], bits)); INC(j); INC(bits, 13) END;
      key[i] := acc MOD 256; INC(nonzero, key[i]); acc := acc DIV 256; DEC(bits, 8)
    END
    RETURN nonzero # 0
  END Encode;

  PROCEDURE X25519*(VAR work: Work; scalar, peer: Bytes32; VAR value: Bytes32;
                    checkpoint: Checkpoint): BOOLEAN;
    VAR pos, i, byte, bit, prev: INTEGER; good: BOOLEAN;
  BEGIN
    work.checkpoint := checkpoint; Decode(peer, work.u);
    FOR i := 0 TO Limbs-1 DO work.x2[i] := 0; work.z2[i] := 0; work.z3[i] := 0 END;
    work.x2[0] := 1; work.x3 := work.u; work.z3[0] := 1; prev := 0;
    FOR pos := 254 TO 0 BY -1 DO
      i := pos DIV 8; byte := scalar[i];
      IF i = 31 THEN byte := byte MOD 64 + 64
      ELSIF i = 0 THEN byte := byte DIV 8 * 8 END;
      bit := ASR(byte, pos MOD 8) MOD 2;
      Swap(work.x2, work.x3, (prev + bit) MOD 2);
      Swap(work.z2, work.z3, (prev + bit) MOD 2); prev := bit;

      (*RFC 7748 Montgomery ladder. Reuse coordinates once their inputs die.*)
      Sum(work.a, work.x2, work.z2, 1); Sum(work.b, work.x2, work.z2, -1);
      Sum(work.c, work.x3, work.z3, 1); Sum(work.d, work.x3, work.z3, -1);
      Product(work, work.d, work.d, work.a); Product(work, work.c, work.c, work.b);
      Sum(work.x3, work.d, work.c, 1); Sum(work.z3, work.d, work.c, -1);
      Product(work, work.x3, work.x3, work.x3);
      Product(work, work.z3, work.z3, work.z3); Product(work, work.z3, work.z3, work.u);
      Product(work, work.a, work.a, work.a); Product(work, work.b, work.b, work.b);
      Sum(work.c, work.a, work.b, -1);
      Product(work, work.x2, work.a, work.b);
      FOR i := 0 TO Limbs-1 DO work.d[i] := 121665*work.c[i] END;
      Normalize(work.d); Sum(work.d, work.a, work.d, 1);
      Product(work, work.z2, work.c, work.d)
    END;
    Swap(work.x2, work.x3, prev); Swap(work.z2, work.z3, prev);
    (*Raise z2 to p-2 = 2^255-21. Its only zero bits below bit 255 are 2 and 4.*)
    work.a := work.z2;
    FOR pos := 253 TO 0 BY -1 DO
      Product(work, work.a, work.a, work.a);
      IF (pos # 2) & (pos # 4) THEN Product(work, work.a, work.a, work.z2) END
    END;
    Product(work, work.x2, work.x2, work.a);
    good := Encode(work.x2, work.b, value);
    (*Wipe field intermediates and clear the checkpoint.*)
    CLEAR(work)
    RETURN good
  END X25519;

  PROCEDURE PublicKey*(VAR work: Work; scalar: Bytes32; VAR value: Bytes32; checkpoint: Checkpoint);
    VAR base: Bytes32; i: INTEGER; good: BOOLEAN;
  BEGIN
    FOR i := 1 TO 31 DO base[i] := 0 END; base[0] := 9;
    good := X25519(work, scalar, base, value, checkpoint); ASSERT(good)
  END PublicKey;

  PROCEDURE Transform(VAR hash: Hash);
    VAR a, b, c, d, e, f, g, h, i, j, x, y, t, k: INTEGER;
      s0, s1, ch, maj: SET;
  BEGIN
    a := hash.h[0]; b := hash.h[1]; c := hash.h[2]; d := hash.h[3];
    e := hash.h[4]; f := hash.h[5]; g := hash.h[6]; h := hash.h[7];
    FOR i := 0 TO 63 DO
      j := i MOD 16;
      IF i >= 16 THEN
        x := hash.block[(i-15) MOD 16]; y := hash.block[(i-2) MOD 16];
        s0 := SYSTEM.VAL(SET, Word32.Rotate(x, 7)) / SYSTEM.VAL(SET, Word32.Rotate(x, 18)) /
              SYSTEM.VAL(SET, Word32.Rotate(x, 3) MOD 20000000H);
        s1 := SYSTEM.VAL(SET, Word32.Rotate(y, 17)) / SYSTEM.VAL(SET, Word32.Rotate(y, 19)) /
              SYSTEM.VAL(SET, Word32.Rotate(y, 10) MOD 400000H);
        INC(hash.block[j], SYSTEM.VAL(INTEGER, s0) + hash.block[(i-7) MOD 16] + SYSTEM.VAL(INTEGER, s1))
      END;
      s0 := SYSTEM.VAL(SET, Word32.Rotate(a, 2)) / SYSTEM.VAL(SET, Word32.Rotate(a, 13)) / SYSTEM.VAL(SET, Word32.Rotate(a, 22));
      s1 := SYSTEM.VAL(SET, Word32.Rotate(e, 6)) / SYSTEM.VAL(SET, Word32.Rotate(e, 11)) / SYSTEM.VAL(SET, Word32.Rotate(e, 25));
      ch := SYSTEM.VAL(SET, g) / (SYSTEM.VAL(SET, e) * (SYSTEM.VAL(SET, f) / SYSTEM.VAL(SET, g)));
      maj := (SYSTEM.VAL(SET, a) * SYSTEM.VAL(SET, b)) +
             (SYSTEM.VAL(SET, c) * (SYSTEM.VAL(SET, a) + SYSTEM.VAL(SET, b)));
      k := Word32.LoadLE(SYSTEM.ADR(RoundConstants) + 4*i);
      t := h + SYSTEM.VAL(INTEGER, s1) + SYSTEM.VAL(INTEGER, ch) + k + hash.block[j];
      h := g; g := f; f := e; e := d + t; d := c; c := b; b := a;
      a := t + SYSTEM.VAL(INTEGER, s0) + SYSTEM.VAL(INTEGER, maj)
    END;
    INC(hash.h[0], a); INC(hash.h[1], b); INC(hash.h[2], c); INC(hash.h[3], d);
    INC(hash.h[4], e); INC(hash.h[5], f); INC(hash.h[6], g); INC(hash.h[7], h)
  END Transform;

  PROCEDURE Init*(VAR hash: Hash);
  BEGIN
    hash.length := 0;
    hash.h[0] := 6A09E667H; hash.h[1] := 0BB67AE85H; hash.h[2] := 3C6EF372H; hash.h[3] := 0A54FF53AH;
    hash.h[4] := 510E527FH; hash.h[5] := 9B05688CH; hash.h[6] := 1F83D9ABH; hash.h[7] := 5BE0CD19H
  END Init;

  PROCEDURE Put(VAR hash: Hash; b: BYTE);
    VAR i, j: INTEGER;
  BEGIN
    i := hash.length MOD 64; j := i DIV 4;
    IF i MOD 4 = 0 THEN hash.block[j] := b
    ELSE hash.block[j] := LSL(hash.block[j], 8) + b END;
    INC(hash.length);
    IF i = 63 THEN Transform(hash) END
  END Put;

  PROCEDURE Word(VAR hash: Hash; n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 24 TO 0 BY -8 DO Put(hash, Word32.Rotate(n, i) MOD 256) END
  END Word;

  PROCEDURE Span*(VAR hash: Hash; data: ARRAY OF BYTE; start, n: INTEGER);
    VAR i: INTEGER;
  BEGIN
    ASSERT((start >= 0) & (n >= 0) & (start <= LEN(data)) & (n <= LEN(data)-start));
    FOR i := start TO start+n-1 DO Put(hash, data[i]) END
  END Span;

  PROCEDURE Bytes*(VAR hash: Hash; data: ARRAY OF BYTE; n: INTEGER);
  BEGIN Span(hash, data, 0, n)
  END Bytes;

  PROCEDURE String*(VAR hash: Hash; data: ARRAY OF BYTE; n: INTEGER);
  BEGIN Word(hash, n); Bytes(hash, data, n)
  END String;

  PROCEDURE Finish*(VAR hash: Hash; VAR digest: Bytes32);
    VAR length, i, j: INTEGER;
  BEGIN
    length := hash.length; Put(hash, 128);
    WHILE hash.length MOD 64 # 56 DO Put(hash, 0) END;
    Word(hash, Word32.Rotate(length, 29) MOD 8); Word(hash, LSL(length, 3));
    FOR i := 0 TO 7 DO
      FOR j := 0 TO 3 DO digest[4*i+j] := Word32.Rotate(hash.h[i], 24-8*j) MOD 256 END
    END;
    CLEAR(hash)
  END Finish;

  PROCEDURE Secret*(VAR hash: Hash; shared: Bytes32);
    (*RFC 8731 hashes the raw X25519 octets as a big-endian positive mpint.*)
    VAR i, j, pad: INTEGER;
  BEGIN
    i := 0; WHILE (i < 32) & (shared[i] = 0) DO INC(i) END;
    pad := 0; IF (i < 32) & (shared[i] >= 128) THEN pad := 1 END;
    Word(hash, 32-i+pad); IF pad # 0 THEN Put(hash, 0) END;
    FOR j := i TO 31 DO Put(hash, shared[j]) END
  END Secret;

  PROCEDURE Derive*(VAR hash: Hash; shared, exchangeHash, sessionID: Bytes32;
                    letter: CHAR; VAR key: Bytes32);
    (*First 32 bytes of RFC 4253 KDF. AES-128 uses the first 16 bytes.*)
  BEGIN
    ASSERT(("A" <= letter) & (letter <= "F"));
    Init(hash); Secret(hash, shared); Bytes(hash, exchangeHash, 32);
    Put(hash, ORD(letter)); Bytes(hash, sessionID, 32); Finish(hash, key)
  END Derive;

  PROCEDURE Pad(VAR hash: Hash; key: Bytes32; pad: INTEGER);
    VAR i, value: INTEGER; b: SET;
  BEGIN
    Init(hash);
    FOR i := 0 TO 31 DO
      value := key[i]; b := SYSTEM.VAL(SET, value) / SYSTEM.VAL(SET, pad);
      Put(hash, SYSTEM.VAL(INTEGER, b))
    END;
    FOR i := 32 TO 63 DO Put(hash, pad) END
  END Pad;

  PROCEDURE BeginMAC*(VAR hash: Hash; key: Bytes32; sequence, packetLength: INTEGER);
  BEGIN
    ASSERT(packetLength >= 0);
    Pad(hash, key, 36H); Word(hash, sequence); Word(hash, packetLength)
  END BeginMAC;

  PROCEDURE FinishMAC*(VAR hash: Hash; key: Bytes32; VAR tag: Bytes32);
    VAR inner: Bytes32; i: INTEGER;
  BEGIN
    Finish(hash, inner); Pad(hash, key, 5CH); Bytes(hash, inner, 32); Finish(hash, tag);
    FOR i := 0 TO 31 DO inner[i] := 0 END
  END FinishMAC;

  PROCEDURE EqualTag*(a, b: Bytes32): BOOLEAN;
    VAR i, x, y: INTEGER; diff: SET;
  BEGIN
    diff := {};
    FOR i := 0 TO 31 DO
      x := a[i]; y := b[i]; diff := diff + (SYSTEM.VAL(SET, x) / SYSTEM.VAL(SET, y))
    END
    RETURN diff = {}
  END EqualTag;
BEGIN
  KeyExchange := "curve25519-sha256"; MACAlgorithm := "hmac-sha2-256-etm@openssh.com"
END SSHCrypto.
