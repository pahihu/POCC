# Build ORP with `make numcase` in Oberon07-tools/Oberon07 first.
ORP ?= ORP
ORL ?= ORL
ORX ?= ORX
ORTOOL0 ?= ORTool0
PYTHON ?= python3
SOURCES = Main.Mod Machine.Mod UART.Mod Timers.Mod Storage.Mod Coroutines.Mod FilePrefix.Mod \
          WatchDog.Mod COberon.Mod RS232.Mod Out.Mod Reals.Mod OutReals.Mod Input.Mod MainDebug.Mod DateTime.Mod \
          SPI.Mod RTC.Mod SDCard.Mod FlatDrive.Mod FlatDir.Mod Riders.Mod StringRiders.Mod FlatFiles.Mod FlatFileRiders.Mod Files.Mod Texts.Mod ModuleInfo.Mod Modules.Mod Shell.Mod POShell.Mod \
          Math.Mod UTF8.Mod JSONParser.Mod JSON.Mod

.PHONY: all prom shell filesystem dbf-index run test test-sdcard test-flat-host network test-tcpnet ssh-crypto test-ssh-crypto ssh-server test-ssh-server http-core http-server test-http-server websocket-server test-websocket-server mqtt-client test-mqtt-client clean
.PHONY: modbus-slave test-modbus udpnet test-udpnet
.PHONY: modbus-tcp-slave test-modbus-tcp
.PHONY: modbus-master test-modbus-master
.PHONY: modbus-relay test-modbus-relay
all: ComsTime.bin

prom: prom.mem

prom.mem: BootLoad.Mod
	$(ORP) Compile BootLoad.Mod/as > boot-compile.log
	cat boot-compile.log
	! grep -E 'FAILED|error|not found' boot-compile.log
	rm -f prom.words
	$(ORX) WriteFile BootLoad.rsc 1 prom.words
	# With quanta=1, ORX appends one zero word. Count the actual code words.
	test -s prom.words
	test "$$(wc -l < prom.words)" -le 513
	awk 'NR <= 512 { print } END { for (n = NR; n < 512; n++) print "00000000" }' prom.words > $@
	rm -f prom.words

shell: ShellConsole.bin

# ORP keeps /h enabled for the rest of a Compile command.
compile.stamp: $(SOURCES) Channels.Mod ComsTime.Mod Makefile
	$(ORP) Compile $(addsuffix /as,$(SOURCES)) > compile.log
	$(ORP) Compile Channels.Mod/ash >> compile.log
	$(ORP) Compile ComsTime.Mod/as >> compile.log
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

.PHONY: poshell
poshell: POShellConsole.bin

POShellConsole.bin: compile.stamp POShellConsole.Mod
	$(ORP) Compile POShellConsole.Mod/as > poshell-compile.log
	cat poshell-compile.log
	! grep -E 'FAILED|error|not found' poshell-compile.log
	$(ORL) Link POShellConsole/i > poshell-link.log
	cat poshell-link.log
	! grep -E 'Link error' poshell-link.log
	test -s $@

.PHONY: dynamic-shell
dynamic-shell: DynamicConsole.bin SEditor.rsc VT100.rsc

VT100.rsc: compile.stamp VT100.Mod
	$(ORP) Compile VT100.Mod/as > vt100-compile.log
	cat vt100-compile.log
	! grep -E 'FAILED|error|not found' vt100-compile.log
	test -s $@

SEditor.rsc: compile.stamp VT100.rsc SEditor.Mod
	$(ORP) Compile SEditor.Mod/as > seditor-compile.log
	cat seditor-compile.log
	! grep -E 'FAILED|error|not found' seditor-compile.log
	test -s $@

DynamicConsole.bin: compile.stamp DynamicConsole.Mod
	$(ORP) Compile DynamicConsole.Mod/as > dynamic-shell-compile.log
	cat dynamic-shell-compile.log
	! grep -E 'FAILED|error|not found' dynamic-shell-compile.log
	$(ORL) Link DynamicConsole/i > dynamic-shell-link.log
	cat dynamic-shell-link.log
	! grep -E 'Link error' dynamic-shell-link.log
	test -s $@

.PHONY: sim-speed
sim-speed: SimSpeed.bin
	$(ORTOOL0) Execute SimSpeed.bin/a

