# ComsTime documentation

Open the [HTML documentation](html/index.html) in a browser after extracting
the package. It works offline and includes the module guides, platform setup
notes, and the exported declarations for each included module variant.
The module filter accepts module names, exported names, and platforms.

The guide sources in this directory are Markdown. The module reference is
generated from the top-level applications and `Lib/` sources. An asterisk in a
declaration marks an export. The module pages identify the source and line of
each declaration.

To regenerate the HTML after editing the guides or Oberon sources, run
`make docs` from the package root with Python 3 and Pandoc installed.

[Project overview](../README.md) · [RISC5 simulator](../orp/simulator/README.md) ·
[Cortex-M](../cortexm/README.md) · [Native host](../host/README.md)
