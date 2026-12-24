ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0

PASS_TESTS = ModulesTest InputSourceTest OutSinkTest SchedulerTest SequenceTest WatchDogTest WatchDogTimeTest DateTimeTest AltReceiveTest AltTimeoutTest AltSkipTest \
             PriorityTest PriorityTimerTest PriorityChannelTest HiChannelTest TimeSliceTest DateTimeEpochTest FlatDriveTest FlatFilesTest FlatFilesRecordTest FlatDirTest FlatDirPrefixTest FlatDirIndexTest DBFTest DBFInteropTest DBFIndexTest DBFIndexFullTest DBFHooksTest DBFOptionalIndexTest DBFIndexIsolationTest
TRAP_TESTS = WakePreconditionTest AltTimeoutInvalidTest HiAltInvalidTest HiAltReadyInvalidTest DateTimeBufferInvalidTest \
             DateTimeEpochInvalidTest DateTimeRangeInvalidTest
TESTS = $(PASS_TESTS) $(TRAP_TESTS)

.PHONY: test clean
test:
	# Keep test symbols, linked programs and logs in this directory.
	cp ../*.smb ../*.rsc .
	cp ../FlatDrive.Mod ../FlatDir.Mod ../FlatFiles.Mod ../DBFTypes.Mod ../DBFIndex.Mod ../DBF.Mod .
	mkdir -p results
	$(ORP) Compile SDDrive.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as DBFTypes.Mod/as DBF.Mod/as DBFIndex.Mod/as TestSupport.Mod/as $(addsuffix .Mod/as,$(TESTS)) > results/compile.log
	cat results/compile.log
	! grep -E 'FAILED|error' results/compile.log
	@set -e; for name in $(TESTS); do \
	  rm -f "$$name.bin"; \
	  $(ORL) Link "$$name/i" > "results/$$name-link.log"; \
	  if grep 'Link error' "results/$$name-link.log"; then exit 1; fi; \
	  test -s "$$name.bin"; \
	done
	@set -e; for name in $(PASS_TESTS); do \
	  $(ORTOOL0) Execute "$$name.bin/i" > "results/$$name.log"; \
	  grep "$$name PASS" "results/$$name.log"; \
	  if grep 'TRAP' "results/$$name.log"; then exit 1; fi; \
	done
	@set -e; for name in $(TRAP_TESTS); do \
	  $(ORTOOL0) Execute "$$name.bin/i" > "results/$$name.log"; \
	  grep 'TRAP #7' "results/$$name.log"; \
	done

	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" python3 check_rs232.py

	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" python3 check_input.py

	python3 check_dbf_memory.py
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" python3 check_dbf_optional.py

clean:
	rm -f FlatDrive.Mod FlatDir.Mod FlatFiles.Mod DBFTypes.Mod DBFIndex.Mod DBF.Mod
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log
	rm -f results/*.log
