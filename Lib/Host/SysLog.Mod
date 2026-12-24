MODULE SysLog;
  (*Local system log for native ORPC applications.*)
  CONST
    Emergency* = 0; Alert* = 1; Critical* = 2; Error* = 3;
    Warning* = 4; Notice* = 5; Info* = 6; Debug* = 7;
    User* = 1; Local0* = 16; MaxMessage* = 768;

  PROCEDURE Write* ["pocc_syslog_write"](facility, severity: INTEGER; app, message: ARRAY OF CHAR);
END SysLog.
