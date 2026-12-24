# DBF forms over HTTP

Build with `make http-server` and open `http://<device>/dbf/`. The standalone
`HTTPDevice.bin` registers `DBFWeb` automatically. Applications with their own
HTTP task can call `DBFWeb.Register()` and
`HTTPPost.Register(HTTPPost.DefaultBodyLimit)` before starting the listener.

## Publish a table

Put a dBase III DBF file named exactly `pub.tables.dbf` on the FlatDrive volume.
Give it a character field named `NAME` of width 19. Each live catalog record
contains the exact FlatDir filename of a table, including its extension. For
example, a record with `people.DBF` publishes `/dbf/people.DBF`. The catalog
itself, deleted catalog rows, and filenames absent from the catalog are
excluded. Use letters, digits, periods, underscores or hyphens in published
filenames. Preserve case when entering filenames.

The sample fixture in `orp/tests/http/DBFWebFixtures.Mod` creates this catalog and
two sample tables on disposable media. `DBF.Create` normally uses an uppercase
`.DBF` extension. When provisioning the catalog independently, copy that
file to the exact lowercase filename `pub.tables.dbf`.

If the application also serves static files, register
`HTTPServeFiles.Register(DBFWeb.StaticFile)` to block downloads ending in
`.DBF`, `.DBT` and `.IDX`, in any case. All clients that can reach the listener can edit catalog
tables that are writable.

## Browse and edit

The browser shows one live row at a time with Previous, Next and New row
links. The forms use the table's field definitions. Save appends a new row
or updates the selected row. Delete sets its DBF deletion flag, preserving
physical record numbers. Successful POSTs redirect to the table view.

Character, numeric, logical, date and memo fields are supported. Dates use
`YYYYMMDD` and logical inputs accept `T`, `F` or blank. Numeric values are
validated as decimal text, preserving the field's digits without a floating
point conversion. Memos can contain up to 512 ASCII bytes in these forms.
A field the browser cannot represent is left unchanged unless explicitly
included in a valid submission. The HTTP POST limit still applies to the
whole encoded form. Tables with a companion DBFIndex `.IDX` are browsable
and reject edits because the handler has no index key procedure.

The standalone image requires the 112 KiB memory layout. Set the boot stack
to the top of that region. In ORTool0, use the `/m` option for the
DBF web image. The standalone build uses Main's LED trap reporting to save
space.

`make test-http-server` covers the HTTP daemon and DBF forms in ORTool0
using disposable SPI/SD media.
