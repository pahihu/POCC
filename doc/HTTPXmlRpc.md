# XML-RPC over HTTP

`HTTPXmlRpc` adds the exact POST route `/rpc2`. It accepts fixed-length
UTF-8 XML requests with `Content-Type: text/xml` or `application/xml`.
Other HTTP routes continue to use their existing handlers.

## Register commands

Call `Init` once before starting HTTP, then register each permitted prefix
with `Allow`. On Host and Cortex-M, import each command module in the
application alongside `HTTPXmlRpc` and call `Init(NIL)`. The ORPC build
includes those commands in the linked `ModuleInfo` table. For RISC5
dynamic loading, mount the Flat volume and pass a loader to `Init`.

```oberon
PROCEDURE Load(name: ARRAY OF CHAR; VAR module: Modules.Module);
BEGIN
  Modules.Load(name, module)
END Load;

(* In server startup, after mounting FlatDrive. *)
HTTP.SetCommands(FALSE);
IF HTTPXmlRpc.Init(Load) THEN
  IF HTTPXmlRpc.Allow("examples", "RpcEcho") THEN
    (* Start the HTTP server. *)
  END
END
```

`examples.Echo` searches the modules registered under `examples` in
registration order. Each unresolved candidate is looked up in `ModuleInfo`
first. If it is absent and a loader was supplied, the loader is called.
The first exported parameterless command named `Echo` wins. A resolved
module descriptor is cached and shared by all bindings for that module.
A failed lookup can be retried on a later request. Matching is case-sensitive. Use the same name in
both arguments of `Allow` to expose one module under its own name. Each
`Allow` call returns whether the binding was registered. The endpoint has
room for eight bindings.

`HTTP.SetCommands(FALSE)` disables HTTP's generic `/Module/Command`
lookup. Use it if the server should expose commands only through XML-RPC
or explicit HTTP handlers. Explicitly registered routes and file handlers
are still available. The example server uses this setting.

## Read parameters and respond

The request state is read-only to commands. It is available synchronously
while `HTTPXmlRpc.active` is true and is cleared after the command returns.

- `methodName` is the complete name. `paramCount` is the number of
  parameters, and `params[0..paramCount-1]` gives indices into `values`.
  `Param(index)` returns the same index, or 0 out of range. Use it for
  constant indices in dynamically loaded commands with ORP versions that
  fold imported array offsets into relocation entries.
- `values[i].kind` identifies strings, signed 32-bit integers, booleans,
  doubles, ISO 8601 date-times, Base64, arrays, and structs. The
  `integer` field holds the parsed integer or a boolean as 0 or 1.
- `ReadText(i, dest)` copies a scalar into a caller-provided
  `0X`-terminated string. Double and date-time values retain their lexical
  form. Date-times are passed through without a timezone conversion.
  Base64 text has its XML whitespace removed and can be passed to
  `Base64.Decode`.
- For an array or struct, `first` is the first child index. Follow each
  child's `next` to the next sibling. Index 0 ends the list.
  `ReadName(i, dest)` gives the member name for a struct child.
- For direct access, `start` and `length` are counted UTF-8 byte spans
  into `text`. `nameStart` and `nameLength` serve the same purpose for
  member names. These spans are delimited by their lengths.

Call `RespondString(value)` for an escaped string, `Respond(value)` with
one serialized `<value>…</value>` element for any result type, or
`Fault(code, message)` for an application error. `Respond` expects
well-formed XML already serialized by the command. Each call accepts
UTF-8 input and returns whether the response was started. A request can
produce one response. A command that returns without replying produces
fault −32603. Invalid requests and unresolved commands produce faults
−32700 and −32601 respectively.

The server caps the request body at 2,048 bytes, the parameter list at 16,
the value tree at 48 nodes, and nesting at 8 values. It accepts character references, comments, and CDATA in XML text. DTDs and external entities are excluded.

## Build and test

`make xmlrpc-server` builds `XmlRpcDevice.bin` for RISC5. Compile the
[example command](../orp/tests/xmlrpc/RpcEcho.Mod) against that build and
put the compiled module on the Flat volume:

```sh
ORPRED="$PWD/orp.red" ORP Compile orp/tests/xmlrpc/RpcEcho.Mod/as
python3 flatsystem.py -i risk.img put RpcEcho.rsc
```

The server listens on port 80. Configure the optional network credentials
in `XmlRpcDevice.Mod` for your deployment. On a 112 KiB RISC5 system, boot
with the initial stack at the RAM limit. With ORTool0, use `/ims` for a
directly loaded image and an SD image named `risk.img`. The linked example
uses about 105 KiB, including a 2 KiB server coroutine stack. It reserves
4 KiB separately for the main stack. The remaining space is the dynamic
module arena. Use large-RAM mode for larger command
modules or a larger allowlist.

`make test-xmlrpc-server` drives the endpoint with Python's XML-RPC
encoder and decoder. It places compiled command modules in a disposable
Flat image and verifies their on-demand loading, search order, and
allowlist behavior.

Run `make test-xmlrpc-static XMLRPC_TARGET=host` or set
`XMLRPC_TARGET=cortexm` to exercise statically linked commands with a
`NIL` loader. The Cortex-M test uses Thumbulator's standalone ESP-AT
networking. Use the upstream revision in the
[Cortex-M toolchain guide](../cortexm/README.md#toolchains).

The server shares XML-RPC parsing with [XmlRpcClient](XmlRpcClient.md).
Recompile dynamically loaded command modules against the current server's
symbol files.
