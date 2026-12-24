MODULE AESCTRTest;
  IMPORT Main, MainDebug, Out, UART, AESCTR;
  CONST
    (*NIST SP 800-38A F.5.1.*)
    Key = $2B7E151628AED2A6ABF7158809CF4F3C$;
    IV = $F0F1F2F3F4F5F6F7F8F9FAFBFCFDFEFF$;
    Plain = $6BC1BEE22E409F96E93D7E117393172AAE2D8A571E03AC9C9EB76FAC45AF8E51
             30C81C46A35CE411E5FBC1191A0A52EFF69F2445DF4F9B17AD2B417BE66C3710$;
    Encrypted = $874D6191B620E3261BEF6864990DB6CE9806F66B7970FDFF8617187BB9FFFDFF
                 5AE4DF3EDBD5D35E5B4F09020DB03EAB1E031DDA2FBE03D1792170A0F3009CEE$;
  VAR
    key, iv: ARRAY 16 OF BYTE;
    data: ARRAY 64 OF BYTE;
    state: AESCTR.State;

  PROCEDURE Load(text: ARRAY OF CHAR; VAR bytes: ARRAY OF BYTE);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO LEN(bytes)-1 DO bytes[i] := ORD(text[i]) END
  END Load;

  PROCEDURE Check(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO LEN(data)-1 DO ASSERT(data[i] = ORD(text[i])) END
  END Check;

BEGIN
  Out.Init(UART.PutCh);
  Load(Key, key); Load(IV, iv); Load(Plain, data);
  AESCTR.Init(state, key, iv); AESCTR.Apply(state, data, 0, 0);
  AESCTR.Apply(state, data, 0, 7); AESCTR.Apply(state, data, 7, 18);
  AESCTR.Apply(state, data, 25, 39); Check(Encrypted);
  AESCTR.Init(state, key, iv); AESCTR.Apply(state, data, 0, 64); Check(Plain);
  AESCTR.Clear(state);
  Out.String("AESCTRTest PASS"); Out.Ln; Main.Abort
END AESCTRTest.
