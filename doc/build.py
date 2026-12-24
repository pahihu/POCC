"""Generate offline POCC guides and module reference pages with Pandoc."""
from collections import defaultdict
from dataclasses import dataclass
from html import escape
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import quote, unquote, urlsplit

DOC = Path(__file__).resolve().parent
ROOT = DOC.parent
OUT = DOC / "html"
PLATFORMS = {"RISC5": "RISC5", "CortexM": "Cortex-M", "Host": "Native host"}
TOKEN = re.compile(r'\(\*|"[^"\r\n]*"|\$[\s\da-fA-F]*\$|[A-Za-z_][A-Za-z_0-9]*|[^\s]')
COMMENT = re.compile(r'\(\*|\*\)')
SECTIONS = {"CONST", "TYPE", "VAR", "PROCEDURE", "BEGIN", "END"}
EXTRA_GUIDES = {
    "README.md": "Project",
    "host/README.md": "Host",
    "cortexm/README.md": "CortexM",
    "orp/simulator/README.md": "ORTool0",
    "orp/tests/sdcard/README.md": "SDCard-tests",
    "orp/tests/sdcard/TEST_RESULTS.md": "SDCard-results",
    "orp/tests/tcpnet/README.md": "TCPNet-tests",
}
GUIDE_TITLES = {"DBF-validation": "DBF validation and runtime history"}
MODULE_GUIDES = {
    "OTLPHTTP": "Telemetry", "OTLPJSON": "Telemetry", "OTLPLogs": "Telemetry",
    "OTLPMetrics": "Telemetry", "OTLPPlatform": "Telemetry",
    "SysLogRemote": "Telemetry", "SysLogWire": "Telemetry",
    "ComsTimeRR": "Performance", "COberonRR": "RoundRobin", "COberon": "Priorities", "BootLoad": "BootUpdate", "BootSlots": "BootUpdate",
    "BootUpdate": "BootUpdate", "BootManager": "BootUpdate", "BootSelector": "BootUpdate",
    "DBFTypes": "DBF", "DBFText": "DBF", "DBFExportCSV": "DBF", "DBFExportJSON": "DBF",
    "DBFImportCSV": "DBF", "DBFImportJSON": "DBF", "DBFExportIO": "DBF",
    "FlatDir": "FlatFiles", "FlatDrive": "FlatFiles", "FlatDriveConfig": "FlatFiles",
    "FlatFileRiders": "JSON",
    "JSONParser": "JSON", "Riders": "JSON", "StringRiders": "JSON",
    "HTTPPost": "HTTP", "HTTPServeFiles": "HTTP", "MathConst": "Math",
    "HTTPBody": "HTTPXmlRpc", "XmlRpcDevice": "HTTPXmlRpc", "XmlRpc": "XmlRpcClient",
    "Base64Alphabet": "Base64",
    "MathLib": "Math", "MathLibL": "Math", "Reals": "Project",
    "OutReals": "Project", "RS232": "Out", "ModuleInfo": "Modules",
    "POShell": "Texts", "Shell": "Modules", "Storage": "Modules",
    "ModbusWire": "Modbus", "ModbusTCP": "Modbus", "ModbusSerial": "Modbus",
    "TCPUART": "TCPNet", "TFTPTransfer": "TFTP", "AESCTR": "SSHCrypto",
    "Points": "RayTest", "RayUtils": "RayTest", "Surfaces": "RayTest",
    "Spheres": "RayTest", "Tracer": "RayTest",
    "Calendar": "DateTime", "SSHClientSCP": "SSHClient", "SCPClientDevice": "SSHClient",
}


@dataclass
class Export:
    names: list
    declaration: str
    line: int


@dataclass
class Module:
    name: str
    path: Path
    platform: str
    imports: list
    exports: list


