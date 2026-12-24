MODULE HostEnvironment;
  PROCEDURE Get* ["pocc_host_getenv"](name: ARRAY OF CHAR; VAR value: ARRAY OF CHAR): INTEGER;
  (*Positive length on success, 0 when unset, -1 for empty or too long.*)
END HostEnvironment.
