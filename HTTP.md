# HTTP daemon

Build the standalone RISC5 image with `make http-server`. `HTTPDevice.Mod`
listens on TCP port 80 and uses the ESP8266's existing Wi-Fi association unless
`SSID` and `WiFiPassword` are set there. A mounted FlatDrive volume supplies
static files. The daemon handles one request per connection and uses fixed
buffers and a caller-owned coroutine stack.

## Request routing

1. `HTTP.Register(prefix, handler)` registers a parameterless callback. The
   first matching literal prefix wins, including when two prefixes overlap.
   The table holds eight prefixes of up to 63 characters. Registration returns
   `FALSE` for invalid arguments or a full table.
2. If no prefix matches, `/Module/Command` looks up a linked Oberon module and
   a parameterless exported command, using case-sensitive names. Every linked
   command of this form is callable over the listener, including commands in
   infrastructure modules.
3. Otherwise a single path component maps to a flat filename. For example,
   `/index.html` opens `pub.index.html` by exact name. The prefix and filename
   together must fit the FlatDir limit of 19 characters. The daemon returns
   404 for unknown files and does not fall back to an unprefixed file.
   `HTTP.SetFilePrefix` takes a `FilePrefix.Name`; an empty prefix selects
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

## Protocol and limits

- Origin-form HTTP/1.0 GET and HEAD requests with CRLF line endings. One
  response is sent before TCP close.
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
