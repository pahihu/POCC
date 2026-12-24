MODULE BootAppExample;
  IMPORT Main, MainDebug, O := COberon, BootSlots, BootUpdate, TCPNet, UART;

  VAR descriptor: O.TaskDesc; stack: ARRAY 4096 * O.StackScale OF BYTE;

  PROCEDURE Run;
    VAR ok: BOOLEAN; status: INTEGER;
  BEGIN
    (*Real applications confirm only after their own startup/self-tests pass.*)
    ok := BootSlots.Confirm();
    UART.PutCh("A"); UART.PutCh("P"); UART.PutCh("P"); UART.PutCh(0AX);
    status := TCPNet.Init(5000);
    IF status = TCPNet.OK THEN BootUpdate.Window(BootUpdate.Port,0,"Application.bin") END;
    Main.Abort
  END Run;

BEGIN O.InstallLo(O.NewTask(descriptor,Run,0,0),stack); O.Loop
END BootAppExample.