SimSpeed.bin: compile.stamp SimSpeed.Mod
	$(ORP) Compile SimSpeed.Mod/as > sim-speed-compile.log
	cat sim-speed-compile.log
	! grep -E 'FAILED|error|not found' sim-speed-compile.log
	$(ORL) Link SimSpeed/i > sim-speed-link.log
	cat sim-speed-link.log
	! grep -E 'Link error' sim-speed-link.log
	test -s $@

run: ComsTime.bin
	$(ORTOOL0) Execute ComsTime.bin/i

# Production SPI/SDCard driver; unit tests keep their own driver inside tests/.
filesystem: compile.stamp SDCard.Mod FlatDrive.Mod FlatDir.Mod FlatFiles.Mod DBFTypes.Mod DBF.Mod
	$(ORP) Compile SDCard.Mod/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as DBFTypes.Mod/as DBF.Mod/as > filesystem-compile.log
	cat filesystem-compile.log
	! grep -E 'FAILED|error|not found' filesystem-compile.log
	test -s FlatFiles.rsc
	test -s DBF.rsc

# Optional index layer; DBF itself does not import or link it.
.PHONY: lz77
lz77: compile.stamp LZ77.Mod
	$(ORP) Compile LZ77.Mod/as > lz77-compile.log
	cat lz77-compile.log
	! grep -E 'FAILED|error|not found' lz77-compile.log
	test -s LZ77.rsc

.PHONY: dbf-export-csv
dbf-export-csv: filesystem DBFText.Mod DBFExportIO.Mod DBFExportCSV.Mod
	$(ORP) Compile DBFText.Mod/as DBFExportIO.Mod/as DBFExportCSV.Mod/as > dbf-export-csv-compile.log
	cat dbf-export-csv-compile.log
	! grep -E 'FAILED|error|not found' dbf-export-csv-compile.log
	test -s DBFExportCSV.rsc

.PHONY: dbf-export-json
dbf-export-json: filesystem DBFText.Mod DBFExportIO.Mod DBFExportJSON.Mod
	$(ORP) Compile DBFText.Mod/as DBFExportIO.Mod/as DBFExportJSON.Mod/as > dbf-export-json-compile.log
	cat dbf-export-json-compile.log
	! grep -E 'FAILED|error|not found' dbf-export-json-compile.log
	test -s DBFExportJSON.rsc

.PHONY: dbf-import-csv
dbf-import-csv: filesystem DBFText.Mod DBFImportCSV.Mod
	$(ORP) Compile DBFText.Mod/as DBFImportCSV.Mod/as > dbf-import-csv-compile.log
	cat dbf-import-csv-compile.log
	! grep -E 'FAILED|error|not found' dbf-import-csv-compile.log
	test -s DBFImportCSV.rsc

.PHONY: dbf-import-json
dbf-import-json: filesystem DBFText.Mod DBFImportJSON.Mod
	$(ORP) Compile DBFText.Mod/as DBFImportJSON.Mod/as > dbf-import-json-compile.log
	cat dbf-import-json-compile.log
	! grep -E 'FAILED|error|not found' dbf-import-json-compile.log
	test -s DBFImportJSON.rsc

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

ssh-crypto: compile.stamp SSHCrypto.Mod AESCTR.Mod
	$(ORP) Compile SSHCrypto.Mod/as AESCTR.Mod/as > ssh-crypto-compile.log
	cat ssh-crypto-compile.log
	! grep -E 'FAILED|error|not found' ssh-crypto-compile.log
	test -s SSHCrypto.rsc

test-ssh-crypto: ssh-crypto
	$(MAKE) -C tests/sshcrypto test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

ssh-server: filesystem network ssh-crypto SSHServer.Mod SSHUART.Mod SSHPasswd.Mod SSHDevice.Mod
	$(ORP) Compile SSHServer.Mod/as SSHUART.Mod/as SSHPasswd.Mod/as SSHDevice.Mod/as > ssh-server-compile.log
	cat ssh-server-compile.log
	! grep -E 'FAILED|error|not found' ssh-server-compile.log
	rm -f SSHDevice.bin
	$(ORL) Link SSHDevice/i > ssh-server-link.log
	cat ssh-server-link.log
	! grep 'Link error' ssh-server-link.log
	test -s SSHDevice.bin
	test "$$(wc -c < SSHDevice.bin)" -le $$((112 * 1024))

