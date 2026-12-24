# XML-RPC client

`XmlRpcClient` sends a synchronous XML-RPC POST through `TCPNet`. Initialize
TCPNet first and call from a COberon task on embedded targets. The client
opens one connection per call and closes it after the response. It uses
caller-owned endpoint and reply records and does not allocate heap storage.

```oberon
VAR endpoint: XmlRpcClient.Endpoint;
    reply: XmlRpcClient.Reply;
    param: ARRAY 128 OF CHAR;
    answer: ARRAY 128 OF CHAR;
    status: INTEGER;

(* Run after TCPNet.Init. An empty path selects /rpc2. *)
IF XmlRpcClient.SetEndpoint(endpoint, "server.example", 80, "") &
    XmlRpcClient.StringParam("Hello <Oberon>", param) THEN
  status := XmlRpcClient.Call(endpoint, "examples.Echo", param, 5000, reply);
  IF (status = XmlRpcClient.OK) & XmlRpcClient.ReadText(reply, reply.root, answer) THEN
    (* The decoded text is in answer. *)
  END
END
```

`SetEndpoint` takes a DNS name or IPv4 address, a port from 1 to 65535,
and an optional case-sensitive path such as `/RPC2`. An empty path selects
`/rpc2`, the path served by [HTTPXmlRpc](HTTPXmlRpc.md). Keep the endpoint
and request strings stable until `Call` returns.

Pass an empty string for a call with zero arguments. For other calls,
pass a sequence of serialized `<param><value>…</value></param>` elements
with a terminating `0X`. Use `StringParam` to build one string parameter
with XML escaping. Supply distinct source and destination arrays.
Use `StringMemberParam(name, value, param)` to build one struct
parameter containing a single string member. Both helpers escape XML
text. Callers serialize other parameter types directly.

`Call` returns `OK` for a value or `Fault` for a valid XML-RPC fault.
Both expose a decoded tree with `reply.root` as the first value.
`reply.values[v].kind` uses the `XmlRpc` constants. Use `first` and
`next` to visit children of an array or struct. Index 0 ends a list.
The `integer` field holds signed 32-bit integers and booleans as 0 or 1.
`ReadText` copies a scalar into a terminated string and `ReadName`
copies a struct member's name. Double and date-time values keep their
lexical form. Base64 data can be passed to `Base64.Decode`.
For a fault, read the numeric `reply.faultCode` and pass
`reply.faultString` to `ReadText` to retrieve the message.
A subsequent call using the same reply record replaces the tree.

For a parameterless getter that returns more data, use
`CallBuffered(endpoint, method, timeout, body, values, info)`.
Supply a caller-owned character array with space for the terminating
`0X` (maximum array length 65,537) and an array of `XmlRpc.Value`
with index zero reserved. The parser supports up to 255 nodes and eight
levels of nesting. `info` is an `XmlRpcClient.ReplyInfo` record with the
same result metadata as `Reply`. Use `XmlRpc.CopyText` on the decoded spans
for names and scalar text. The outgoing envelope remains limited to 2,048 bytes.

| Return value | Condition |
| --- | --- |
| `Invalid` | Invalid endpoint, method name, request text, or timeout |
| `NetworkError` | TCPNet failure, with the result in `reply.netStatus` |
| `HTTPError` | Non-200 response, with the code in `reply.httpStatus` |
| `BadHTTP` | Invalid or unsupported HTTP response framing |
| `TooLarge` | Request envelope exceeds 2,048 bytes, or the declared response exceeds the selected body capacity |
| `BadXML` | Invalid XML-RPC response, type, fault, or tree limit |

The timeout in milliseconds covers connect, send, and receive. Cleanup
has its own one-second close timeout. The client sends plain HTTP/1.0
and accepts HTTP/1.0 or HTTP/1.1 replies with one `Content-Length` header
and an uncompressed body. The header limits are 4,096 bytes total and
512 bytes per line. The shared [XmlRpc](../Lib/XmlRpc.Mod) parser
accepts UTF-8, XML character references, comments, and CDATA. The default
reply tree has room for 48 values. Both calls support eight levels of nesting.

Run `make test-xmlrpc-client XMLRPC_TARGET=host` to test against Python's
XML-RPC implementation. Use `risc5` for ORTool0 or `cortexm` for Thumbulator.
