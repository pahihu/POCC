MODULE OutReals;
  IMPORT Machine, Out, Reals;

  TYPE Buffer = ARRAY Machine.RealTextSize OF CHAR; (*sign, integer digits, point, places, 0X*)

  PROCEDURE Fixed*(x: REAL; digits, width: INTEGER);
    VAR s: Buffer;
  BEGIN Reals.RealToStrF(x, digits, s); Out.Field(s, width, Out.Right)
  END Fixed;

  PROCEDURE Real*(x: REAL; digits, width: INTEGER);
    VAR s: Buffer;
  BEGIN Reals.RealToStrE(x, digits, s); Out.Field(s, width, Out.Right)
  END Real;
END OutReals.
