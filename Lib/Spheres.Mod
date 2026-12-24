MODULE Spheres;
  IMPORT RayUtils, Points, Surfaces;

  TYPE
    SphereDesc* = RECORD (Surfaces.SurfaceDesc)
      radius: REAL;
      center: Points.Point
    END;

  PROCEDURE Intersect(VAR s: Surfaces.SurfaceDesc; pt: Points.Point;
                      VAR out: Points.Point; r: RayUtils.Vector): BOOLEAN;
    VAR dx, dy, dz, n: REAL;
  BEGIN
    CASE s OF SphereDesc:
      dx := pt.x - s.center.x;
      dy := pt.y - s.center.y;
      dz := pt.z - s.center.z;
      n := RayUtils.MinRoot(RayUtils.Square(r.x) + RayUtils.Square(r.y) + RayUtils.Square(r.z),
                           2.0 * (r.x * dx + r.y * dy + r.z * dz),
                           RayUtils.Square(dx) + RayUtils.Square(dy) + RayUtils.Square(dz)
                           - RayUtils.Square(s.radius));
      IF n >= 0.0 THEN Points.Init(out, pt.x + n * r.x, pt.y + n * r.y, pt.z + n * r.z) END
    ELSE n := -1.0; ASSERT(FALSE)
    END
    RETURN n >= 0.0
  END Intersect;

  PROCEDURE Normal(VAR s: Surfaces.SurfaceDesc; pt: Points.Point; VAR out: RayUtils.Vector);
  BEGIN
    CASE s OF SphereDesc:
      RayUtils.UnitVector(s.center.x - pt.x, s.center.y - pt.y,
                          s.center.z - pt.z, out)
    ELSE ASSERT(FALSE)
    END
  END Normal;

  PROCEDURE Init*(VAR s: SphereDesc; x, y, z, radius, color: REAL);
  BEGIN
    s.radius := radius; Points.Init(s.center, x, y, z);
    Surfaces.Init(s, color, Intersect, Normal)
  END Init;
END Spheres.