test-ssh-server: ssh-server
	$(MAKE) -C tests/sshserver test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: ssh-client test-ssh-client
ssh-client: network ssh-crypto VT100.rsc SSHClient.Mod SSHClientUART.Mod SSHClientDevice.Mod
	$(ORP) Compile SSHClient.Mod/as SSHClientUART.Mod/as SSHClientDevice.Mod/as > ssh-client-compile.log
	cat ssh-client-compile.log
	! grep -E 'FAILED|error|not found' ssh-client-compile.log
	rm -f SSHClientDevice.bin
	$(ORL) Link SSHClientDevice/i > ssh-client-link.log
	cat ssh-client-link.log
	! grep 'Link error' ssh-client-link.log
	test -s SSHClientDevice.bin
	test "$$(wc -c < SSHClientDevice.bin)" -le $$((108 * 1024))

test-ssh-client: ssh-client
	$(PYTHON) tests/sshclient/interop.py "$(ORTOOL0)" SSHClientDevice.bin

http-server: HTTPDevice.bin

http-core: network HTTP.Mod
	$(ORP) Compile HTTP.Mod/as > http-core-compile.log
	cat http-core-compile.log
	! grep -E 'FAILED|error|not found' http-core-compile.log
	test -s HTTP.rsc

HTTPDevice.bin: filesystem http-core HTTPServeFiles.Mod HTTPPost.Mod DBFText.Mod DBFWeb.Mod HTTPDevice.Mod
	$(ORP) Compile HTTPServeFiles.Mod/as HTTPPost.Mod/as DBFText.Mod/as DBFWeb.Mod/as HTTPDevice.Mod/as > http-compile.log
	cat http-compile.log
	! grep -E 'FAILED|error|not found' http-compile.log
	rm -f $@
	$(ORL) Link HTTPDevice/i > http-link.log
	cat http-link.log
	! grep 'Link error' http-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-http-server: http-server
	$(MAKE) -C tests/http test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"
	$(MAKE) -C tests/http test-dbf ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

websocket-server: WebSocketDevice.bin

WebSocketDevice.bin: http-core WebSocket.Mod WebSocketDevice.Mod
	$(ORP) Compile WebSocket.Mod/as WebSocketDevice.Mod/as > websocket-compile.log
	cat websocket-compile.log
	! grep -E 'FAILED|error|not found' websocket-compile.log
	rm -f $@
	$(ORL) Link WebSocketDevice/i > websocket-link.log
	! grep 'Link error' websocket-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-websocket-server: websocket-server
	$(MAKE) -C tests/http test-websocket ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

mqtt-client: MQTTDevice.bin

MQTTDevice.bin: network MQTT.Mod MQTTDevice.Mod
	$(ORP) Compile MQTT.Mod/as MQTTDevice.Mod/as > mqtt-compile.log
	cat mqtt-compile.log
	! grep -E 'FAILED|error|not found' mqtt-compile.log
	rm -f $@
	$(ORL) Link MQTTDevice/i > mqtt-link.log
	! grep 'Link error' mqtt-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-mqtt-client: mqtt-client
	$(MAKE) -C tests/tcpnet test-mqtt ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

modbus-slave: ModbusDevice.bin

ModbusDevice.bin: ModbusWire.Mod Modbus.Mod ModbusDemoMap.Mod ModbusDevice.Mod UART.Mod Timers.Mod
	$(ORP) Compile UART.Mod/as Timers.Mod/as ModbusWire.Mod/as Modbus.Mod/as ModbusDemoMap.Mod/as ModbusDevice.Mod/as > modbus-compile.log
	cat modbus-compile.log
	! grep -E 'FAILED|error|not found' modbus-compile.log
	$(ORL) Link ModbusDevice/i > modbus-link.log
	cat modbus-link.log
	! grep -E 'Link error' modbus-link.log
	test -s $@

test-modbus:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/modbus/interop.py

modbus-tcp-slave: ModbusTCPDevice.bin

