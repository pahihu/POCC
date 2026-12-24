MODULE OTLPMetrics;
  (*A bounded snapshot of counters and gauges for the hosted OTLP/HTTP exporter.*)
  IMPORT O := OTLPJSON;

  CONST DefaultPort* = O.DefaultPort; MaxSamples* = 16;
    Counter* = 1; Gauge* = 2;
    OK* = O.OK; Partial* = O.Partial; Retry* = O.Retry; Rejected* = O.Rejected;
    Invalid* = O.Invalid; BadResponse* = O.BadResponse;

  TYPE
    Timestamp* = O.Timestamp;
    Reply* = O.Reply;
    Sample* = RECORD
      kind: INTEGER; integral: BOOLEAN;
      name: ARRAY 64 OF CHAR;
      unit: ARRAY 16 OF CHAR;
      number: ARRAY 32 OF CHAR;
      start: Timestamp
    END;

  PROCEDURE NativeInt ["pocc_metrics_int"](value: INTEGER; VAR text: ARRAY OF CHAR): BOOLEAN;
  PROCEDURE NativeReal ["pocc_metrics_real"](value: REAL; VAR text: ARRAY OF CHAR): BOOLEAN;
  PROCEDURE NativeProcess ["pocc_metrics_process"](VAR cpu, resident, virtual: ARRAY OF CHAR);

  PROCEDURE Now*(VAR time: Timestamp);
  BEGIN O.Now(time)
  END Now;

  PROCEDURE Copy(source: ARRAY OF CHAR; VAR destination: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(destination)-1) & (source[i] # 0X) DO
      destination[i] := source[i]; INC(i)
    END;
    destination[i] := 0X
    RETURN source[i] = 0X
  END Copy;

  PROCEDURE Define(VAR item: Sample; kind: INTEGER; name, unit: ARRAY OF CHAR; integral: BOOLEAN): BOOLEAN;
  BEGIN
    item.kind := 0; item.start[0] := 0X; item.integral := integral
    RETURN ((kind = Counter) OR (kind = Gauge)) & (name[0] # 0X) &
      Copy(name, item.name) & Copy(unit, item.unit)
  END Define;

  PROCEDURE SetInt*(VAR item: Sample; kind: INTEGER; name, unit: ARRAY OF CHAR; value: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := Define(item, kind, name, unit, TRUE) & ((kind # Counter) OR (value >= 0)) &
      NativeInt(value, item.number);
    IF ok THEN item.kind := kind END
    RETURN ok
  END SetInt;

  PROCEDURE SetReal*(VAR item: Sample; kind: INTEGER; name, unit: ARRAY OF CHAR; value: REAL): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := Define(item, kind, name, unit, FALSE) & ((kind # Counter) OR (value >= 0.0)) &
      NativeReal(value, item.number);
    IF ok THEN item.kind := kind END
    RETURN ok
  END SetReal;

  PROCEDURE SetStart*(VAR item: Sample; time: Timestamp);
    (*Use the same start timestamp for every point in a cumulative series.*)
  BEGIN ASSERT(item.kind = Counter); item.start := time
  END SetStart;

  PROCEDURE ProcessSample(VAR items: ARRAY OF Sample; VAR count: INTEGER; kind: INTEGER;
      name, unit, number: ARRAY OF CHAR; integral: BOOLEAN);
  BEGIN
    IF (count < LEN(items)) & (count < MaxSamples) & (number[0] # 0X) THEN
      IF Define(items[count], kind, name, unit, integral) & Copy(number, items[count].number) THEN
        items[count].kind := kind; INC(count)
      END
    END
  END ProcessSample;

  PROCEDURE AddProcess*(VAR items: ARRAY OF Sample; VAR count: INTEGER);
    VAR cpu, resident, virtual: ARRAY 32 OF CHAR;
  BEGIN
    ASSERT((count >= 0) & (count <= LEN(items)) & (count <= MaxSamples));
    NativeProcess(cpu, resident, virtual);
    ProcessSample(items, count, Counter, "process_cpu_seconds", "s", cpu, FALSE);
    ProcessSample(items, count, Gauge, "process_resident_memory_bytes", "By", resident, TRUE);
    ProcessSample(items, count, Gauge, "process_virtual_memory_bytes", "By", virtual, TRUE)
  END AddProcess;

  PROCEDURE Metric(VAR payload: O.Payload; VAR n: INTEGER; item: Sample; time: Timestamp);
  BEGIN
    O.Put(payload, n, "{"); O.Key(payload, n, "name"); O.Quoted(payload, n, item.name);
    IF item.unit[0] # 0X THEN
      O.Put(payload, n, ","); O.Key(payload, n, "unit"); O.Quoted(payload, n, item.unit)
    END;
    O.Put(payload, n, ",");
    IF item.kind = Counter THEN
      O.Key(payload, n, "sum"); O.Put(payload, n, "{");
      O.Key(payload, n, "aggregationTemporality"); O.Text(payload, n, "2,");
      O.Key(payload, n, "isMonotonic"); O.Text(payload, n, "true,")
    ELSE O.Key(payload, n, "gauge"); O.Put(payload, n, "{")
    END;
    O.Key(payload, n, "dataPoints"); O.Text(payload, n, "[{");
    IF item.start[0] # 0X THEN
      O.Key(payload, n, "startTimeUnixNano"); O.Quoted(payload, n, item.start); O.Put(payload, n, ",")
    END;
    O.Key(payload, n, "timeUnixNano"); O.Quoted(payload, n, time); O.Put(payload, n, ",");
    IF item.integral THEN O.Key(payload, n, "asInt"); O.Quoted(payload, n, item.number)
    ELSE O.Key(payload, n, "asDouble"); O.Text(payload, n, item.number)
    END;
    O.Text(payload, n, "}]}}")
  END Metric;

  PROCEDURE Valid(VAR items: ARRAY OF Sample; count: INTEGER): BOOLEAN;
    VAR i, j: INTEGER; ok: BOOLEAN;
  BEGIN
    i := 0; ok := TRUE;
    WHILE ok & (i < count) DO
      ok := items[i].kind # 0; j := 0;
      WHILE ok & (j < i) DO ok := items[j].name # items[i].name; INC(j) END;
      INC(i)
    END
    RETURN ok
  END Valid;

  PROCEDURE Send*(host: ARRAY OF CHAR; port, timeout: INTEGER; service: ARRAY OF CHAR;
      VAR items: ARRAY OF Sample; count: INTEGER; VAR info: Reply): INTEGER;
    VAR payload: O.Payload; time: Timestamp; i, n, result: INTEGER;
  BEGIN
    CLEAR(info); result := Invalid;
    IF O.ValidHost(host) & (port > 0) & (port <= 65535) & (timeout > 0) &
        (count > 0) & (count <= LEN(items)) & (count <= MaxSamples) & Valid(items, count) THEN
      Now(time);
      IF time[0] # 0X THEN
        O.Envelope(payload, n, "resourceMetrics", "scopeMetrics", "metrics", service);
        FOR i := 0 TO count-1 DO
          IF i > 0 THEN O.Put(payload, n, ",") END;
          Metric(payload, n, items[i], time)
        END;
        O.Finish(payload, n);
        IF n > 0 THEN
          result := O.Exchange(host, port, timeout, "/v1/metrics", "partialSuccess.rejectedDataPoints",
            payload, n, info)
        END
      END
    END
    RETURN result
  END Send;
END OTLPMetrics.
