MODULE RpcFirst;
  IMPORT RPC := HTTPXmlRpc;

  PROCEDURE Winner*;
    VAR sent: BOOLEAN;
  BEGIN sent := RPC.Respond("<value><int>1</int></value>")
  END Winner;

END RpcFirst.
