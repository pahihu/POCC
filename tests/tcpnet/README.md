# TCPNet regression tests

Run `make test-tcpnet` at the package root. The test UART emulates command
responses and binary payloads without touching the simulator's second UART.
It deliberately exposes no scheduler dependency: the real TCPNet service runs
on the real COberon scheduler in the RISC5 simulator.

TCPNetTest covers initialization, text validation, five links, binary receive,
concurrent receive/send, chunking, timeout, remote close, stale handles, AT
errors, overflow and repeated allocation-free operation. TCPNetFaultTest covers
lost replies, reader wake-up on faults, a stopped TX UART, malformed input,
disconnect and externally reset recovery. TCPNetQueueTest saturates the bounded
request pool and verifies that all eight sleeping callers wake on a fault.

Results in results/ are from the supplied numeric-case ORP compiler and ORTool0
with clock interrupts enabled. The FPGA UART and ESP hardware require separate
integration testing.