def tokens(source):
    """Keep source offsets while skipping nested Oberon comments."""
    offset = 0
    while match := TOKEN.search(source, offset):
        offset = match.end()
        if match[0] != "(*":
            yield match
            continue
        depth = 1
        for end in COMMENT.finditer(source, offset):
            depth += 1 if end[0] == "(*" else -1
            if depth == 0:
                offset = end.end()
                break
        else:
            raise ValueError("unterminated comment")


def declaration_end(words, first, stop_at_section=False):
    """Ignore semicolons inside formals, structured types, and expressions."""
    grouped = records = 0
    for i in range(first, len(words)):
        word = words[i]
        if grouped == records == 0:
            procedure_type = word == "PROCEDURE" and words[i-1] in ("=", ":", "OF")
            if word == ";" or (stop_at_section and word in SECTIONS and not procedure_type):
                return i
        if word in ("(", "[", "{"):
            grouped += 1
        elif word in (")", "]", "}"):
            grouped -= 1
        elif word == "RECORD":
            records += 1
        elif word == "END":
            records -= 1
    raise ValueError(f"unterminated declaration near {words[first:first+5]}")


def read_module(path):
    source = path.read_text(encoding="utf-8-sig")
    marks = list(tokens(source))
    words = [token[0] for token in marks]
    if words[0] != "MODULE":
        raise ValueError("expected MODULE")
    name = words[2 if words[1] == "*" else 1]
    i = words.index(";") + 1
    imports, exports = [], []
    if words[i] == "IMPORT":
        end = words.index(";", i)
        # In an aliased import, the module name is the final identifier.
        for part in " ".join(words[i+1:end]).split(","):
            imports.append(part.split()[-1])
        i = end + 1

    def add_export(names, first, end, prefix=""):
        start = marks[first].start()
        code = source[start:marks[end-1].end()]
        exports.append(Export(names, prefix + code + ";", source.count("\n", 0, start) + 1))

    section = None
    while words[i] not in {"BEGIN", "END"}:
        word = words[i]
        if word in ("CONST", "TYPE", "VAR"):
            section = word
            i += 1
        elif word == "PROCEDURE":
            end = declaration_end(words, i)
            n = i + (2 if words[i+1] == "*" else 1)
            proc_name = words[n]
            if words[n+1] == "*":
                add_export([proc_name], i, end)
                n += 1
            external = words[n+1] == "[" and words[n+2].startswith('"')
            i = end + 1
            if not external:
                # Procedure bodies, including local procedures, end with END name.
                while words[i:i+3] != ["END", proc_name, ";"]:
                    i += 1
                    if i == len(words):
                        raise ValueError(f"missing END {proc_name};")
                i += 3
        elif section:
            end = declaration_end(words, i, stop_at_section=True)
            if section == "VAR":
                colon = words.index(":", i, end)
                names = [words[n-1] for n in range(i, colon) if words[n] == "*"]
                if names:
                    prefix = "VAR " + ", ".join(n + "*" for n in names)
                    add_export(names, colon, end, prefix)
            elif words[i+1] == "*":
                add_export([word], i, end, section + " ")
            i = end + (words[end] == ";")
        else:
            raise ValueError(f"unexpected declaration token {word}")
    parts = path.relative_to(ROOT).parts
    platform = ("Application" if len(parts) == 1 else
                "Shared library" if len(parts) == 2 else PLATFORMS[parts[1]])
    return Module(name, path, platform, imports, exports)


def relative_url(path, page):
    return quote(Path(os.path.relpath(path, page.parent)).as_posix(), safe="/")


def anchor(url, label):
    return f'<a href="{escape(url, quote=True)}">{escape(label)}</a>'


def pandoc(*args, source=None):
    return subprocess.run(["pandoc", *args], input=source, stdout=subprocess.PIPE,
                          encoding="utf-8", check=True).stdout


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def heading_text(inlines):
    parts = []
    for node in walk(inlines):
        tag = node.get("t")
        if tag == "Str":
            parts.append(node["c"])
        elif tag == "Code":
            parts.append(node["c"][1])
        elif tag in ("Space", "SoftBreak", "LineBreak"):
            parts.append(" ")
    return "".join(parts).strip()


