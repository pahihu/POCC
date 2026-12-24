# Build ORP with `make numcase` in Oberon07-tools/Oberon07 first.
ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
SOURCES = Main.Mod Machine.Mod UART.Mod Out.Mod MainDebug.Mod Timers.Mod \
          Storage.Mod Coroutines.Mod WatchDog.Mod COberon.Mod RS232.Mod \
          COut.Mod Channels.Mod ComsTime.Mod

.PHONY: all run test clean
all: ComsTime.bin

compile.stamp: $(SOURCES)
	$(ORP) Compile $(addsuffix /as,$(SOURCES)) > compile.log
	cat compile.log
	! grep -E 'FAILED|error' compile.log
	test -s ComsTime.rsc
	touch $@

ComsTime.bin: compile.stamp
	$(ORL) Link ComsTime/i > link.log
	cat link.log
	! grep -E 'Link error' link.log
	test -s $@

run: ComsTime.bin
	$(ORTOOL0) Execute ComsTime.bin/i

test: ComsTime.bin
	mkdir -p results
	$(ORP) Compile SchedulerTest.Mod/as SequenceTest.Mod/as WakePreconditionTest.Mod/as WatchDogTest.Mod/as AltReceiveTest.Mod/as AltTimeoutTest.Mod/as AltTimeoutInvalidTest.Mod/as > test-compile.log
	cat test-compile.log
	! grep -E 'FAILED|error' test-compile.log
	$(ORL) Link SchedulerTest/i > scheduler-link.log
	$(ORTOOL0) Execute SchedulerTest.bin/i > results/scheduler-test.log
	grep 'SchedulerTest PASS' results/scheduler-test.log
	! grep 'TRAP' results/scheduler-test.log
	$(ORL) Link SequenceTest/i > sequence-link.log
	$(ORTOOL0) Execute SequenceTest.bin/i > results/sequence-test.log
	grep 'SequenceTest PASS' results/sequence-test.log
	! grep 'TRAP' results/sequence-test.log
	$(ORL) Link WakePreconditionTest/i > wake-link.log
	$(ORTOOL0) Execute WakePreconditionTest.bin/i > results/wake-precondition-test.log
	grep 'TRAP #7' results/wake-precondition-test.log

	$(ORL) Link WatchDogTest/i > watchdog-link.log
	$(ORTOOL0) Execute WatchDogTest.bin/i > results/watchdog-test.log
	grep 'WatchDogTest PASS' results/watchdog-test.log
	! grep 'TRAP' results/watchdog-test.log

	$(ORL) Link AltReceiveTest/i > alt-link.log
	$(ORTOOL0) Execute AltReceiveTest.bin/i > results/alt-test.log
	grep 'AltReceiveTest PASS' results/alt-test.log
	! grep 'TRAP' results/alt-test.log

	$(ORL) Link AltTimeoutTest/i > alt-timeout-link.log
	$(ORTOOL0) Execute AltTimeoutTest.bin/i > results/alt-timeout-test.log
	grep 'AltTimeoutTest PASS' results/alt-timeout-test.log
	! grep 'TRAP' results/alt-timeout-test.log
	$(ORL) Link AltTimeoutInvalidTest/i > alt-timeout-invalid-link.log
	$(ORTOOL0) Execute AltTimeoutInvalidTest.bin/i > results/alt-timeout-invalid-test.log
	grep 'TRAP #7' results/alt-timeout-invalid-test.log

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log