ModbusTCPDevice.bin: compile.stamp TCPUART.Mod TCPNet.Mod ModbusWire.Mod Modbus.Mod ModbusDemoMap.Mod ModbusTCP.Mod ModbusTCPDevice.Mod
	$(ORP) Compile TCPUART.Mod/as TCPNet.Mod/as ModbusWire.Mod/as Modbus.Mod/as ModbusDemoMap.Mod/as ModbusTCP.Mod/as ModbusTCPDevice.Mod/as > modbus-tcp-compile.log
	cat modbus-tcp-compile.log
	! grep -E 'FAILED|error|not found' modbus-tcp-compile.log
	$(ORL) Link ModbusTCPDevice/i > modbus-tcp-link.log
	cat modbus-tcp-link.log
	! grep -E 'Link error' modbus-tcp-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-tcp: modbus-tcp-slave
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/modbus/tcp_interop.py

modbus-master: ModbusMasterDevice.bin

ModbusMasterDevice.bin: ModbusTCPDevice.bin ModbusMaster.Mod ModbusControl.Mod ModbusMasterDevice.Mod
	$(ORP) Compile ModbusMaster.Mod/as ModbusControl.Mod/as ModbusMasterDevice.Mod/as > modbus-master-compile.log
	cat modbus-master-compile.log
	! grep -E 'FAILED|error|not found' modbus-master-compile.log
	$(ORL) Link ModbusMasterDevice/i > modbus-master-link.log
	cat modbus-master-link.log
	! grep -E 'Link error' modbus-master-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-master: modbus-master
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/modbus/master_interop.py

modbus-relay: ModbusRelayDevice.bin

ModbusRelayDevice.bin: ModbusMasterDevice.bin ModbusRelay.Mod ModbusRelayDevice.Mod
	$(ORP) Compile ModbusRelay.Mod/as ModbusRelayDevice.Mod/as > modbus-relay-compile.log
	cat modbus-relay-compile.log
	! grep -E 'FAILED|error|not found' modbus-relay-compile.log
	$(ORL) Link ModbusRelayDevice/i > modbus-relay-link.log
	cat modbus-relay-link.log
	! grep -E 'Link error' modbus-relay-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-relay: modbus-relay
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/modbus/relay_interop.py

udpnet: compile.stamp TCPUART.Mod UDPNet.Mod
	$(ORP) Compile TCPUART.Mod/as UDPNet.Mod/as > udpnet-compile.log
	cat udpnet-compile.log
	! grep -E 'FAILED|error|not found' udpnet-compile.log
	test -s UDPNet.rsc

test-udpnet: udpnet
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/udpnet/interop.py

.PHONY: sntp-client sntp-device test-sntp

sntp-client: udpnet SNTPClient.Mod
	$(ORP) Compile SNTPClient.Mod/as > sntp-compile.log
	cat sntp-compile.log
	! grep -E 'FAILED|error|not found' sntp-compile.log
	test -s SNTPClient.rsc

sntp-device: SNTPDevice.bin

SNTPDevice.bin: sntp-client SNTPDevice.Mod
	$(ORP) Compile SNTPDevice.Mod/as > sntp-device-compile.log
	cat sntp-device-compile.log
	! grep -E 'FAILED|error|not found' sntp-device-compile.log
	$(ORL) Link SNTPDevice/i > sntp-device-link.log
	cat sntp-device-link.log
	! grep -E 'Link error' sntp-device-link.log
	test -s $@

test-sntp: sntp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/sntp/SNTPInterop.py

test: ComsTime.bin
	$(MAKE) -C tests test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-sdcard: dbf-index
	$(MAKE) -C tests/sdcard test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-flat-host: filesystem
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/sdcard/test_flatsystem.py

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log prom.mem prom.words
	$(MAKE) -C tests clean
	$(MAKE) -C tests/sdcard clean
	$(MAKE) -C tests/tcpnet clean
	$(MAKE) -C tests/sshcrypto clean
	$(MAKE) -C tests/sshserver clean
	$(MAKE) -C tests/http clean

.PHONY: boot-update test-boot-update
boot-update: compile.stamp
	$(ORP) Compile SDCard.Mod/as TCPUART.Mod/as TCPNet.Mod/as SSHCrypto.Mod/as BootChain.Mod/as BootSlots.Mod/as BootUpdate.Mod/as BootSelector.Mod/as BootManager.Mod/as BootAppExample.Mod/as > boot-update-compile.log
	cat boot-update-compile.log
	! grep -Ei 'FAILED|error|not found' boot-update-compile.log
	@set -e; for module in BootSelector BootManager BootAppExample; do \
		$(ORL) Link "$$module/i" > "$$module-link.log"; \
		cat "$$module-link.log"; \
		! grep -E 'Link error' "$$module-link.log" || exit 1; \
		test -s "$$module.bin"; \
		test "$$(wc -c < "$$module.bin")" -le 112640; \
	done

