ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
PYTHON ?= python3

.PHONY: test clean
test:
	cp ../../../*.smb ../../../*.rsc .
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

.PHONY: test-dbf
test-dbf:
	cp ../../../*.smb ../../../*.rsc .
	$(ORP) Compile DBFWebFixtures.Mod/as DBFWebInterop.Mod/as > dbf-compile.log
	cat dbf-compile.log
	! grep -E 'FAILED|error|not found' dbf-compile.log
	rm -f DBFWebFixtures.bin DBFWebInterop.bin
	$(ORL) Link DBFWebFixtures/i > dbf-fixtures-link.log
	$(ORL) Link DBFWebInterop/i > dbf-web-link.log
	! grep 'Link error' dbf-fixtures-link.log dbf-web-link.log
	test -s DBFWebFixtures.bin
	test -s DBFWebInterop.bin
	test "$$(wc -c < DBFWebInterop.bin)" -le $$((112 * 1024))
	$(PYTHON) dbf_web.py "$(ORTOOL0)"

.PHONY: test-websocket
test-websocket:
	cp ../../../*.smb ../../../*.rsc .
	$(ORP) Compile WebSocketInterop.Mod/as > websocket-compile.log
	cat websocket-compile.log
	! grep -E 'FAILED|error|not found' websocket-compile.log
	rm -f WebSocketInterop.bin
	$(ORL) Link WebSocketInterop/i > websocket-link.log
	! grep 'Link error' websocket-link.log
	test -s WebSocketInterop.bin
	$(PYTHON) websocket.py "$(ORTOOL0)"
