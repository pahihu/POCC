MODULE TelemetryTCPTest;
  IMPORT O := COberon, Main, MainDebug, Out, UART, DateTime, TCPNet,
    OTLPLogs, M := OTLPMetrics, SysLogRemote;

  CONST HTTPPort = 49160; SyslogPort = 49161; Timeout = 10000;
  VAR desc: O.TaskDesc; stack: ARRAY 16384 OF BYTE;
    logs: ARRAY 1 OF OTLPLogs.Record;
    samples: ARRAY 3 OF M.Sample;

  PROCEDURE Run;
    VAR endpoint: OTLPLogs.Endpoint; logReply: OTLPLogs.Reply; metricReply: M.Reply;
      used, count, status: INTEGER; start: M.Timestamp;
  BEGIN
    M.Now(start);
    ASSERT(start = "");
    DateTime.SetEpoch(2090, 1, 1, 0, 0, 0);
    M.Now(start);
    ASSERT(start # "");
    ASSERT(TCPNet.Init(Timeout) = TCPNet.OK);
    OTLPLogs.Capture(logs[0], 4, "embedded log", TRUE);
    ASSERT(OTLPLogs.SetEndpoint(endpoint, "127.0.0.1", HTTPPort, Timeout));
    status := OTLPLogs.Send(endpoint, "TelemetryTest", logs, 0, 1, used, logReply);
    IF status # OTLPLogs.OK THEN
      Out.String("log export status "); Out.Int(status, 0);
      Out.String(" HTTP "); Out.Int(logReply.httpStatus, 0);
      Out.String(" network "); Out.Int(logReply.netStatus, 0); Out.Ln
    END;
    ASSERT(status = OTLPLogs.OK);
    ASSERT(used = 1);
    ASSERT(M.SetInt(samples[0], M.Counter, "requests", "1", 17));
    M.SetStart(samples[0], start);
    ASSERT(M.SetReal(samples[1], M.Gauge, "temperature", "Cel", 0.375));
    ASSERT(M.SetReal(samples[2], M.Gauge, "debt", "1", -3.75));
    count := 3; M.AddProcess(samples, count); ASSERT(count = 3);
    ASSERT(M.Send("127.0.0.1", HTTPPort, Timeout, "TelemetryTest",
      samples, count, metricReply) = M.OK);
    ASSERT(SysLogRemote.Send(SysLogRemote.TCP, "127.0.0.1", SyslogPort, Timeout, 1, 6,
      "Telemetry Test", $6C696E650A656E6400$) = SysLogRemote.OK);
    Out.String("TelemetryTCPTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  Out.Init(UART.PutCh);
  O.InstallLo(O.NewTask(desc, Run, 0, 0), stack); O.Loop
END TelemetryTCPTest.
