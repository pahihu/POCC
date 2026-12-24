# Build ORP with `make numcase` in Oberon07-tools/Oberon07 first.
ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
SOURCES = Modules.Mod Main.Mod Machine.Mod UART.Mod Timers.Mod Storage.Mod Coroutines.Mod \
          WatchDog.Mod COberon.Mod RS232.Mod Out.Mod Input.Mod Shell.Mod MainDebug.Mod DateTime.Mod \
          Channels.Mod ComsTime.Mod

.PHONY: all shell filesystem dbf-index run test test-sdcard network test-tcpnet ssh-crypto test-ssh-crypto clean
all: ComsTime.bin

shell: ShellConsole.bin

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

ShellConsole.bin: compile.stamp ShellConsole.Mod
	$(ORP) Compile ShellConsole.Mod/as > shell-compile.log
	cat shell-compile.log
	! grep -E 'FAILED|error|not found' shell-compile.log
	test -s ShellConsole.rsc
	$(ORL) Link ShellConsole/i > shell-link.log
	cat shell-link.log
	! grep -E 'Link error' shell-link.log
	test -s $@

run: ComsTime.bin
	$(ORTOOL0) Execute ComsTime.bin/i

# Production SPI/SDCard driver; unit tests keep their own driver inside tests/.
filesystem: compile.stamp SDCard.Mod SDDrive.Mod FlatDrive.Mod FlatDir.Mod FlatFiles.Mod DBFTypes.Mod DBF.Mod
	$(ORP) Compile SDCard.Mod/as SDDrive.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as DBFTypes.Mod/as DBF.Mod/as > filesystem-compile.log
	cat filesystem-compile.log
	! grep -E 'FAILED|error|not found' filesystem-compile.log
	test -s FlatFiles.rsc
	test -s DBF.rsc

# Optional index layer; DBF itself does not import or link it.
dbf-index: filesystem DBFIndex.Mod
	$(ORP) Compile DBFIndex.Mod/as > dbf-index-compile.log
	cat dbf-index-compile.log
	! grep -E 'FAILED|error|not found' dbf-index-compile.log
	test -s DBFIndex.rsc

network: compile.stamp TCPUART.Mod TCPNet.Mod TCPNetExample.Mod
	$(ORP) Compile TCPUART.Mod/as TCPNet.Mod/as TCPNetExample.Mod/as > network-compile.log
	cat network-compile.log
	! grep -E 'FAILED|error|not found' network-compile.log
	test -s TCPNet.rsc

test-tcpnet: network
	$(MAKE) -C tests/tcpnet test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

ssh-crypto: compile.stamp SSHCrypto.Mod
	$(ORP) Compile SSHCrypto.Mod/as > ssh-crypto-compile.log
	cat ssh-crypto-compile.log
	! grep -E 'FAILED|error|not found' ssh-crypto-compile.log
	test -s SSHCrypto.rsc

test-ssh-crypto: ssh-crypto
	$(MAKE) -C tests/sshcrypto test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test: ComsTime.bin
	$(MAKE) -C tests test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-sdcard: dbf-index
	$(MAKE) -C tests/sdcard test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log
	$(MAKE) -C tests clean
	$(MAKE) -C tests/sdcard clean
	$(MAKE) -C tests/tcpnet clean
	$(MAKE) -C tests/sshcrypto clean
