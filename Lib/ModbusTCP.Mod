MODULE ModbusTCP;
  IMPORT Modbus, TCPNet, Timers;

  CONST Port* = 502; Header = 6; FrameSize = Header + Modbus.MaxTCPBody;
  VAR listenerRing: ARRAY 1024 OF BYTE;

  PROCEDURE ReadExact*(c: TCPNet.Connection; VAR frame: ARRAY OF BYTE;
                      at, length, deadline: INTEGER): INTEGER;
    VAR part: ARRAY 64 OF BYTE; wait, wanted, count, i, status: INTEGER;
  BEGIN
    status := TCPNet.OK;
    WHILE (length > 0) & (status = TCPNet.OK) DO
      wait := deadline - Timers.Time();
      IF wait <= 0 THEN status := TCPNet.Timeout
      ELSE
        wanted := length; IF wanted > LEN(part) THEN wanted := LEN(part) END;
        status := TCPNet.Receive(c, part, wanted, wait, count);
        IF status = TCPNet.OK THEN
          FOR i := 0 TO count - 1 DO frame[at + i] := part[i] END;
          INC(at, count); DEC(length, count)
        END
      END
    END
    RETURN status
  END ReadExact;

  PROCEDURE Serve*(VAR slave: Modbus.Slave; c: TCPNet.Connection; timeout: INTEGER): INTEGER;
    (*Serve sequential requests on one connection. The caller closes it.*)
    VAR frame: ARRAY FrameSize OF BYTE;
      status, deadline, length, response, sent: INTEGER;
  BEGIN
    status := TCPNet.Invalid;
    IF timeout > 0 THEN
      status := TCPNet.OK;
      WHILE status = TCPNet.OK DO
        deadline := Timers.Time() + timeout;
        status := ReadExact(c, frame, 0, Header, deadline);
        IF status = TCPNet.OK THEN
          length := Modbus.GetRegister(frame, 2);
          IF (Modbus.GetRegister(frame, 1) # 0) OR
             (length < 2) OR (length > Modbus.MaxTCPBody) THEN status := TCPNet.Protocol
          ELSE
            status := ReadExact(c, frame, Header, length, deadline);
            IF status = TCPNet.OK THEN
              response := Modbus.ProcessTCP(slave, frame, Header, length);
              IF response > 0 THEN
                Modbus.PutRegister(frame, 2, response);
                status := TCPNet.Send(c, frame, Header + response, timeout, sent)
              END
            END
          END
        END
      END
    END
    RETURN status
  END Serve;

  PROCEDURE Run*(VAR slave: Modbus.Slave; port, timeout: INTEGER): INTEGER;
    (*Call from a task after TCPNet.Init and optional TCPNet.Join.*)
    VAR c: TCPNet.Connection; status, session: INTEGER;
  BEGIN
    status := TCPNet.ListenBuffered(port, timeout, listenerRing);
    WHILE status = TCPNet.OK DO
      status := TCPNet.Accept(0, c);
      IF status = TCPNet.OK THEN
        session := Serve(slave, c, timeout);
        status := TCPNet.Close(c, timeout);
        IF status = TCPNet.Invalid THEN status := TCPNet.Status() END;
        IF (status = TCPNet.OK) & ((session = TCPNet.Invalid) OR (session = TCPNet.Busy)) THEN
          status := session
        END
      END
    END
    RETURN status
  END Run;

END ModbusTCP.
