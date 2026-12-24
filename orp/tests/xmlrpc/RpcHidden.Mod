MODULE RpcHidden;
  IMPORT HTTPXmlRpc;

  PROCEDURE Echo*;
    VAR sent: BOOLEAN;
  BEGIN sent := HTTPXmlRpc.RespondString("private")
  END Echo;

END RpcHidden.
