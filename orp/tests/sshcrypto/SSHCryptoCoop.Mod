MODULE SSHCryptoCoop;
  IMPORT O := COberon, Main, MainDebug, SSHCrypto, Out, UART, SYSTEM;
  CONST
    (*Deterministic differential vector from OpenSSL 3 pkeyutl -derive.*)
    Scalar = $01641BE3C536C530846A5A29C31730BF641366C54E44E77D716F1E9EB9408122$;
    Peer = $7CC1EB0668949A43F47F70556B0D9AF80CDE0AAE9BC4CAF089E3175157FAFE09$;
    Expected = $B990C1C34D53FB5DEA391B2114428CF8305B17B81779931C4CD1988B0EA20D54$;
  VAR
    tickDesc, runDesc: O.TaskDesc;
    tickStack, runStack: ARRAY 256 OF BYTE;
    work: SSHCrypto.Work;
    a, b, value, answer: SSHCrypto.Bytes32;
    ticks: INTEGER;
  PROCEDURE Tick;
  BEGIN INC(ticks)
  END Tick;
  PROCEDURE Load(data: ARRAY OF CHAR; VAR out: SSHCrypto.Bytes32);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 31 DO out[i] := ORD(data[i]) END
  END Load;
  PROCEDURE Run;
    VAR good: BOOLEAN;
  BEGIN
    Load(Scalar, a); Load(Peer, b); Load(Expected, answer);
    ASSERT(SYSTEM.SIZE(SSHCrypto.Work) = 880);
    ASSERT(SYSTEM.SIZE(SSHCrypto.Hash) = 100);
    good := SSHCrypto.X25519(work, a, b, value, O.Pause);
    ASSERT(good & (ticks > 5));
    ASSERT(SSHCrypto.EqualTag(value, answer));
    Out.String("SSHCryptoCoop PASS"); Out.Ln;
    Out.String("Scheduler ticks "); Out.Int(ticks, 0); Out.Ln;
    Main.Abort
  END Run;
BEGIN
  Out.Init(UART.PutCh); ticks := 0;
  O.InstallHi(O.NewTask(tickDesc, Tick, 2, 0), tickStack); O.InstallLo(O.NewTask(runDesc, Run, 0, 0), runStack); O.Loop
END SSHCryptoCoop.
