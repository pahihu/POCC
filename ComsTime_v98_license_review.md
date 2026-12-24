# ComsTime v98 license review

**Archive reviewed** `ComsTime_pkg_v98_OutAlignment.zip`  
**SHA-256** `f3adffae4cb4a97276efb7d89008a84f80c6a87968c910aad36a87fabab2d5b1`

## Result

The local review found no copyleft-licensed snippets in the sources it could match. The Project Oberon permission notice is missing from the archive, and the simulator patch provenance warrants separate confirmation.

## Coverage

FOSSA’s hosted snippet scan requires an authenticated Enterprise organization with snippet scanning enabled. No configured account or key was available. Snyk Open Source checks dependency licenses and documents its unmanaged-source matching for C/C++. No source or fingerprints were submitted to either service. [FOSSA snippet scanning](https://docs.fossa.com/docs/cli/features/snippet-scanning) · [Snyk CLI coverage](https://docs.snyk.io/developer-tools/snyk-cli/commands)

ScanCode Toolkit 32.5.0 scanned 486 source and documentation files for license text and copyright notices. All scans completed. It reported zero license detections. Its copyright hits were ordinary Oberon calls containing `(c)`. Positive controls identified the GPL, LGPL, and permissive Project Oberon license text. This scan identifies license text and notices present in files. [ScanCode detection method](https://scancode-toolkit.readthedocs.io/en/stable/explanation/scancode-license-detection.html)

The local provenance check compared 435 source, definition, script, Makefile, and patch files, including tests and historical copies, against the Project Oberon 2013 source listing, Oberon07-tools at `8a24cf1662fbeebc54625cdbade5b75c55390815`, and pahihu/o2c at `8c8f1960fa11e2b8c0e41e4631bc1648efae1704`. It looked for contiguous exact runs of at least 32 tokens, ignoring whitespace and Oberon comments. User-supplied Texts and SD driver sources were also consulted for provenance. This comparison can miss rewritten fragments, short snippets, and sources outside the comparison set. It did not decompile packaged binaries.

## Findings

| Evidence in the archive | What the comparison showed |
| --- | --- |
| `Main.Mod:35–39` | Trap decoding matches Project Oberon’s `Kernel.Mod`. [Upstream source](https://people.inf.ethz.ch/wirth/ProjectOberon/Sources/Kernel.Mod.txt) |
| `Math.Mod:17–30` | The square-root implementation contains a 99-token match to Project Oberon’s `Math.Mod`. [Upstream source](https://people.inf.ethz.ch/wirth/ProjectOberon/Sources/Math.Mod.txt) |
| `ModuleInfo.Mod:2–13` | The module descriptor declarations match the Project Oberon layout and related ORL declarations. The match concerns an interface and layout. [Upstream source](https://people.inf.ethz.ch/wirth/ProjectOberon/Sources/Modules.Mod.txt) |
| `Texts.Mod:379–387` | The clock-formatting routine contains an 81-token match to Project Oberon’s `Texts.Mod`. The module identifies itself as an adaptation. [Upstream source](https://people.inf.ethz.ch/wirth/ProjectOberon/Sources/Texts.Mod.txt) |
| `Out.Mod:59–88` and older copies | The active implementation shares a 184-token run with the `Out.Mod` fixtures in Oberon07-tools. Historical copies share longer runs. The match does not establish which copy came first. |
| `simulator/ORTool0-*.patch` and `tests/sdcard/simulator-r7-ocr.patch` | Several hunks contain matching code or context from Oberon07-tools, including ORTool0, TCPNet, TCPSockets, and SDCard. Verify attribution and terms for these upstream files and contributions. The checked revision has no repository-wide license file. [Revision](https://github.com/pahihu/Oberon07-tools/tree/8a24cf1662fbeebc54625cdbade5b75c55390815) |

Project Oberon’s published terms permit modification and redistribution and require retaining its copyright and permission notices. The ComsTime archive has no standalone license or attribution file and no copy of that notice. Add the upstream notice before redistributing those derived sources. [Project Oberon license](https://people.inf.ethz.ch/wirth/ProjectOberon/license.txt)

The `o2c` checkout contains a GPLv2 `COPYING` file. The Oberon07-tools checkout contains an LGPL-2.1-or-later notice on its Windows `dlfcn` sources. The ComsTime archive references the host tooling, and the token comparison found no matches to those `o2c` or `dlfcn` sources. [o2c license file](https://github.com/pahihu/o2c/blob/feature-64bit-port/COPYING)

The attribution review also includes the Project Oberon ancestry of `COberon.Mod` and the supplied SD driver used to adapt `SDCard.Mod`. Their provenance is useful even where the current implementation falls below the exact-match threshold.
