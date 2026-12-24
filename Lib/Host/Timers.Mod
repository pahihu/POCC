MODULE Timers;
  PROCEDURE Time* ["host_time"](): INTEGER;
  PROCEDURE UTime* ["host_utime"](): INTEGER;
  PROCEDURE Sleep ["comstime_host_sleep"](ms: INTEGER);
  PROCEDURE MSecDelay*(ms: INTEGER);
  BEGIN ASSERT(ms >= 0); Sleep(ms)
  END MSecDelay;
  PROCEDURE USecDelay*(us: INTEGER);
    VAR start: INTEGER;
  BEGIN ASSERT(us >= 0); start := UTime(); REPEAT UNTIL UTime() - start >= us
  END USecDelay;
END Timers.
