MODULE OutReals;
  IMPORT Out, Reals;

  TYPE Buffer = ARRAY 191 OF CHAR; (*sign, 39 integer digits, point, 149 places, 0X*)

  PROCEDURE Fixed*(x: REAL; digits, width: INTEGER);
    VAR s: Buffer;
  BEGIN Reals.RealToStrF(x, digits, s); Out.Field(s, width, Out.Right)
  END Fixed;

  PROCEDURE Real*(x: REAL; digits, width: INTEGER);
    VAR s: Buffer;
  BEGIN Reals.RealToStrE(x, digits, s); Out.Field(s, width, Out.Right)
  END Real;
END OutReals.