def page_html(page, title, main):
    home = relative_url(OUT / "index.html", page)
    css = relative_url(OUT / "style.css", page)
    script = relative_url(OUT / "search.js", page)
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{escape(title)} · POCC</title>
  <link rel="stylesheet" href="{css}">
  <script defer src="{script}"></script>
</head>
<body>
  <a class="skip" href="#content">Skip to content</a>
  <header><nav aria-label="Documentation">
    {anchor(home, "POCC documentation")}
    {anchor(home + "#guides", "Guides")}
    {anchor(home + "#modules", "Modules")}
  </nav></header>
  <main id="content">{main}</main>
</body>
</html>
"""


def module_page(name):
    return OUT / "modules" / f"{name}.html"


def write(page, title, main):
    page.parent.mkdir(parents=True, exist_ok=True)
    page.write_text(page_html(page, title, main), encoding="utf-8", newline="\n")


def guide(source, page, guide_pages, modules, highlighting):
    tree = json.loads(pandoc("-f", "gfm", "-t", "json", str(source)))
    headings = []
    for node in walk(tree["blocks"]):
        kind = node.get("t")
        if kind == "Header":
            level, attributes, content = node["c"]
            headings.append((level, attributes[0], heading_text(content)))
        if kind in ("Link", "Image"):
            target = node["c"][-1]
            url = urlsplit(target[0])
            if url.scheme or url.netloc or not url.path:
                continue
            path = (source.parent / unquote(url.path)).resolve()
            if not path.exists():
                raise ValueError(f"{source.relative_to(ROOT)} has a broken link to {url.path}")
            target[0] = url._replace(path=relative_url(guide_pages.get(path, path), page)).geturl()

    title = GUIDE_TITLES.get(page.stem, headings[0][2] if headings else source.stem)
    content = pandoc("-f", "json", "-t", "html5", highlighting, source=json.dumps(tree))
    related = [name for name in modules
               if MODULE_GUIDES.get(name, name) == page.stem]
    references = ""
    if related:
        links = ", ".join(anchor(relative_url(module_page(name), page), name) for name in related)
        references = f'<p class="context">Module reference: {links}</p>'
    outline = "".join(f'<li>{anchor("#" + quote(fragment), text)}</li>'
                      for level, fragment, text in headings[1:] if level <= 2)
    toc = (f'<details class="outline"><summary>On this page</summary><ul>{outline}</ul></details>'
           if outline else "")
    write(page, title, f"{references}{toc}<article>{content}</article>")
    return title


def document_module(name, variants, modules, guide_titles):
    page = module_page(name)
    feature = MODULE_GUIDES.get(name, name)
    page_parts = [f"<h1>{escape(name)}</h1>"]
    if feature in guide_titles:
        title, guide_page = guide_titles[feature]
        url = relative_url(guide_page, page)
        if name in ("Reals", "OutReals"):
            title = "REAL formatting"
            url += "#real-formatting"
        page_parts.append(f"<p>Guide: {anchor(url, title)}</p>")
    if len(variants) > 1:
        links = " · ".join(anchor(f"#source-{i}", v.platform) for i, v in enumerate(variants))
        page_parts.append(f'<p class="context">Source variants: {links}</p>')
    for i, module in enumerate(variants):
        source = anchor(relative_url(module.path, page), module.path.relative_to(ROOT).as_posix())
        page_parts.append(f'<section><h2 id="source-{i}">{escape(module.platform)}</h2><p>{source}</p>')
        if module.imports:
            imports = ", ".join(anchor(relative_url(module_page(dep), page), dep)
                                if dep in modules else f"<code>{escape(dep)}</code>"
                                for dep in module.imports)
            page_parts.append(f"<p>Imports: {imports}</p>")
        if module.exports:
            page_parts.append('<dl class="exports">')
            for item in module.exports:
                label = escape(", ".join(item.names))
                fragment = f"{i}-{item.names[0]}"
                code = escape(item.declaration)
                page_parts.append(f'<dt id="{fragment}">{anchor("#" + fragment, label)}'
                                  f'<span class="line">Line {item.line}</span></dt>'
                                  f'<dd><pre><code>{code}</code></pre></dd>')
            page_parts.append('</dl>')
        else:
            page_parts.append("<p>This module exports no declarations.</p>")
        page_parts.append("</section>")
    write(page, name, "\n".join(page_parts))


def index_page(modules, guide_titles):
    page = OUT / "index.html"
    guides = []
    for title, path in sorted(guide_titles.values(), key=lambda item: item[0].casefold()):
        guides.append(f'<li>{anchor(relative_url(path, page), title)}</li>')
    rows = []
    for name, variants in modules.items():
        targets = ", ".join(module.platform for module in variants)
        exports = " ".join(symbol for v in variants for item in v.exports for symbol in item.names)
        link = anchor(relative_url(module_page(name), page), name)
        rows.append(f'<tr data-exports="{escape(exports, quote=True)}"><th scope="row">{link}</th>'
                    f'<td>{escape(targets)}</td></tr>')
    write(page, "Documentation", f"""
