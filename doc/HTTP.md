# HTTP daemon

Build the standalone RISC5 image with `make http-server`. `HTTPDevice.Mod`
listens on TCP port 80 and uses the ESP8266's existing Wi-Fi association unless
`SSID` and `WiFiPassword` are set there. A mounted FlatDrive volume supplies
static files. The daemon handles one request per connection and uses fixed
buffers and a caller-owned coroutine stack.

## Enable optional handlers

`HTTP.Mod` provides GET and HEAD routing, replies and the upgrade hook.
It imports COberon, TCPNet, Timers and Modules. The application imports and
registers either of the following modules before starting HTTP.

| Feature | Registration | Without registration |
| --- | --- | --- |
| FlatDrive static files | `HTTPServeFiles.Register(NIL)` or pass a filename filter | Unmatched GET and HEAD return 404 |
| POST with temporary FlatDir bodies | `HTTPPost.Register(HTTPPost.DefaultBodyLimit)` | POST returns 501 for a valid request head |
| XML-RPC POST at `/rpc2` | [`HTTPXmlRpc.Init(loader)`](HTTPXmlRpc.md) and `Allow` | No XML-RPC endpoint |

Mount FlatDrive before serving static files, storing POST bodies, or loading RISC5 XML-RPC modules. With both imports omitted, HTTP
links without FlatDir, FlatDrive or SDCard. Other application modules
can independently require those dependencies. Both handlers reuse the core's
512-byte buffer.

An application that owns the request header format can install a
`SetHeadReader` callback. For GET, HEAD and POST the callback consumes the
header block with `HeaderChar` and `EndHeaderLine`, then returns an HTTP
status. Return 200 to continue dispatch with the input positioned at the
body. Existing header processing applies when the callback is NIL.

## Request routing

1. `HTTP.Register(prefix, handler)` registers a parameterless callback. The
   first matching literal prefix wins, including when two prefixes overlap.
   The table holds eight prefixes of up to 63 characters. Registration returns
   `FALSE` for invalid arguments or a full table.
2. If no prefix matches, `/Module/Command` looks up a linked Oberon module and
   a parameterless exported command, using case-sensitive names. Every linked
   command of this form is callable over the listener, including commands in
   infrastructure modules.
3. With `HTTPServeFiles` registered, an unmatched GET or HEAD with a single
   path component maps to a flat filename. For example,
   `/index.html` opens `pub.index.html` by exact name. The prefix and filename
   together must fit the FlatDir limit of 19 characters. The daemon returns
   404 for unknown files and does not fall back to an unprefixed file.
   `HTTPServeFiles.SetFilePrefix` takes a `FilePrefix.Name`; an empty prefix selects
   unprefixed filenames explicitly.

Callbacks and commands can read `HTTP.request.path`,
`HTTP.request.parameters`, `HTTP.request.query` and `HTTP.request.head` while
running. For `/Demo/Show;mode=brief?who=Ada+Lovelace`, the path is
`/Demo/Show`, the parameters are `mode=brief`, and the query is
`who=Ada+Lovelace`. Path escapes are decoded before routing. Parameters and
query are kept in their raw form. `HTTP.Query("who", value)` retrieves the
first matching decoded query value as `Ada Lovelace` and returns `FALSE` for
a missing key or an output buffer that is too small.

`HTTP.Reply(body)` sends a plain-text response with status 200 from a handler.
A handler that returns without replying produces an empty 200. For HEAD, the
same handler runs and only the headers are sent.

## POST bodies

POST uses the same prefix and linked-command handlers. A POST with no matching
handler returns 404. Set the maximum body size in bytes with
`HTTPPost.SetBodyLimit(limit)`. The default is 12,288 bytes. Zero permits empty
bodies only. Negative settings are ignored.

A POST must have one decimal `Content-Length` header. Missing length returns
411, a body exceeding the configured limit returns 413, and malformed or
duplicate lengths and transfer encodings return 400. The daemon allows five
seconds to receive the body after its headers. A short body returns 400 while
the connection can still carry the response. The body must be US-ASCII.
Non-ASCII bytes return 415. FlatDrive must be mounted and have space for the
upload.

