MODULE ShellProbe;
  IMPORT Out;
  PROCEDURE Ping*;
  BEGIN Out.String("ShellProbe command PASS"); Out.Ln
  END Ping;
BEGIN Out.String("ShellProbe initialized"); Out.Ln
END ShellProbe.
