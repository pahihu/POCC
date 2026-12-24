### Description

* This package contains the ComsTime benchmark written in Oberon-07 for Niklaus 
Wirth's RISC5 CPU.
* It is a standalone program.
* COberon.Mod contains a coroutine-based round-robin scheduler.

### Compilation
* You can compile the code with the ORP compiler found at [https://github.com/pahihu/Oberon07-tools](https://github.com/pahihu/Oberon07-tools) found in the Oberon07/ directory.
* Make the compiler with 'make numcase'.
* The compiler is written in Oberon-2, the Oberon-2 compiler is at [https://github.com/pahihu/o2c/tree/feature-64bit-port](https://github.com/pahihu/o2c/tree/feature-64bit-port)
* You can execute the ComsTime.bin program with the ORTool0 simulator found in the Oberon07-tools repo's Oberon0/ directory.

### Profiling
* Executing ComsTime.bin with 'ORTool0 Execute ComsTime.bin/ip' produces profiling information.
* Running 'o7prof.sh ComsTime' produces an annotated list which contains which module is at the given address.
* Running 'o7disasm.sh <modulename>' produces the disassembly of the module interleaved with the Oberon-07 source lines and clock cycles computed from the profiling information.
