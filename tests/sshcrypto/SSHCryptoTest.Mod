MODULE SSHCryptoTest;
  IMPORT Main, MainDebug, Out, UART, SSHCrypto;
  CONST
    (*RFC 7748 section 6.1 and independent SHA-256/HMAC reference results.*)
    Alice = $77076D0A7318A57D3C16C17251B26645DF4C2F87EBC0992AB177FBA51DB92C2A$;
    AlicePub = $8520F0098930A754748B7DDCB43EF75A0DBF3A0D26381AF4EBA4A98EAA9B4E6A$;
    Bob = $5DAB087E624A8A4B79E17F8B83800EE66F3BB1292618B6FD1C2F8B27FF88E0EB$;
    BobPub = $DE9EDB7D7B7DC1B4D35B61C2ECE435373F8343C85B78674DADFC7E146F882B4F$;
    Shared = $4A5D9D5BA4CE2DE1728E3BF480350F25E07E21C947D19E3376F09B3C1E161742$;
    Dense = $A5000000000000000000000000000000000000000000000000000000000000F2$;
    Exchange = $3F4D4A8CE09AFCF9F481C4EAF04DC2698AFF836CE0E40B6C3225BF6F419E72C6$;
    Derived = $BE7EAA7FB7FE956A079522C18F3DE61CE952B6A996EA2420E34E4068E2BD0CEA$;
    MAC = $8F111F039FBBF8C6186477F3D845DF4BF0C4B615C9504386AEFA509BAC9C40DD$;
    Empty = $E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855$;
  VAR
    a, b, key, zero, value, expected, shared, exchange: SSHCrypto.Bytes32;
    work: SSHCrypto.Work;
    hash: SSHCrypto.Hash;
    msg: ARRAY 60 OF BYTE; literal: ARRAY 3 OF BYTE;

  PROCEDURE Load(data: ARRAY OF CHAR; VAR out: SSHCrypto.Bytes32);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 31 DO out[i] := ORD(data[i]) END
  END Load;

  PROCEDURE Check(data: ARRAY OF CHAR);
  BEGIN Load(data, expected); ASSERT(SSHCrypto.EqualTag(value, expected))
  END Check;

  PROCEDURE Hashes;
    VAR i: INTEGER;
  BEGIN
    SSHCrypto.Init(hash); SSHCrypto.Finish(hash, value); Check(Empty);
    FOR i := 0 TO 59 DO msg[i] := i END;
    literal[0] := 97; literal[1] := 98; literal[2] := 99;
    SSHCrypto.Init(hash); SSHCrypto.String(hash, literal, 3);
    SSHCrypto.String(hash, msg, 60); Load(Dense, shared); SSHCrypto.Secret(hash, shared);
    SSHCrypto.Finish(hash, value); Check(Exchange); exchange := value;
    Load(Shared, b); SSHCrypto.Derive(hash, shared, exchange, b, "F", value);
    Check(Derived);
    FOR i := 0 TO 31 DO key[i] := i END;
    SSHCrypto.BeginMAC(hash, key, 0F1234567H, 60);
    SSHCrypto.Bytes(hash, msg, 59); literal[0] := 59; SSHCrypto.Bytes(hash, literal, 1);
    SSHCrypto.FinishMAC(hash, key, value); Check(MAC);
    expected[31] := (expected[31] + 1) MOD 256;
    ASSERT(~SSHCrypto.EqualTag(value, expected))
  END Hashes;

  PROCEDURE Curves;
    VAR i: INTEGER;
  BEGIN
    Load(Alice, a); SSHCrypto.PublicKey(work, a, value, NIL); Check(AlicePub);
    Load(Bob, b); SSHCrypto.PublicKey(work, b, value, NIL); Check(BobPub);
    Load(BobPub, b); ASSERT(SSHCrypto.X25519(work, a, b, value, NIL)); Check(Shared);
    INC(b[31], 128); (* The top bit of the received u coordinate is ignored. *)
    ASSERT(SSHCrypto.X25519(work, a, b, value, NIL)); Check(Shared);
    FOR i := 0 TO 31 DO zero[i] := 0 END;
    ASSERT(~SSHCrypto.X25519(work, a, zero, value, NIL)); ASSERT(SSHCrypto.EqualTag(value, zero));
    FOR i := 0 TO 30 DO b[i] := 255 END;
    b[0] := 246; b[31] := 127; (* Non-canonical p + 9 reduces to base point. *)
    ASSERT(SSHCrypto.X25519(work, a, b, value, NIL)); Check(AlicePub)
  END Curves;

BEGIN
  Out.Init(UART.PutCh); Hashes; Curves;
  Out.String("SSHCryptoTest PASS"); Out.Ln; Main.Abort
END SSHCryptoTest.
