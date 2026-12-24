ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0

PASS_TESTS = ArrayChannelTest JSONTest LZ77Test ModulesTest InputSourceTest OutSinkTest SchedulerTest SequenceTest WatchDogTest WatchDogTimeTest DateTimeTest AltReceiveTest AltTimeoutTest AltSkipTest \
             PriorityTest PriorityTimerTest PriorityChannelTest HiChannelTest TimeSliceTest DateTimeEpochTest FlatDriveTest FlatFilesTest FlatFilesRecordTest FlatDirTest FlatDirPrefixTest FlatDirIndexTest DBFTest DBFExportCSVTest DBFExportJSONTest DBFImportCSVTest DBFImportJSONTest DBFInteropTest DBFIndexTest DBFIndexFullTest DBFHooksTest DBFOptionalIndexTest DBFIndexIsolationTest
TRAP_TESTS = WakePreconditionTest AltTimeoutInvalidTest HiAltInvalidTest HiAltReadyInvalidTest DateTimeBufferInvalidTest \
             DateTimeEpochInvalidTest DateTimeRangeInvalidTest RecordChannelTypeTest
TESTS = $(PASS_TESTS) $(TRAP_TESTS)

.PHONY: test clean
test:
	# Keep test symbols, linked programs and logs in this directory.
	cp ../../*.smb ../../*.rsc .
	cp ../../Lib/FlatDriveConfig.Mod ../../Lib/FlatDrive.Mod ../../Lib/FlatDir.Mod ../../Lib/FlatFiles.Mod ../../Lib/DBFTypes.Mod ../../Lib/DBFIndex.Mod ../../Lib/DBF.Mod ../../Lib/DBFText.Mod ../../Lib/DBFExportIO.Mod ../../Lib/DBFExportCSV.Mod ../../Lib/DBFExportJSON.Mod ../../Lib/DBFImportCSV.Mod ../../Lib/DBFImportJSON.Mod ../../Lib/LZ77.Mod .
	mkdir -p results
	$(ORP) Compile SDCard.Mod/as FlatDriveConfig.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as DBFTypes.Mod/as DBF.Mod/as DBFIndex.Mod/as DBFText.Mod/as DBFExportIO.Mod/as DBFExportCSV.Mod/as DBFExportJSON.Mod/as DBFImportCSV.Mod/as DBFImportJSON.Mod/as LZ77.Mod/as TestSupport.Mod/as $(addsuffix .Mod/as,$(filter-out RecordChannelTypeTest,$(TESTS))) RecordChannelTypeTest.Mod/ash > results/compile.log
	cat results/compile.log
	! grep -E 'FAILED|error' results/compile.log
	@set -e; for name in $(TESTS); do \
	  rm -f "$$name.bin"; \
	  $(ORL) Link "$$name/i" > "results/$$name-link.log"; \
	  if grep 'Link error' "results/$$name-link.log"; then exit 1; fi; \
	  test -s "$$name.bin"; \
	done
	# The JSON import fixture uses the board's 112 KiB layout.
	@set -e; for name in $(PASS_TESTS); do \
	  case "$$name" in DBFImportJSONTest) flags=im ;; *) flags=i ;; esac; \
	  $(ORTOOL0) Execute "$$name.bin/$$flags" > "results/$$name.log"; \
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

.PHONY: test-json
test-json:
	cp ../../*.smb ../../*.rsc .
	cp ../../Lib/FlatDriveConfig.Mod ../../Lib/FlatDrive.Mod ../../Lib/FlatDir.Mod ../../Lib/FlatFiles.Mod .
	mkdir -p results
	$(ORP) Compile SDCard.Mod/as FlatDriveConfig.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as JSONTest.Mod/as > results/JSONTest-compile.log
	cat results/JSONTest-compile.log
	! grep -E 'FAILED|error|not found' results/JSONTest-compile.log
	rm -f JSONTest.bin
	$(ORL) Link JSONTest/i > results/JSONTest-link.log
	! grep 'Link error' results/JSONTest-link.log
	test -s JSONTest.bin
	$(ORTOOL0) Execute JSONTest.bin/i > results/JSONTest.log
	grep 'JSONTest PASS' results/JSONTest.log
	! grep 'TRAP' results/JSONTest.log

clean:
	rm -f FlatDriveConfig.Mod FlatDrive.Mod FlatDir.Mod FlatFiles.Mod DBFTypes.Mod DBFIndex.Mod DBF.Mod DBFText.Mod DBFExportIO.Mod DBFExportCSV.Mod DBFExportJSON.Mod DBFImportCSV.Mod DBFImportJSON.Mod LZ77.Mod
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log
	rm -f results/*.log
