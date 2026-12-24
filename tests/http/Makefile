ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
PYTHON ?= python3

.PHONY: test clean
test:
	cp ../../*.smb ../../*.rsc .
	$(ORP) Compile HTTPInterop.Mod/as > compile.log
	cat compile.log
	! grep -E 'FAILED|error|not found' compile.log
	rm -f HTTPInterop.bin
	$(ORL) Link HTTPInterop/i > link.log
	! grep 'Link error' link.log
	test -s HTTPInterop.bin
	$(PYTHON) interop.py "$(ORTOOL0)" HTTPInterop.bin

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log Oberon.Log
