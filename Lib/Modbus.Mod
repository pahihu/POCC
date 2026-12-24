MODULE Modbus;
  IMPORT ModbusWire;

  CONST
    RTU* = 0; ASCII* = 1; TCP = 2;
    AnyUnit* = -1; MaxTCPBody* = 254;
    OK* = 0; IllegalFunction* = 1; IllegalAddress* = 2;
    IllegalValue* = 3; DeviceFailure* = 4; Busy* = 6;
    ReadCoils = 1; ReadDiscrete = 2; ReadHolding = 3; ReadInput = 4;
    WriteCoil = 5; WriteHolding = 6; WriteManyCoils = 15; WriteManyHolding = 16;
    Idle = 0; Receiving = 1; Broken = 2; AfterCR = 3;
    MaxRTU = 256; MaxDecodedASCII = 255; MaxASCII = 513; MaxData = 250;
    ASCIITimeout = 1000000;

  TYPE
    Reader* = PROCEDURE (address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    Writer* = PROCEDURE (address, count: INTEGER; data: ARRAY OF BYTE): INTEGER;
    Sender* = PROCEDURE (frame: ARRAY OF BYTE; length: INTEGER);
    Slave* = RECORD
      send: Sender;
      coils, discrete, holding, inputs: Reader;
      setCoils, setHolding: Writer;
      unit, mode, state, length, high, last, charTime, interChar, interFrame: INTEGER;
      frame: ARRAY MaxASCII OF BYTE;
      data: ARRAY MaxData OF BYTE
    END;

  PROCEDURE Reset(VAR s: Slave);
  BEGIN
    s.send := NIL; s.state := Idle; s.mode := -1;
    s.coils := NIL; s.discrete := NIL; s.holding := NIL; s.inputs := NIL;
    s.setCoils := NIL; s.setHolding := NIL
  END Reset;

  PROCEDURE Init*(VAR s: Slave; unit, mode, baud, bitsPerChar: INTEGER;
                  send: Sender): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    valid := (unit >= 1) & (unit <= 247) & ((mode = RTU) OR (mode = ASCII)) &
             (baud > 0) & (bitsPerChar >= 9) & (bitsPerChar <= 12) &
             ((mode = ASCII) OR (bitsPerChar >= 10)) & (send # NIL);
    Reset(s);
    IF valid THEN
      s.unit := unit; s.mode := mode;
      s.charTime := 1 + (bitsPerChar * 1000000 - 1) DIV baud;
      IF baud > 19200 THEN s.interChar := 750; s.interFrame := 1750
      ELSE
        s.interChar := (bitsPerChar * 1500000) DIV baud;
        s.interFrame := 1 + (bitsPerChar * 3500000 - 1) DIV baud
      END;
      s.send := send
    END
    RETURN valid
  END Init;

  PROCEDURE InitTCP*(VAR s: Slave; unit: INTEGER): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    valid := (unit >= AnyUnit) & (unit <= 255);
    Reset(s);
    IF valid THEN s.unit := unit; s.mode := TCP END
    RETURN valid
  END InitTCP;

  PROCEDURE SetCoils*(VAR s: Slave; read: Reader; write: Writer);
  BEGIN s.coils := read; s.setCoils := write
  END SetCoils;

  PROCEDURE SetDiscreteInputs*(VAR s: Slave; read: Reader);
  BEGIN s.discrete := read
  END SetDiscreteInputs;

  PROCEDURE SetHoldingRegisters*(VAR s: Slave; read: Reader; write: Writer);
  BEGIN s.holding := read; s.setHolding := write
  END SetHoldingRegisters;

  PROCEDURE SetInputRegisters*(VAR s: Slave; read: Reader);
  BEGIN s.inputs := read
  END SetInputRegisters;

  PROCEDURE GetBit*(data: ARRAY OF BYTE; index: INTEGER): BOOLEAN;
  BEGIN RETURN ODD(ASR(data[index DIV 8], index MOD 8))
  END GetBit;

  PROCEDURE PutBit*(VAR data: ARRAY OF BYTE; index: INTEGER; value: BOOLEAN);
    VAR offset, mask, old: INTEGER;
  BEGIN
    offset := index DIV 8; mask := LSL(1, index MOD 8); old := data[offset];
    IF value # GetBit(data, index) THEN
      IF value THEN INC(old, mask) ELSE DEC(old, mask) END;
      data[offset] := old
    END
  END PutBit;

  PROCEDURE GetRegister*(data: ARRAY OF BYTE; index: INTEGER): INTEGER;
    VAR at, high: INTEGER;
  BEGIN at := index * 2; high := data[at]
    RETURN LSL(high, 8) + data[at + 1]
  END GetRegister;

  PROCEDURE PutRegister*(VAR data: ARRAY OF BYTE; index, value: INTEGER);
    VAR at: INTEGER;
  BEGIN
    at := index * 2;
    data[at] := ASR(value, 8) MOD 256; data[at + 1] := value MOD 256
  END PutRegister;

  PROCEDURE Send(VAR s: Slave; length: INTEGER);
  BEGIN
    length := ModbusWire.Encode(s.frame, length, s.mode = RTU);
    s.send(s.frame, length)
  END Send;

  PROCEDURE ReadData(VAR s: Slave; length, fn: INTEGER; VAR status: INTEGER): INTEGER;
    VAR address, count, bytes, limit, i, response: INTEGER;
      read: Reader; bits: BOOLEAN;
  BEGIN
    status := IllegalValue; response := 0;
    IF length = 6 THEN
      address := GetRegister(s.frame, 1); count := GetRegister(s.frame, 2);
      bits := fn <= ReadDiscrete;
      IF bits THEN limit := 2000; bytes := (count + 7) DIV 8
      ELSE limit := 125; bytes := count * 2
      END;
      IF (count >= 1) & (count <= limit) THEN
        IF address + count > 10000H THEN status := IllegalAddress
        ELSE
          CASE fn OF
            ReadCoils: read := s.coils
          | ReadDiscrete: read := s.discrete
          | ReadHolding: read := s.holding
          | ReadInput: read := s.inputs
          END;
          IF read = NIL THEN status := IllegalFunction
          ELSE
            FOR i := 0 TO bytes - 1 DO s.data[i] := 0 END;
            status := read(address, count, s.data);
            IF status = OK THEN
              IF bits & (count MOD 8 # 0) THEN
                s.data[bytes - 1] := s.data[bytes - 1] MOD LSL(1, count MOD 8)
              END;
              s.frame[2] := bytes;
              FOR i := 0 TO bytes - 1 DO s.frame[3 + i] := s.data[i] END;
              response := bytes + 3
            END
          END
        END
      END
    END;
    RETURN response
  END ReadData;

  PROCEDURE WriteData(VAR s: Slave; length, fn: INTEGER): INTEGER;
    VAR address, count, bytes, start, i, value, status: INTEGER; write: Writer;
  BEGIN
    status := IllegalValue;
    IF length >= 6 THEN
      address := GetRegister(s.frame, 1); value := GetRegister(s.frame, 2);
      count := 1; start := 4; bytes := 0;
      CASE fn OF
        WriteCoil:
          write := s.setCoils;
          IF (length = 6) & ((value = 0) OR (value = 0FF00H)) THEN
            s.data[0] := ORD(value # 0); status := OK
          END
      | WriteHolding:
          write := s.setHolding;
          IF length = 6 THEN bytes := 2; status := OK END
      | WriteManyCoils, WriteManyHolding:
          count := value; start := 7;
          IF fn = WriteManyCoils THEN
            write := s.setCoils;
            IF (count >= 1) & (count <= 1968) THEN bytes := (count + 7) DIV 8 END
          ELSE
            write := s.setHolding;
            IF (count >= 1) & (count <= 123) THEN bytes := count * 2 END
          END;
          IF (bytes > 0) & (length = start + bytes) & (s.frame[6] = bytes) THEN status := OK END
      END;
      IF status = OK THEN
        IF address + count > 10000H THEN status := IllegalAddress
        ELSIF write = NIL THEN status := IllegalFunction
        ELSE
          FOR i := 0 TO bytes - 1 DO s.data[i] := s.frame[start + i] END;
          IF (fn = WriteManyCoils) & (count MOD 8 # 0) THEN
            s.data[bytes - 1] := s.data[bytes - 1] MOD LSL(1, count MOD 8)
          END;
          status := write(address, count, s.data)
        END
      END
    END
    RETURN status
  END WriteData;

  PROCEDURE Dispatch(VAR s: Slave; length: INTEGER; broadcast: BOOLEAN): INTEGER;
    VAR fn, status, response: INTEGER;
  BEGIN
    fn := s.frame[1]; response := 0;
    IF fn < 128 THEN
      status := IllegalFunction;
      IF (fn >= ReadCoils) & (fn <= ReadInput) THEN
        IF ~broadcast THEN response := ReadData(s, length, fn, status) END
      ELSIF (fn = WriteCoil) OR (fn = WriteHolding) OR
            (fn = WriteManyCoils) OR (fn = WriteManyHolding) THEN
        status := WriteData(s, length, fn);
        IF status = OK THEN response := 6 END
      END;
      IF broadcast THEN response := 0
      ELSIF status # OK THEN
        IF (status < IllegalFunction) OR ((status > DeviceFailure) & (status # Busy)) THEN
          status := DeviceFailure
        END;
        s.frame[1] := fn + 128; s.frame[2] := status; response := 3
      END
    END
    RETURN response
  END Dispatch;

  PROCEDURE Request(VAR s: Slave; length: INTEGER);
    VAR broadcast: BOOLEAN; response: INTEGER;
  BEGIN
    broadcast := s.frame[0] = 0;
    IF broadcast OR (s.frame[0] = s.unit) THEN
      response := Dispatch(s, length, broadcast);
      IF response > 0 THEN Send(s, response) END
    END
  END Request;

  PROCEDURE ProcessTCP*(VAR s: Slave; VAR data: ARRAY OF BYTE; start, length: INTEGER): INTEGER;
    (*The region starts with the unit byte followed by the PDU. Leave room
      for a full response. Overwrite it only when a response was produced.*)
    VAR i, response: INTEGER;
  BEGIN
    response := 0;
    IF (s.mode = TCP) & (length >= 2) & (length <= MaxTCPBody) &
       (start >= 0) & (start <= LEN(data) - MaxTCPBody) &
       ((s.unit = AnyUnit) OR (data[start] = s.unit)) THEN
      FOR i := 0 TO length - 1 DO s.frame[i] := data[start + i] END;
      response := Dispatch(s, length, FALSE);
      FOR i := 0 TO response - 1 DO data[start + i] := s.frame[i] END
    END
    RETURN response
  END ProcessTCP;

  PROCEDURE FinishRTU(VAR s: Slave);
    VAR valid: BOOLEAN;
  BEGIN
    valid := (s.state = Receiving) & (s.length >= 4);
    s.state := Idle;
    IF valid & (ModbusWire.CRC(s.frame, s.length) = 0) THEN Request(s, s.length - 2) END
  END FinishRTU;

  PROCEDURE FeedRTU(VAR s: Slave; ch: CHAR; now: INTEGER);
    VAR gap: INTEGER;
  BEGIN
    IF s.state # Idle THEN
      gap := now - s.last - s.charTime;
      IF gap >= s.interFrame THEN FinishRTU(s)
      ELSIF gap > s.interChar THEN s.state := Broken
      END
    END;
    IF s.state = Idle THEN s.length := 0; s.state := Receiving END;
    IF s.state = Receiving THEN
      IF s.length < MaxRTU THEN s.frame[s.length] := ORD(ch); INC(s.length)
      ELSE s.state := Broken
      END
    END;
    s.last := now
  END FeedRTU;

  PROCEDURE FeedASCII(VAR s: Slave; ch: CHAR; now: INTEGER);
    VAR digit: INTEGER;
  BEGIN
    IF ch = ":" THEN
      s.state := Receiving; s.length := 0; s.high := -1
    ELSIF (s.state # Idle) & (now - s.last <= ASCIITimeout) THEN
      IF s.state = AfterCR THEN
        s.state := Idle;
        IF (ch = 0AX) & (s.length >= 3) & (ModbusWire.LRC(s.frame, s.length) = 0) THEN
          Request(s, s.length - 1)
        END
      ELSIF (ch = 0DX) & (s.high < 0) THEN s.state := AfterCR
      ELSE
        digit := ModbusWire.Unhex(ch);
        IF (digit < 0) OR (s.length = MaxDecodedASCII) THEN s.state := Idle
        ELSIF s.high < 0 THEN s.high := digit
        ELSE
          s.frame[s.length] := LSL(s.high, 4) + digit; INC(s.length); s.high := -1
        END
      END
    ELSE s.state := Idle
    END;
    s.last := now
  END FeedASCII;

  PROCEDURE Feed*(VAR s: Slave; ch: CHAR; receivedAtUS: INTEGER);
  BEGIN
    IF s.send # NIL THEN
      IF s.mode = RTU THEN FeedRTU(s, ch, receivedAtUS)
      ELSE FeedASCII(s, ch, receivedAtUS)
      END
    END
  END Feed;

  PROCEDURE Poll*(VAR s: Slave; nowUS: INTEGER);
  BEGIN
    IF s.state # Idle THEN
      IF s.mode = RTU THEN
        (*Without RX-start detection a byte may still be arriving after t3.5.*)
        IF nowUS - s.last >= s.interFrame + s.charTime THEN FinishRTU(s) END
      ELSIF nowUS - s.last > ASCIITimeout THEN s.state := Idle
      END
    END
  END Poll;

END Modbus.
