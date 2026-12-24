ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
TESTS = TCPNetTest TCPNetFaultTest TCPNetQueueTest TCPNetListenTest
.PHONY: test clean
test:
	cp ../../../*.smb ../../../*.rsc .
	cp ../../../Lib/TCPNet.Mod .
	mkdir -p results
	$(ORP) Compile TCPUART.Mod/as TCPNet.Mod/as $(addsuffix .Mod/as,$(TESTS)) > results/compile.log
	cat results/compile.log
	! grep -E 'FAILED|error|not found' results/compile.log
	@set -e; for name in $(TESTS); do \
	  rm -f "$$name.bin"; \
	  $(ORL) Link "$$name/i" > "results/$$name-link.log"; \
	  ! grep 'Link error' "results/$$name-link.log"; \
	  test -s "$$name.bin"; \
	  $(ORTOOL0) Execute "$$name.bin/i" > "results/$$name.log"; \
	  cat "results/$$name.log"; \
	  grep "$$name PASS" "results/$$name.log"; \
	  ! grep 'TRAP' "results/$$name.log"; \
	done
clean:
	rm -f TCPNet.Mod *.smb *.rsc *.pos *.bin *.lst *.log Oberon.Log results/*.log

PYTHON ?= python3
.PHONY: test-mqtt
test-mqtt:
	cp ../../../*.smb ../../../*.rsc .
	$(ORP) Compile MQTTInterop.Mod/as > mqtt-compile.log
	cat mqtt-compile.log
	! grep -E 'FAILED|error|not found' mqtt-compile.log
	rm -f MQTTInterop.bin
	$(ORL) Link MQTTInterop/i > mqtt-link.log
	! grep 'Link error' mqtt-link.log
	test -s MQTTInterop.bin
	$(PYTHON) mqtt.py "$(ORTOOL0)"
