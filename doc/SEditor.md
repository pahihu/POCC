# SEditor

SEditor is a modal full-screen editor for the DynamicConsole serial port.
Its command set follows Webb Miller's [s editor](https://github.com/udo-munk/s).

## Build and run

```sh
make dynamic-shell
python3 flatsystem.py put VT100.rsc
python3 flatsystem.py put SEditor.rsc
ORTool0 Execute DynamicConsole.bin/ismu
```

Use an existing mounted Flat v3 image. At the console enter `Edit notes.txt`.
The console loads both objects from SD on the first invocation. A missing text
file starts with an empty buffer and is created when saved. Use the exact Flat
filename, including embedded spaces, without quotes. Files can have names of
up to 19 characters. `Load SEditor` followed by `SEditor.Edit notes.txt` also
works. Build both objects and the console together so their import keys match.

Use an 80×24 VT100-compatible terminal with local echo and line buffering
disabled. ORTool0's `m` flag uses the full 112 KiB BRAM layout for a direct
binary load. DynamicConsole makes a small descriptor heap within that layout.
For 8 MiB simulation use `/islu`. The 112 KiB layout is tight after the editor
loads, so load SEditor first when also using other optional modules.

## Configuring file capacity

The default supports a 4 KiB file using 12 KiB of built-in workspace.
Call `SEditor.Init(VAR workspace: ARRAY OF CHAR): BOOLEAN` before opening a
file to use a caller-owned array. The editor divides it into three equal
regions for text, undo, and yank. The file capacity is
`LEN(workspace) DIV 3` bytes. The editor borrows the array until the next
successful `Init` or `SEditor.UseDefault`. Keep the array alive and reserve it
exclusively for the editor. `Init` returns FALSE if the workspace is too small
for one byte per region or the editor is in use. Switch back to the built-in
workspace with `SEditor.UseDefault` after quitting the editor.

For example, compile this module using the same `SEditor.smb`, put
`EditorBuffers.rsc` on the Flat volume, and run `Load EditorBuffers` before
`Edit notes.txt` on an 8 MiB system.

```oberon
MODULE EditorBuffers;
  IMPORT SEditor;
  VAR workspace: ARRAY 3 * 8192 OF CHAR;
BEGIN
  ASSERT(SEditor.Init(workspace))
END EditorBuffers.
```

## Keys

Start in command mode. Press `i` to insert text, then press Escape to return to
command mode. Type `:w` and Return to save, then `q` to return to the console.

| Keys | Action |
| --- | --- |
| `h j k l`, arrows, `0 $`, Home, End | Move within and between lines |
| `b w`, `f F` then a character, `;` | Move by word, find a character, or repeat the character search |
| `1g`, `42g`, `g` | First, numbered, or last line |
| `H M L`, Return, `-`, Ctrl-D, Ctrl-U, Page Up, Page Down | Move within or scroll the viewport |
| `i a A o O`, Escape | Insert, append, open a line below or above, and leave insert mode |
| `x s r J`, Delete | Delete, substitute, replace, or join |
| `c d y` followed by a motion | Change, delete, or yank a range. Repeat the operator for whole lines, as in `dd` |
| `C D`, `p P` | Change or delete to end of line, or put yanked text after or before the cursor |
| `u .` | Toggle the last undo and repeat the last recorded edit |
| `/text`, `\text`, `n` | Search forward, search backward, or repeat a literal search |
| `m`, apostrophe, backtick | Set a mark, jump to it, or jump to the previous cursor position |
| `*`, `#` | Repeat the last edit at search matches, or reflow lines between cursor and mark. Prefix `#` with the desired width |
| `:e file`, `:r file`, `:R file` | Open a file, or insert another file below or above the current line |
| `:w`, `:w file`, `:w2g file` | Save, write to another file, or write from the current line through the addressed line |
| `q`, `:q!`, `ZZ`, `:wq` | Quit with a discard prompt, discard immediately, or save and exit |
| `?`, Ctrl-L | Show file status or redraw |

A numeric prefix applies to motions and operators. A ranged write accepts
`g j k - H M L`, apostrophe, or backtick as its address, with an optional
count. A write to another file prompts before replacing it and leaves the
current filename in effect.

The editor accepts printable ASCII, tabs, and CR, LF, or CRLF line endings. It preserves existing line
endings and uses the first observed ending for new lines, defaulting to LF.
Searches are literal. The repeat history holds up to 256 keystrokes, and
`*` applies up to 50 edits per invocation.

## VT100 API

`VT100.Mod` uses the configured `Input` and `Out` callbacks. `Move` uses
one-based row and column numbers. `Clear` clears and homes the display.
`EraseLine` erases from the cursor to the right margin. `Reverse`, `Wrap`
and `Bell` set the reverse attribute, control autowrap, and ring the bell.
`ReadKey` returns an ordinary input byte or one of the named key codes. It
recognizes CSI and SS3 cursor sequences and allows 60 ms for continuation
bytes after Escape. The optional Home, End, Delete, and paging keys use
sequences sent by common VT100 emulators.

`make test-seditor` runs the editor through a simulated serial session and
checks the resulting files on disposable SD images.
