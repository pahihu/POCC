ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
PYTHON ?= python3
.PHONY: test clean
test:
	cp ../../../*.smb ../../../*.rsc .
	$(ORP) Compile SSHInterop.Mod/as > interop-compile.log
	cat interop-compile.log
	! grep -E 'FAILED|error|not found' interop-compile.log
	rm -f SSHInterop.bin
	$(ORL) Link SSHInterop/i > interop-link.log
	! grep 'Link error' interop-link.log
	test -s SSHInterop.bin
	$(PYTHON) interop.py "$(ORTOOL0)" SSHInterop.bin
clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log Oberon.Log
