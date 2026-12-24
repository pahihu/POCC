MODULE OTLPPlatform;
  (*The Host target supplies native clock, number formatting and process counters.*)
  PROCEDURE Now* ["pocc_host_unix_nanos"](VAR text: ARRAY OF CHAR);
  PROCEDURE FormatInt* ["pocc_metrics_int"](value: INTEGER; VAR text: ARRAY OF CHAR): BOOLEAN;
  PROCEDURE FormatReal* ["pocc_metrics_real"](value: REAL; VAR text: ARRAY OF CHAR): BOOLEAN;
  PROCEDURE Process* ["pocc_metrics_process"](VAR cpu, resident, virtual: ARRAY OF CHAR);
END OTLPPlatform.