test-boot-update: boot-update
	test -s prom.mem || $(MAKE) prom
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/sdcard/test_boot_update.py

.PHONY: snmp-agent test-snmp

snmp-agent: SNMPDevice.bin

SNMPDevice.bin: udpnet SNMP.Mod SNMPDevice.Mod
	$(ORP) Compile SNMP.Mod/as SNMPDevice.Mod/as > snmp-compile.log
	cat snmp-compile.log
	! grep -E 'FAILED|error|not found' snmp-compile.log
	rm -f $@
	$(ORL) Link SNMPDevice/i > snmp-link.log
	cat snmp-link.log
	! grep -E 'Link error' snmp-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-snmp: snmp-agent
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/snmp/interop.py

.PHONY: tftp-transfer tftp-client tftp-device test-tftp tftp-server test-tftp-server

tftp-transfer: udpnet TFTPTransfer.Mod
	$(ORP) Compile TFTPTransfer.Mod/as > tftp-transfer-compile.log
	cat tftp-transfer-compile.log
	! grep -E 'FAILED|error|not found' tftp-transfer-compile.log
	test -s TFTPTransfer.rsc

tftp-client: tftp-transfer TFTPClient.Mod
	$(ORP) Compile TFTPClient.Mod/as > tftp-compile.log
	cat tftp-compile.log
	! grep -E 'FAILED|error|not found' tftp-compile.log
	test -s TFTPClient.rsc

tftp-device: TFTPDevice.bin

TFTPDevice.bin: tftp-client filesystem TFTPDevice.Mod
	$(ORP) Compile TFTPDevice.Mod/as > tftp-device-compile.log
	cat tftp-device-compile.log
	! grep -E 'FAILED|error|not found' tftp-device-compile.log
	rm -f $@
	$(ORL) Link TFTPDevice/i > tftp-device-link.log
	cat tftp-device-link.log
	! grep -E 'Link error' tftp-device-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-tftp: tftp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/tftp/interop.py

tftp-server: TFTPServerDevice.bin

TFTPServerDevice.bin: tftp-transfer filesystem TFTPServer.Mod TFTPServerDevice.Mod
	$(ORP) Compile TFTPServer.Mod/as TFTPServerDevice.Mod/as > tftp-server-compile.log
	cat tftp-server-compile.log
	! grep -E 'FAILED|error|not found' tftp-server-compile.log
	rm -f $@
	$(ORL) Link TFTPServerDevice/i > tftp-server-link.log
	cat tftp-server-link.log
	! grep -E 'Link error' tftp-server-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-tftp-server: tftp-server tftp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/tftp/server_interop.py

.PHONY: test-dynamic
test-dynamic: DynamicConsole.bin prom.mem
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/dynamic/check.py


.PHONY: test-json
test-json: compile.stamp
	$(MAKE) -C tests test-json ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: test-math
test-math: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/math/check.py

.PHONY: test-texts
test-texts: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/texts/check.py

.PHONY: test-reals
test-reals: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/reals/check.py

.PHONY: test-poshell
test-poshell: poshell
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/poshell/check.py

.PHONY: test-seditor
test-seditor: dynamic-shell prom.mem
	ORP="$(ORP)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/seditor/check.py

.PHONY: test-rtc
test-rtc: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/rtc/check.py

.PHONY: collatz-bench test-collatz
collatz-bench: CollatzBench.bin

CollatzBench.bin: filesystem CollatzBench.Mod
	$(ORP) Compile CollatzBench.Mod/ash > collatz-compile.log
	cat collatz-compile.log
	! grep -E 'FAILED|error|not found' collatz-compile.log
	rm -f $@
	$(ORL) Link CollatzBench/i > collatz-link.log
	cat collatz-link.log
	! grep 'Link error' collatz-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-collatz: CollatzBench.bin
	ORTOOL0="$(ORTOOL0)" $(PYTHON) tests/test_collatz.py