<h1>POCC documentation</h1>
<p>Guides and exported Oberon declarations for the RISC5, Cortex-M, and native host package.</p>
<section>
  <h2 id="guides">Guides</h2>
  <ul class="guides">{"".join(guides)}</ul>
</section>
<section>
  <h2 id="modules">Module reference</h2>
  <p>Platform-specific sources are listed alongside the shared implementation where both exist.</p>
  <div id="module-search" hidden>
    <label for="module-query">Filter by module, exported name, or platform</label>
    <input type="search" id="module-query" aria-controls="module-list">
    <p id="module-count" role="status"></p>
  </div>
  <table id="module-list">
    <thead><tr><th scope="col">Module</th><th scope="col">Source variants</th></tr></thead>
    <tbody>{"".join(rows)}</tbody>
  </table>
</section>
""")


def main():
    sources = sorted(ROOT.glob("*.Mod")) + sorted((ROOT / "Lib").rglob("*.Mod"))
    groups = defaultdict(list)
    for path in sources:
        try:
            module = read_module(path)
        except ValueError as exc:
            raise SystemExit(f"{path.relative_to(ROOT)}: {exc}") from exc
        groups[module.name].append(module)
    modules = dict(sorted(groups.items(), key=lambda item: item[0].casefold()))
    guide_pages = {p: OUT / "guides" / (p.stem + ".html")
                   for p in sorted(DOC.glob("*.md")) if p.name != "README.md"}
    guide_pages.update({ROOT / path: OUT / "guides" / (slug + ".html")
                        for path, slug in EXTRA_GUIDES.items()})
    try:
        help_text = pandoc("--help")
        highlighting = ("--syntax-highlighting=none" if "--syntax-highlighting" in help_text
                        else "--no-highlight")
        titles = {page.stem: (guide(source, page, guide_pages, modules, highlighting), page)
                  for source, page in guide_pages.items()}
    except FileNotFoundError:
        sys.exit("Pandoc is required to rebuild the documentation.")
    for name, variants in modules.items():
        document_module(name, variants, modules, titles)
    index_page(modules, titles)
    for asset in ("style.css", "search.js"):
        (OUT / asset).write_bytes((DOC / asset).read_bytes())

    # Remove HTML for modules or guides that were renamed or deleted.
    expected = set(guide_pages.values()) | {module_page(name) for name in modules}
    for directory in ("guides", "modules"):
        for path in (OUT / directory).glob("*.html"):
            if path not in expected:
                path.unlink()
    print(f"Documentation: {len(titles)} guides and {len(modules)} modules ({len(sources)} sources)")
    print(OUT / "index.html")


if __name__ == "__main__":
    main()
