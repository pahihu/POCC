MODULE OTLPMetricsTest;
  IMPORT M := OTLPMetrics, Out, UART, HostEnvironment;

  VAR samples: ARRAY M.MaxSamples OF M.Sample; start: M.Timestamp;
    info: M.Reply; port, i, n, count, status: INTEGER; text: ARRAY 6 OF CHAR;

BEGIN
  Out.Init(UART.PutCh);
  n := HostEnvironment.Get("METRICS_TEST_PORT", text);
  ASSERT(n > 0);
  port := 0;
  FOR i := 0 TO n-1 DO port := port*10 + ORD(text[i])-ORD("0") END;
  M.Now(start);
  ASSERT(~M.SetInt(samples[0], M.Counter, "invalid", "", -1));
  ASSERT(M.SetInt(samples[0], M.Counter, "pocc_requests", "1", 12));
  M.SetStart(samples[0], start);
  ASSERT(M.SetReal(samples[1], M.Gauge, "pocc_temperature", "Cel", -3.75));
  count := 2; M.AddProcess(samples, count);
  status := M.Send("127.0.0.1", port, 2000, "POCCMetrics", samples, count, info);
  Out.Int(status, 0); Out.Char(" "); Out.Int(info.rejected, 0); Out.Char(" ");
  Out.Int(info.retryAfter, 0); Out.Char(" "); Out.Int(count, 0); Out.Ln
END OTLPMetricsTest.
