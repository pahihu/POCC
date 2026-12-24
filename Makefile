# Build ORP with `make numcase` in Oberon07-tools/Oberon07 first.
ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
SOURCES = Main.Mod Machine.Mod UART.Mod Out.Mod MainDebug.Mod Timers.Mod \
          Storage.Mod Coroutines.Mod WatchDog.Mod DateTime.Mod COberon.Mod RS232.Mod \
          COut.Mod Channels.Mod ComsTime.Mod

.PHONY: all filesystem run test test-sdcard clean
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

# Production SPI/SDCard driver; unit tests keep their own driver inside tests/.
filesystem: compile.stamp SPI.Mod SDCard.Mod SDDrive.Mod FlatDrive.Mod FlatDir.Mod FlatFiles.Mod
	$(ORP) Compile SPI.Mod/as SDCard.Mod/as SDDrive.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as > filesystem-compile.log
	cat filesystem-compile.log
	! grep -E 'FAILED|error|not found' filesystem-compile.log
	test -s FlatFiles.rsc

test: ComsTime.bin
	$(MAKE) -C tests test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-sdcard: filesystem
	$(MAKE) -C tests/sdcard test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log
	$(MAKE) -C tests clean
	$(MAKE) -C tests/sdcard clean
