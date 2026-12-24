MODULE XmlRpcClientTest;
  IMPORT Main, MainDebug, O := COberon, TCPNet, Out, UART, XmlRpc, C := XmlRpcClient;

  CONST Port = 49160; Host = "127.0.0.1"; Timeout = 5000;
    IntParam = "<param><value><i4>-2147483648</i4></value></param>";
  VAR desc: O.TaskDesc; stack: ARRAY 4096 * O.StackScale OF BYTE;
    endpoint: C.Endpoint; reply: C.Reply; param: ARRAY 128 OF CHAR;

  PROCEDURE Call(path, method, params: ARRAY OF CHAR): INTEGER;
  BEGIN
    ASSERT(C.SetEndpoint(endpoint, Host, Port, path));
    RETURN C.Call(endpoint, method, params, Timeout, reply)
  END Call;

  PROCEDURE Run;
    VAR text: ARRAY 64 OF CHAR; tiny: ARRAY 1 OF CHAR; v, child: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    ASSERT(TCPNet.Init(Timeout) = TCPNet.OK);
    ASSERT(~C.StringParam("x", tiny) & (tiny[0] = 0X), 101);
    ASSERT(~C.SetEndpoint(endpoint, "bad host", Port, "/RPC2"), 102);
    ASSERT(C.Call(endpoint, "demo.echo", "", Timeout, reply) = C.Invalid);
    ASSERT(Call("/RPC2", "bad&method", "") = C.Invalid, 103);
    ASSERT(C.StringParam($C3A17276C3AD7A203C263E0D00$, param), 104);
    ASSERT(Call("/RPC2", "demo.echo", param) = C.OK, 105);
    ASSERT((reply.httpStatus = 200) & (reply.netStatus = TCPNet.OK) & (reply.valueCount = 6), 106);
    ASSERT(reply.values[reply.root].kind = XmlRpc.Struct, 107);
    v := reply.values[reply.root].first;
    ASSERT(C.ReadName(reply, v, text) & (text = "a&b"), 108);
    ASSERT(reply.values[v].kind = XmlRpc.Array, 109);
    child := reply.values[v].first;
    ASSERT((reply.values[child].kind = XmlRpc.Int) & (reply.values[child].integer = -2147483647-1), 110);
    child := reply.values[child].next;
    ASSERT((reply.values[child].kind = XmlRpc.Boolean) & (reply.values[child].integer = 1), 111);
    child := reply.values[child].next;
    ASSERT(C.ReadText(reply, child, text) & (text = $20F09F99823C267261772000$), 112);
    child := reply.values[child].next;
    ASSERT((reply.values[child].kind = XmlRpc.Binary) & C.ReadText(reply, child, text) & (text = "AP8="), 113);
    ASSERT((reply.values[child].next = 0) & ~C.ReadText(reply, v, text) & ~C.ReadName(reply, child, text), 114);
    ASSERT(Call("", "demo.fault", IntParam) = C.Fault, 115);
    ASSERT(reply.faultCode = -2147483647-1, 116);
    ASSERT(C.ReadText(reply, reply.faultString, text) & (text = "failure <&>"), 117);
    ASSERT(Call("/rpc2", "demo.httpError", "") = C.HTTPError, 118);
    ASSERT((reply.httpStatus = 404) & (reply.root = 0) & (reply.faultString = 0), 119);
    ASSERT(Call("/rpc2", "demo.badHTTP", "") = C.BadHTTP, 120);
    ASSERT(Call("/rpc2", "demo.tooLarge", "") = C.TooLarge, 121);
    ASSERT(Call("/rpc2", "demo.badXML", "") = C.BadXML, 122);
    ASSERT((reply.root = 0) & (reply.valueCount = 0), 123);
    ASSERT(Call("/rpc2", "demo.badFault", "") = C.BadXML, 124);
    ASSERT(Call("/rpc2", "demo.short", "") = C.NetworkError, 125);
    ASSERT(reply.netStatus = TCPNet.Closed, 126);
    ASSERT(Call("/rpc2", "demo.chunked", "") = C.BadHTTP, 127);
    ASSERT(Call("/rpc2", "demo.after", "") = C.OK, 128);
    v := reply.root;
    FOR child := 1 TO XmlRpc.MaxDepth-1 DO
      ASSERT(reply.values[v].kind = XmlRpc.Array, 129);
      v := reply.values[v].first
    END;
    ASSERT(C.ReadText(reply, v, text) & (text = "ok"), 130);
    Out.String("XmlRpcClientTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(desc, Run, 0, 0), stack); O.Loop
END XmlRpcClientTest.
