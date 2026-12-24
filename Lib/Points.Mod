MODULE Points;
  IMPORT RayUtils;

  TYPE Point* = RECORD x*, y*, z*: REAL END;

  PROCEDURE Init*(VAR pt: Point; x, y, z: REAL);
  BEGIN pt.x := x; pt.y := y; pt.z := z
  END Init;

  PROCEDURE Distance*(a, b: Point): REAL;
  BEGIN RETURN RayUtils.Magnitude(a.x - b.x, a.y - b.y, a.z - b.z)
  END Distance;

  PROCEDURE QuasiDistance*(a, b: Point): REAL;
  BEGIN RETURN ABS(a.x - b.x) + ABS(a.y - b.y) + ABS(a.z - b.z)
  END QuasiDistance;
END Points.