The daemon streams the body into a temporary FlatDir file, including for an
empty POST. During the handler, `HTTP.request.post` is true,
`HTTPPost.contentLength` is the byte count, and `HTTPPost.bodyFile`
is the exact filename. Open it with
`FlatDir.OpenExact(f, HTTPPost.bodyFile)` and close it before returning.
Copy the data during the handler if it must outlive the request. The daemon
deletes the temporary file after the handler returns and also cleans up
incomplete uploads.

## Protocol and limits

- Origin-form GET, HEAD and opt-in POST requests with HTTP/1.0 or HTTP/1.1
  start lines and CRLF line endings. The server sends an HTTP/1.0 response and closes TCP.
- Request targets have a 2,048-byte limit, including the query delimiter.
  The query itself has a 1,024-byte limit. Both limits apply before decoding.
  Overlong targets get 414.
- Requests and decoded URL text use US-ASCII. Invalid escapes and escaped path
  separators get 400. Static files are checked for US-ASCII before sending
  headers and streamed in bounded chunks. A non-ASCII file gets 415. HTML
  files are served as `text/html`; other files use `text/plain`.
- Request headers have a 4,096-byte limit and the entire request head has a
  five-second read deadline. Unsupported methods get 501.

Applications can call `HTTP.Run(port)` from a task after `TCPNet.Init` and
optional `TCPNet.Join`. `HTTP.Serve(connection)` handles one already accepted
connection; its caller closes the connection.

`make test-http-server` runs the HTTP wire-level tests through ORTool0's
outbound TCP emulator with disposable SPI/SD media. `make test-tcpnet` covers
inbound AT listening, including data arriving before the buffered accept.

The standalone device registers both optional handlers and serves
[DBF forms](DBFWeb.md) under `/dbf/`. Its static-file filter is
`DBFWeb.StaticFile`.
Handlers can use `HTTP.BeginHTML(status)` and `HTTP.WriteHTML(text)` to stream
US-ASCII HTML. They must escape untrusted text for its HTML context.
`HTTP.Redirect(path)` sends a 303 to a local path.

## Linked image sizes

Measured with ORP and ORL from Oberon07-tools commit `8a24cf1`, using `/as`
and `Link /i`. Sizes are bytes in the linked `.bin` files. The middle two
WebSocket variants were built with only the indicated registration and a
FlatDrive mount added to `WebSocketDevice.Mod`.

| Image | HTTP file and POST handlers | Bytes | Change from v67 |
| --- | --- | ---: | ---: |
| WebSocketDevice | Neither | 64,300 | −23,660 |
| WebSocketDevice | Files only | 85,972 | −1,988 |
| WebSocketDevice | POST only | 86,800 | −1,160 |
| WebSocketDevice | Both | 88,800 | +840 |
| HTTPDevice with DBF forms | Both | 114,224 | +820 |

The v67 sizes were 87,960 bytes for WebSocketDevice and 113,404 bytes for
HTTPDevice. HTTPDevice remains within the 114,688-byte build limit. The ORTool0
HTTP, DBF and WebSocket integration tests passed with 34, 18 and 15 exchanges,
respectively. The WebSocket test runs without an SD image and covers an
unmatched file request and POST with both handlers omitted.


## BRAM build

The standalone `HTTPDevice.bin` is 113,696 bytes with numeric-case ORP and
ORL from Oberon07-tools `8b4e0be`, leaving 992 bytes below the 112 KiB
limit for the main stack and startup. The 1,536-byte HTTP coroutine stack
is included in the image.

| Linked change | Size reduction |
| --- | ---: |
| TCPNet command storage, net of 184 extra code bytes | 1,764 bytes |
| Scalar leaf routines in HTTP, HTTPPost, DBF and DBFWeb | 236 bytes |
| Total | 2,000 bytes |

The largest static allocations in this image are HTTP (8,540 bytes),
DBFWeb (7,700), FlatDrive (4,180), and TCPNet (3,740 after the change).
The HTTP receive ring and request limits, DBF limits, and four sector
buffers retain their capacities. ORTool0 can run the standalone image
with `HTTPDevice.bin/ism` to place its initial stack at the 112 KiB RAM
limit. Use an unprivileged listener port when the host restricts port 80.
