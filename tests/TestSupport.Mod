MODULE TestSupport;
  IMPORT O := COberon;

  PROCEDURE Yield*;
    (*Regression tests need a definite scheduling boundary rather than a
      LoPri Pause that can now return within its time slice.*)
  BEGIN O.Delay(0)
  END Yield;
END TestSupport.
