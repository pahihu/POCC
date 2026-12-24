ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
PYTHON ?= python3

.PHONY: test clean
test:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) run_tests.py

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log Oberon.Log
	rm -f results/*.log results/media/*.bin results/media/risk.img
