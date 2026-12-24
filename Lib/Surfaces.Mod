MODULE Surfaces;
  IMPORT Points, RayUtils;

  TYPE
    SurfaceDesc* = RECORD
      color*: REAL;
      intersect: PROCEDURE (VAR s: SurfaceDesc; pt: Points.Point;
                            VAR hit: Points.Point; r: RayUtils.Vector): BOOLEAN;
      normal: PROCEDURE (VAR s: SurfaceDesc; pt: Points.Point; VAR out: RayUtils.Vector)
    END;

  PROCEDURE Init*(VAR s: SurfaceDesc; color: REAL;
                  intersect: PROCEDURE (VAR s: SurfaceDesc; pt: Points.Point;
                                       VAR hit: Points.Point; r: RayUtils.Vector): BOOLEAN;
                  normal: PROCEDURE (VAR s: SurfaceDesc; pt: Points.Point; VAR out: RayUtils.Vector));
  BEGIN s.color := color; s.intersect := intersect; s.normal := normal
  END Init;

  PROCEDURE Intersect*(VAR s: SurfaceDesc; pt: Points.Point;
                       VAR hit: Points.Point; r: RayUtils.Vector): BOOLEAN;
  BEGIN RETURN (s.intersect # NIL) & s.intersect(s, pt, hit, r)
  END Intersect;

  PROCEDURE Normal*(VAR s: SurfaceDesc; pt: Points.Point; VAR out: RayUtils.Vector);
  BEGIN
    IF s.normal # NIL THEN s.normal(s, pt, out) END
  END Normal;
END Surfaces.
