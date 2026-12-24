MODULE RpcEcho;
  IMPORT RPC := HTTPXmlRpc;

  PROCEDURE Echo*;
    VAR result: ARRAY 512 OF CHAR; v: INTEGER; sent: BOOLEAN;
  BEGIN
    IF RPC.active THEN
      sent := FALSE;
      IF RPC.paramCount = 1 THEN
        v := RPC.params[0];
        IF (RPC.values[v].kind = RPC.String) & RPC.ReadText(v, result) THEN
          sent := RPC.RespondString(result)
        END
      END;
      IF ~sent THEN sent := RPC.Fault(-32602, "Expected one string of up to 511 bytes") END
    END
  END Echo;
  PROCEDURE Winner*;
    VAR sent: BOOLEAN;
  BEGIN sent := RPC.Respond("<value><int>2</int></value>")
  END Winner;

  PROCEDURE Inspect*;
    VAR root, node: INTEGER; name, value: ARRAY 32 OF CHAR; sent: BOOLEAN;
  BEGIN
    root := RPC.params[0]; node := RPC.values[root].first;
    ASSERT(RPC.active & (RPC.methodName = "examples.Inspect") & (RPC.paramCount = 5));
    ASSERT(RPC.values[root].kind = RPC.Struct);
    ASSERT(RPC.ReadName(node, name) & (name = "a&b"));
    ASSERT(RPC.values[node].kind = RPC.Array);
    node := RPC.values[node].first;
    ASSERT((RPC.values[node].kind = RPC.Int) & (RPC.values[node].integer = -2147483647-1));
    node := RPC.values[node].next;
    ASSERT((RPC.values[node].kind = RPC.Boolean) & (RPC.values[node].integer = 1));
    node := RPC.values[node].next;
    ASSERT((RPC.values[node].kind = RPC.String) & RPC.ReadText(node, value) & (value = "x<y"));
    ASSERT(RPC.values[node].next = 0);
    node := RPC.Param(1);
    ASSERT((RPC.values[node].kind = RPC.Double) & RPC.ReadText(node, value) & (value = "1.25"));
    node := RPC.Param(2);
    ASSERT((RPC.values[node].kind = RPC.Date) & RPC.ReadText(node, value) & (value = "20240229T01:02:03"));
    node := RPC.Param(3);
    ASSERT((RPC.values[node].kind = RPC.Binary) & RPC.ReadText(node, value) & (value = "AP8="));
    node := RPC.Param(4);
    ASSERT((RPC.values[node].kind = RPC.Array) & (RPC.values[node].first = 0));
    sent := RPC.Respond("<value><array><data><value><boolean>1</boolean></value><value><base64>AP8=</base64></value></data></array></value>")
  END Inspect;

  PROCEDURE Silent*;
  BEGIN
  END Silent;

  PROCEDURE Fail*;
    VAR sent: BOOLEAN;
  BEGIN sent := RPC.Fault(-2147483647-1, "failure <&>")
  END Fail;

END RpcEcho.
