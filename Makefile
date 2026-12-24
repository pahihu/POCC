# Build ORP with `make numcase` in Oberon07-tools/Oberon07 first.
ORP ?= ORP
ORL ?= ORL
ORX ?= ORX
ORTOOL0 ?= ORTool0
PYTHON ?= python3
RISC5_ORPRED ?= $(CURDIR)/orp.red
FLATDRIVE_CONFIG ?= FlatDriveConfig.Mod
vpath %.Mod Lib/RISC5 Lib
SOURCES = Main.Mod Machine.Mod UART.Mod Timers.Mod Storage.Mod Coroutines.Mod FilePrefix.Mod \
          WatchDog.Mod COberon.Mod COberonRR.Mod RS232.Mod Out.Mod Word32.Mod Float32.Mod Reals.Mod OutReals.Mod Input.Mod MainDebug.Mod Calendar.Mod DateTime.Mod \
          SPI.Mod RTC.Mod SDCard.Mod $(FLATDRIVE_CONFIG) FlatDrive.Mod FlatDir.Mod Riders.Mod Strings.Mod StringRiders.Mod FlatFiles.Mod FlatFileRiders.Mod Files.Mod Texts.Mod ModuleInfo.Mod Modules.Mod Shell.Mod POShell.Mod \
          MathConst.Mod Math.Mod UTF8.Mod Base64Alphabet.Mod Base64.Mod JSONParser.Mod JSON.Mod

.PHONY: all prom shell filesystem dbf-index run test test-sdcard test-flat-host network test-tcpnet ssh-crypto test-ssh-crypto ssh-server test-ssh-server http-core http-server test-http-server websocket-server test-websocket-server mqtt-client test-mqtt-client clean
.PHONY: modbus-slave test-modbus udpnet test-udpnet
.PHONY: modbus-tcp-slave test-modbus-tcp
.PHONY: modbus-master test-modbus-master
.PHONY: modbus-relay test-modbus-relay
all: ComsTime.bin

.PHONY: docs
docs:
	$(PYTHON) doc/build.py

prom: prom.mem

prom.mem: BootLoad.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile BootLoad.Mod/as > boot-compile.log
	cat boot-compile.log
	! grep -E 'FAILED|error|not found' boot-compile.log
	rm -f prom.words
	ORPRED="$(RISC5_ORPRED)" $(ORX) WriteFile BootLoad.rsc 1 prom.words
	# With quanta=1, ORX appends one zero word. Count the actual code words.
	test -s prom.words
	test "$$(wc -l < prom.words)" -le 513
	awk 'NR <= 512 { print } END { for (n = NR; n < 512; n++) print "00000000" }' prom.words > $@
	rm -f prom.words

shell: ShellConsole.bin

# ORP keeps /h enabled for the rest of a Compile command.
compile.stamp: $(SOURCES) RecordInfo.Mod Channels.Mod ComsTime.Mod Makefile
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile $(addsuffix /as,$(SOURCES)) > compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile RecordInfo.Mod/ash Channels.Mod/ash >> compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile ComsTime.Mod/as >> compile.log
	cat compile.log
	! grep -E 'FAILED|error' compile.log
	test -s ComsTime.rsc
	touch $@

ComsTime.bin: compile.stamp
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ComsTime/i > link.log
	cat link.log
	! grep -E 'Link error' link.log
	test -s $@

# Stage scheduler aliases for this benchmark so both builds can coexist.
COMSTIME_RR_SOURCE = build/comstime-rr/sources
COMSTIME_RR_FILES = $(addprefix $(COMSTIME_RR_SOURCE)/,ComsTimeRR.Mod Channels.Mod RS232.Mod)
COMSTIME_RR_RISC5 = build/comstime-rr/risc5
COMSTIME_RR_ORP = $(if $(findstring /,$(ORP)),$(abspath $(ORP)),$(ORP))
COMSTIME_RR_ORL = $(if $(findstring /,$(ORL)),$(abspath $(ORL)),$(ORL))
COMSTIME_RR_MODULES = Main.Mod UART.Mod Machine.Mod Out.Mod MainDebug.Mod Timers.Mod WatchDog.Mod Coroutines.Mod FilePrefix.Mod COberonRR.Mod SPI.Mod Calendar.Mod DateTime.Mod RTC.Mod RS232.Mod

$(COMSTIME_RR_SOURCE)/ComsTimeRR.Mod: ComsTimeRR.Mod
	mkdir -p "$(@D)"
	cp "$<" "$@"

$(COMSTIME_RR_SOURCE)/Channels.Mod: Lib/Channels.Mod Makefile
	mkdir -p "$(@D)"
	sed -e 's/:= COberon,/:= COberonRR,/' "$<" > "$@"

$(COMSTIME_RR_SOURCE)/RS232.Mod: Lib/RS232.Mod Makefile
	mkdir -p "$(@D)"
	sed -e 's/:= COberon,/:= COberonRR,/' "$<" > "$@"

.PHONY: comstime-rr comstime-rr-run
comstime-rr: ComsTimeRR.bin

comstime-rr-run: ComsTimeRR.bin
	$(ORTOOL0) Execute ComsTimeRR.bin/i

ComsTimeRR.bin: $(COMSTIME_RR_FILES) $(COMSTIME_RR_MODULES) RecordInfo.Mod Makefile
	mkdir -p "$(COMSTIME_RR_RISC5)"
	printf '*.Mod = %s; %s/Lib/RISC5; %s/Lib\n*.rsc, *.smb, *.pos = .\n' "$(abspath $(COMSTIME_RR_SOURCE))" "$(CURDIR)" "$(CURDIR)" > "$(COMSTIME_RR_RISC5)/orp.red"
	cd "$(COMSTIME_RR_RISC5)" && ORPRED=orp.red $(COMSTIME_RR_ORP) Compile $(addsuffix /as,$(COMSTIME_RR_MODULES)) RecordInfo.Mod/ash Channels.Mod/ash > compile.log
	cd "$(COMSTIME_RR_RISC5)" && ORPRED=orp.red $(COMSTIME_RR_ORP) Compile ComsTimeRR.Mod/as >> compile.log
	cat "$(COMSTIME_RR_RISC5)/compile.log"
	! grep -Ei 'FAILED|error|not found' "$(COMSTIME_RR_RISC5)/compile.log"
	cd "$(COMSTIME_RR_RISC5)" && ORPRED=orp.red $(COMSTIME_RR_ORL) Link ComsTimeRR/i > link.log
	cat "$(COMSTIME_RR_RISC5)/link.log"
	! grep -Ei 'Link error' "$(COMSTIME_RR_RISC5)/link.log"
	test -s "$(COMSTIME_RR_RISC5)/ComsTimeRR.bin"
	cp "$(COMSTIME_RR_RISC5)/ComsTimeRR.bin" "$@"

ShellConsole.bin: compile.stamp ShellConsole.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile ShellConsole.Mod/as > shell-compile.log
	cat shell-compile.log
	! grep -E 'FAILED|error|not found' shell-compile.log
	test -s ShellConsole.rsc
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ShellConsole/i > shell-link.log
	cat shell-link.log
	! grep -E 'Link error' shell-link.log
	test -s $@

.PHONY: poshell
poshell: POShellConsole.bin

POShellConsole.bin: compile.stamp POShellConsole.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile POShellConsole.Mod/as > poshell-compile.log
	cat poshell-compile.log
	! grep -E 'FAILED|error|not found' poshell-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link POShellConsole/i > poshell-link.log
	cat poshell-link.log
	! grep -E 'Link error' poshell-link.log
	test -s $@

.PHONY: dynamic-shell
dynamic-shell: DynamicConsole.bin SEditor.rsc VT100.rsc

VT100.rsc: compile.stamp VT100.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile VT100.Mod/as > vt100-compile.log
	cat vt100-compile.log
	! grep -E 'FAILED|error|not found' vt100-compile.log
	test -s $@

SEditor.rsc: compile.stamp VT100.rsc SEditor.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SEditor.Mod/as > seditor-compile.log
	cat seditor-compile.log
	! grep -E 'FAILED|error|not found' seditor-compile.log
	test -s $@

DynamicConsole.bin: compile.stamp DynamicConsole.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DynamicConsole.Mod/as > dynamic-shell-compile.log
	cat dynamic-shell-compile.log
	! grep -E 'FAILED|error|not found' dynamic-shell-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link DynamicConsole/i > dynamic-shell-link.log
	cat dynamic-shell-link.log
	! grep -E 'Link error' dynamic-shell-link.log
	test -s $@

.PHONY: sim-speed
sim-speed: SimSpeed.bin
	$(ORTOOL0) Execute SimSpeed.bin/a

SimSpeed.bin: compile.stamp SimSpeed.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SimSpeed.Mod/as > sim-speed-compile.log
	cat sim-speed-compile.log
	! grep -E 'FAILED|error|not found' sim-speed-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SimSpeed/i > sim-speed-link.log
	cat sim-speed-link.log
	! grep -E 'Link error' sim-speed-link.log
	test -s $@

# RayTest uses the shared math and flat filesystem modules from compile.stamp.
RAYTEST_SOURCES = RayUtils.Mod Points.Mod Surfaces.Mod Spheres.Mod Tracer.Mod RayTest.Mod

.PHONY: raytest
raytest: RayTest.bin

RayTest.bin: compile.stamp $(RAYTEST_SOURCES)
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile $(addsuffix /as,$(RAYTEST_SOURCES)) > raytest-compile.log
	cat raytest-compile.log
	! grep -Ei 'FAILED|error|not found' raytest-compile.log
	test -s RayTest.rsc
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link RayTest/i > raytest-link.log
	cat raytest-link.log
	! grep -i 'Link error' raytest-link.log
	test -s $@

run: ComsTime.bin
	$(ORTOOL0) Execute ComsTime.bin/i

# Production SPI/SDCard driver; unit orp/tests keep their own driver inside orp/tests/.
filesystem: compile.stamp SDCard.Mod $(FLATDRIVE_CONFIG) FlatDrive.Mod FlatDir.Mod FlatFiles.Mod DBFTypes.Mod DBF.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SDCard.Mod/as $(FLATDRIVE_CONFIG)/as FlatDrive.Mod/as FlatDir.Mod/as FlatFiles.Mod/as DBFTypes.Mod/as DBF.Mod/as > filesystem-compile.log
	cat filesystem-compile.log
	! grep -E 'FAILED|error|not found' filesystem-compile.log
	test -s FlatFiles.rsc
	test -s DBF.rsc

# Optional index layer; DBF itself does not import or link it.
.PHONY: lz77
lz77: compile.stamp LZ77.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile LZ77.Mod/as > lz77-compile.log
	cat lz77-compile.log
	! grep -E 'FAILED|error|not found' lz77-compile.log
	test -s LZ77.rsc

.PHONY: dbf-export-csv
dbf-export-csv: filesystem DBFText.Mod DBFExportIO.Mod DBFExportCSV.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DBFText.Mod/as DBFExportIO.Mod/as DBFExportCSV.Mod/as > dbf-export-csv-compile.log
	cat dbf-export-csv-compile.log
	! grep -E 'FAILED|error|not found' dbf-export-csv-compile.log
	test -s DBFExportCSV.rsc

.PHONY: dbf-export-json
dbf-export-json: filesystem DBFText.Mod DBFExportIO.Mod DBFExportJSON.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DBFText.Mod/as DBFExportIO.Mod/as DBFExportJSON.Mod/as > dbf-export-json-compile.log
	cat dbf-export-json-compile.log
	! grep -E 'FAILED|error|not found' dbf-export-json-compile.log
	test -s DBFExportJSON.rsc

.PHONY: dbf-import-csv
dbf-import-csv: filesystem DBFText.Mod DBFImportCSV.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DBFText.Mod/as DBFImportCSV.Mod/as > dbf-import-csv-compile.log
	cat dbf-import-csv-compile.log
	! grep -E 'FAILED|error|not found' dbf-import-csv-compile.log
	test -s DBFImportCSV.rsc

.PHONY: dbf-import-json
dbf-import-json: filesystem DBFText.Mod DBFImportJSON.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DBFText.Mod/as DBFImportJSON.Mod/as > dbf-import-json-compile.log
	cat dbf-import-json-compile.log
	! grep -E 'FAILED|error|not found' dbf-import-json-compile.log
	test -s DBFImportJSON.rsc

dbf-index: filesystem DBFIndex.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile DBFIndex.Mod/as > dbf-index-compile.log
	cat dbf-index-compile.log
	! grep -E 'FAILED|error|not found' dbf-index-compile.log
	test -s DBFIndex.rsc

network: compile.stamp TCPUART.Mod TCPNet.Mod TCPNetExample.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TCPUART.Mod/as TCPNet.Mod/as TCPNetExample.Mod/as > network-compile.log
	cat network-compile.log
	! grep -E 'FAILED|error|not found' network-compile.log
	test -s TCPNet.rsc

test-tcpnet: network
	$(MAKE) -C orp/tests/tcpnet test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: tcp-channel test-tcp-channel
tcp-channel: network TCPChannel.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TCPChannel.Mod/ash > tcp-channel-compile.log
	cat tcp-channel-compile.log
	! grep -E 'FAILED|error|not found' tcp-channel-compile.log
	test -s TCPChannel.rsc

TCP_CHANNEL_TARGET ?= risc5
ifeq ($(TCP_CHANNEL_TARGET),risc5)
test-tcp-channel: tcp-channel
endif
test-tcp-channel:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/tcp_channel.py "$(TCP_CHANNEL_TARGET)"

ssh-crypto: compile.stamp SSHCrypto.Mod AESCTR.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SSHCrypto.Mod/as AESCTR.Mod/as > ssh-crypto-compile.log
	cat ssh-crypto-compile.log
	! grep -E 'FAILED|error|not found' ssh-crypto-compile.log
	test -s SSHCrypto.rsc

test-ssh-crypto: ssh-crypto
	$(MAKE) -C orp/tests/sshcrypto test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

ssh-server: filesystem network ssh-crypto SSHServer.Mod SSHUART.Mod SSHPasswd.Mod SSHDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SSHServer.Mod/as SSHUART.Mod/as SSHPasswd.Mod/as SSHDevice.Mod/as > ssh-server-compile.log
	cat ssh-server-compile.log
	! grep -E 'FAILED|error|not found' ssh-server-compile.log
	rm -f SSHDevice.bin
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SSHDevice/i > ssh-server-link.log
	cat ssh-server-link.log
	! grep 'Link error' ssh-server-link.log
	test -s SSHDevice.bin
	test "$$(wc -c < SSHDevice.bin)" -le $$((112 * 1024))

test-ssh-server: ssh-server
	$(MAKE) -C orp/tests/sshserver test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: ssh-client test-ssh-client
ssh-client: network ssh-crypto VT100.rsc SSHClient.Mod SSHClientUART.Mod SSHClientDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SSHClient.Mod/as SSHClientUART.Mod/as SSHClientDevice.Mod/as > ssh-client-compile.log
	cat ssh-client-compile.log
	! grep -E 'FAILED|error|not found' ssh-client-compile.log
	rm -f SSHClientDevice.bin
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SSHClientDevice/i > ssh-client-link.log
	cat ssh-client-link.log
	! grep 'Link error' ssh-client-link.log
	test -s SSHClientDevice.bin
	test "$$(wc -c < SSHClientDevice.bin)" -le $$((108 * 1024))

test-ssh-client: ssh-client
	$(PYTHON) orp/tests/sshclient/interop.py "$(ORTOOL0)" SSHClientDevice.bin

.PHONY: scp-client test-scp-client
scp-client: filesystem ssh-client Lib/SSHClientSCP.Mod SCPClientDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SSHClientSCP.Mod/as SCPClientDevice.Mod/as > scp-client-compile.log
	cat scp-client-compile.log
	! grep -E 'FAILED|error|not found' scp-client-compile.log
	rm -f SCPClientDevice.bin
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SCPClientDevice/i > scp-client-link.log
	cat scp-client-link.log
	! grep 'Link error' scp-client-link.log
	test -s SCPClientDevice.bin
	test "$$(wc -c < SCPClientDevice.bin)" -le $$((128 * 1024))

SCP_CLIENT_TARGET ?= risc5
ifeq ($(SCP_CLIENT_TARGET),cortexm)
test-scp-client:
	$(MAKE) cortexm CORTEXM_APP=SCPClientDevice
	$(PYTHON) orp/tests/sshclient/scp.py cortexm - build/cortexm/SCPClientDevice/SCPClientDevice.bin
else ifeq ($(SCP_CLIENT_TARGET),host)
test-scp-client:
	$(MAKE) host HOST_APP=SCPClientDevice
	$(PYTHON) orp/tests/sshclient/scp.py host - build/host/SCPClientDevice/SCPClientDevice$(HOST_EXEEXT)
else
test-scp-client: scp-client
	$(PYTHON) orp/tests/sshclient/scp.py risc5 "$(ORTOOL0)" SCPClientDevice.bin
endif

http-server: HTTPDevice.bin

http-core: network HTTP.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile HTTP.Mod/as > http-core-compile.log
	cat http-core-compile.log
	! grep -E 'FAILED|error|not found' http-core-compile.log
	test -s HTTP.rsc

HTTPDevice.bin: filesystem http-core HTTPServeFiles.Mod HTTPPost.Mod DBFText.Mod DBFWeb.Mod HTTPDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile HTTPServeFiles.Mod/as HTTPPost.Mod/as DBFText.Mod/as DBFWeb.Mod/as HTTPDevice.Mod/as > http-compile.log
	cat http-compile.log
	! grep -E 'FAILED|error|not found' http-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link HTTPDevice/i > http-link.log
	cat http-link.log
	! grep 'Link error' http-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-http-server: http-server
	$(MAKE) -C orp/tests/http test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"
	$(MAKE) -C orp/tests/http test-dbf ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: xmlrpc-server test-xmlrpc-server test-xmlrpc-static test-xmlrpc-client
xmlrpc-server: XmlRpcDevice.bin

XmlRpcDevice.bin: http-core HTTPBody.Mod XmlRpc.Mod HTTPXmlRpc.Mod XmlRpcDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile HTTPBody.Mod/as XmlRpc.Mod/as HTTPXmlRpc.Mod/as XmlRpcDevice.Mod/as > xmlrpc-compile.log
	cat xmlrpc-compile.log
	! grep -E 'FAILED|error|not found' xmlrpc-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link XmlRpcDevice/i > xmlrpc-link.log
	cat xmlrpc-link.log
	! grep 'Link error' xmlrpc-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((108 * 1024))

test-xmlrpc-server: xmlrpc-server
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/xmlrpc/interop.py

XMLRPC_TARGET ?= host
test-xmlrpc-static:
	$(PYTHON) -B orp/tests/xmlrpc/static.py "$(XMLRPC_TARGET)"

test-xmlrpc-client:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/xmlrpc/client.py "$(XMLRPC_TARGET)"

websocket-server: WebSocketDevice.bin

WebSocketDevice.bin: http-core WebSocket.Mod WebSocketDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile WebSocket.Mod/as WebSocketDevice.Mod/as > websocket-compile.log
	cat websocket-compile.log
	! grep -E 'FAILED|error|not found' websocket-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link WebSocketDevice/i > websocket-link.log
	! grep 'Link error' websocket-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-websocket-server: websocket-server
	$(MAKE) -C orp/tests/http test-websocket ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

mqtt-client: MQTTDevice.bin

MQTTDevice.bin: network MQTT.Mod MQTTDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile MQTT.Mod/as MQTTDevice.Mod/as > mqtt-compile.log
	cat mqtt-compile.log
	! grep -E 'FAILED|error|not found' mqtt-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link MQTTDevice/i > mqtt-link.log
	! grep 'Link error' mqtt-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-mqtt-client: mqtt-client
	$(MAKE) -C orp/tests/tcpnet test-mqtt ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

modbus-slave: ModbusDevice.bin

ModbusDevice.bin: ModbusWire.Mod Modbus.Mod ModbusDemoMap.Mod ModbusDevice.Mod UART.Mod Timers.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile UART.Mod/as Timers.Mod/as ModbusWire.Mod/as Modbus.Mod/as ModbusDemoMap.Mod/as ModbusDevice.Mod/as > modbus-compile.log
	cat modbus-compile.log
	! grep -E 'FAILED|error|not found' modbus-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ModbusDevice/i > modbus-link.log
	cat modbus-link.log
	! grep -E 'Link error' modbus-link.log
	test -s $@

test-modbus:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/modbus/interop.py

modbus-tcp-slave: ModbusTCPDevice.bin

ModbusTCPDevice.bin: compile.stamp TCPUART.Mod TCPNet.Mod ModbusWire.Mod Modbus.Mod ModbusDemoMap.Mod ModbusTCP.Mod ModbusTCPDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TCPUART.Mod/as TCPNet.Mod/as ModbusWire.Mod/as Modbus.Mod/as ModbusDemoMap.Mod/as ModbusTCP.Mod/as ModbusTCPDevice.Mod/as > modbus-tcp-compile.log
	cat modbus-tcp-compile.log
	! grep -E 'FAILED|error|not found' modbus-tcp-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ModbusTCPDevice/i > modbus-tcp-link.log
	cat modbus-tcp-link.log
	! grep -E 'Link error' modbus-tcp-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-tcp: modbus-tcp-slave
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/modbus/tcp_interop.py

modbus-master: ModbusMasterDevice.bin

ModbusMasterDevice.bin: ModbusTCPDevice.bin ModbusMaster.Mod ModbusControl.Mod ModbusMasterDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile ModbusMaster.Mod/as ModbusControl.Mod/as ModbusMasterDevice.Mod/as > modbus-master-compile.log
	cat modbus-master-compile.log
	! grep -E 'FAILED|error|not found' modbus-master-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ModbusMasterDevice/i > modbus-master-link.log
	cat modbus-master-link.log
	! grep -E 'Link error' modbus-master-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-master: modbus-master
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/modbus/master_interop.py

modbus-relay: ModbusRelayDevice.bin

ModbusRelayDevice.bin: ModbusMasterDevice.bin ModbusRelay.Mod ModbusRelayDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile ModbusRelay.Mod/as ModbusRelayDevice.Mod/as > modbus-relay-compile.log
	cat modbus-relay-compile.log
	! grep -E 'FAILED|error|not found' modbus-relay-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link ModbusRelayDevice/i > modbus-relay-link.log
	cat modbus-relay-link.log
	! grep -E 'Link error' modbus-relay-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-modbus-relay: modbus-relay
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/modbus/relay_interop.py

udpnet: compile.stamp TCPUART.Mod UDPNet.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TCPUART.Mod/as UDPNet.Mod/as > udpnet-compile.log
	cat udpnet-compile.log
	! grep -E 'FAILED|error|not found' udpnet-compile.log
	test -s UDPNet.rsc

test-udpnet: udpnet
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/udpnet/interop.py

.PHONY: udp-channel test-udp-channel
udp-channel: udpnet UDPChannel.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile UDPChannel.Mod/ash > udp-channel-compile.log
	cat udp-channel-compile.log
	! grep -E 'FAILED|error|not found' udp-channel-compile.log
	test -s UDPChannel.rsc

UDP_CHANNEL_TARGET ?= risc5
ifeq ($(UDP_CHANNEL_TARGET),risc5)
test-udp-channel: udp-channel
endif
test-udp-channel:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/tcp_channel.py "$(UDP_CHANNEL_TARGET)" --udp

.PHONY: sntp-client sntp-device test-sntp

sntp-client: udpnet SNTPClient.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SNTPClient.Mod/as > sntp-compile.log
	cat sntp-compile.log
	! grep -E 'FAILED|error|not found' sntp-compile.log
	test -s SNTPClient.rsc

sntp-device: SNTPDevice.bin

SNTPDevice.bin: sntp-client SNTPDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SNTPDevice.Mod/as > sntp-device-compile.log
	cat sntp-device-compile.log
	! grep -E 'FAILED|error|not found' sntp-device-compile.log
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SNTPDevice/i > sntp-device-link.log
	cat sntp-device-link.log
	! grep -E 'Link error' sntp-device-link.log
	test -s $@

test-sntp: sntp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/sntp/SNTPInterop.py

test: ComsTime.bin
	$(MAKE) -C orp/tests test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-sdcard: dbf-index
	$(MAKE) -C orp/tests/sdcard test ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

test-flat-host: filesystem
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/sdcard/test_flatsystem.py

clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log *.stamp Oberon.Log prom.mem prom.words
	$(MAKE) -C orp/tests clean
	$(MAKE) -C orp/tests/sdcard clean
	$(MAKE) -C orp/tests/tcpnet clean
	$(MAKE) -C orp/tests/sshcrypto clean
	$(MAKE) -C orp/tests/sshserver clean
	$(MAKE) -C orp/tests/http clean

.PHONY: boot-update test-boot-update
boot-update: compile.stamp
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SDCard.Mod/as TCPUART.Mod/as TCPNet.Mod/as SSHCrypto.Mod/as BootChain.Mod/as BootSlots.Mod/as BootUpdate.Mod/as BootSelector.Mod/as BootManager.Mod/as BootAppExample.Mod/as > boot-update-compile.log
	cat boot-update-compile.log
	! grep -Ei 'FAILED|error|not found' boot-update-compile.log
	@set -e; for module in BootSelector BootManager BootAppExample; do \
		ORPRED="$(RISC5_ORPRED)" $(ORL) Link "$$module/i" > "$$module-link.log"; \
		cat "$$module-link.log"; \
		! grep -E 'Link error' "$$module-link.log" || exit 1; \
		test -s "$$module.bin"; \
		test "$$(wc -c < "$$module.bin")" -le 112640; \
	done

test-boot-update: boot-update
	test -s prom.mem || $(MAKE) prom
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/sdcard/test_boot_update.py

.PHONY: snmp-agent test-snmp

snmp-agent: SNMPDevice.bin

SNMPDevice.bin: udpnet SNMP.Mod SNMPDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile SNMP.Mod/as SNMPDevice.Mod/as > snmp-compile.log
	cat snmp-compile.log
	! grep -E 'FAILED|error|not found' snmp-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link SNMPDevice/i > snmp-link.log
	cat snmp-link.log
	! grep -E 'Link error' snmp-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-snmp: snmp-agent
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/snmp/interop.py

.PHONY: tftp-transfer tftp-client tftp-device test-tftp tftp-server test-tftp-server

tftp-transfer: udpnet TFTPTransfer.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TFTPTransfer.Mod/as > tftp-transfer-compile.log
	cat tftp-transfer-compile.log
	! grep -E 'FAILED|error|not found' tftp-transfer-compile.log
	test -s TFTPTransfer.rsc

tftp-client: tftp-transfer TFTPClient.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TFTPClient.Mod/as > tftp-compile.log
	cat tftp-compile.log
	! grep -E 'FAILED|error|not found' tftp-compile.log
	test -s TFTPClient.rsc

tftp-device: TFTPDevice.bin

TFTPDevice.bin: tftp-client filesystem TFTPDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TFTPDevice.Mod/as > tftp-device-compile.log
	cat tftp-device-compile.log
	! grep -E 'FAILED|error|not found' tftp-device-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link TFTPDevice/i > tftp-device-link.log
	cat tftp-device-link.log
	! grep -E 'Link error' tftp-device-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-tftp: tftp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/tftp/interop.py

tftp-server: TFTPServerDevice.bin

TFTPServerDevice.bin: tftp-transfer filesystem TFTPServer.Mod TFTPServerDevice.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile TFTPServer.Mod/as TFTPServerDevice.Mod/as > tftp-server-compile.log
	cat tftp-server-compile.log
	! grep -E 'FAILED|error|not found' tftp-server-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link TFTPServerDevice/i > tftp-server-link.log
	cat tftp-server-link.log
	! grep -E 'Link error' tftp-server-link.log
	test -s $@
	test "$$(wc -c < $@)" -lt $$((112 * 1024))

test-tftp-server: tftp-server tftp-device
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/tftp/server_interop.py

.PHONY: test-dynamic
test-dynamic: DynamicConsole.bin prom.mem
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/dynamic/check.py


.PHONY: test-json
test-json: compile.stamp
	$(MAKE) -C orp/tests test-json ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)"

.PHONY: test-math
test-math: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/math/check.py

.PHONY: test-texts
test-texts: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/texts/check.py

STRINGS_TARGET ?= risc5
.PHONY: test-strings
ifeq ($(STRINGS_TARGET),risc5)
test-strings: compile.stamp
endif
test-strings:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/strings/check.py "$(STRINGS_TARGET)"

BASE64_TARGET ?= risc5
.PHONY: test-base64
ifeq ($(BASE64_TARGET),risc5)
test-base64: compile.stamp
endif
test-base64:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/base64/check.py "$(BASE64_TARGET)"

.PHONY: test-reals
test-reals: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/reals/check.py

.PHONY: test-poshell
test-poshell: poshell
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/poshell/check.py

.PHONY: test-seditor
test-seditor: dynamic-shell prom.mem
	ORP="$(ORP)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/seditor/check.py

.PHONY: test-rtc
test-rtc: compile.stamp
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/rtc/check.py

.PHONY: collatz-bench test-collatz
collatz-bench: CollatzBench.bin

CollatzBench.bin: filesystem CollatzBench.Mod
	ORPRED="$(RISC5_ORPRED)" $(ORP) Compile CollatzBench.Mod/ash > collatz-compile.log
	cat collatz-compile.log
	! grep -E 'FAILED|error|not found' collatz-compile.log
	rm -f $@
	ORPRED="$(RISC5_ORPRED)" $(ORL) Link CollatzBench/i > collatz-link.log
	cat collatz-link.log
	! grep 'Link error' collatz-link.log
	test -s $@
	test "$$(wc -c < $@)" -le $$((112 * 1024))

test-collatz: CollatzBench.bin
	ORTOOL0="$(ORTOOL0)" $(PYTHON) orp/tests/test_collatz.py

# Separate output trees keep C/Thumbulator objects out of the RISC5 build.
CORTEXM_APP ?= ComsTime
CORTEXM_RUN_ARGS ?=

.PHONY: cortexm cortexm-run cortexm-test
ifneq ($(filter ComsTimeRR ComsTimeRR.Mod,$(CORTEXM_APP)),)
cortexm: $(COMSTIME_RR_FILES)
CORTEXM_SOURCE = $(COMSTIME_RR_SOURCE)/ComsTimeRR.Mod
CORTEXM_RUN_APP = ComsTimeRR
else
CORTEXM_SOURCE = $(CORTEXM_APP)
CORTEXM_RUN_APP = $(CORTEXM_APP)
endif

cortexm:
	./cortexm/build.sh "$(CORTEXM_SOURCE)"

cortexm-run: cortexm
	./cortexm/run.sh "$(CORTEXM_RUN_APP)" $(CORTEXM_RUN_ARGS)

cortexm-test:
	$(PYTHON) -B cortexm/tests/verify.py
	$(PYTHON) -B orp/tests/math/check.py cortexm
	$(PYTHON) -B orp/tests/reals/check.py cortexm

STACK_TARGET ?= cortexm
.PHONY: test-orpc-stack
test-orpc-stack:
	$(PYTHON) -B cortexm/tests/stack_check.py "$(STACK_TARGET)"

HOST_APP ?= ComsTime
HOST_TARGET ?= native
HOST_SHARED ?= 0
HOST_PLATFORM = $(if $(filter armv5te,$(HOST_TARGET)),host-armv5te,host)$(if $(filter 1,$(HOST_SHARED)),-shared)
HOST_OUTPUT ?= $(CURDIR)/build/$(HOST_PLATFORM)/$(basename $(notdir $(HOST_APP)))
HOST_EXEEXT ?= $(if $(filter native,$(HOST_TARGET)),$(if $(filter Windows_NT,$(OS)),.exe))

.PHONY: host host-run host-module host-test test-memshare-channel test-otlp-metrics
ifneq ($(filter ComsTimeRR ComsTimeRR.Mod,$(HOST_APP)),)
host: $(COMSTIME_RR_FILES)
HOST_SOURCE = $(COMSTIME_RR_SOURCE)/ComsTimeRR.Mod
else
HOST_SOURCE = $(HOST_APP)
endif

host:
	HOST_TARGET="$(HOST_TARGET)" HOST_SHARED="$(HOST_SHARED)" ./host/build.sh "$(HOST_SOURCE)" "$(HOST_OUTPUT)"

host-module: override HOST_SHARED = 1
host-module:
	@test -n "$(HOST_MODULE)" || { echo "Set HOST_MODULE to an Oberon module"; exit 1; }
	HOST_TARGET="$(HOST_TARGET)" ./host/build.sh --module "$(HOST_MODULE)" "$(HOST_OUTPUT)"

host-run: host
	"$(HOST_OUTPUT)/$(basename $(notdir $(HOST_APP)))$(HOST_EXEEXT)" $(HOST_RUN_ARGS)

host-test:
	$(PYTHON) -B host/tests/verify.py
	$(PYTHON) -B host/tests/shared_modules.py
	$(PYTHON) -B orp/tests/math/check.py host
	$(PYTHON) -B orp/tests/reals/check.py host

test-otlp-metrics:
	$(PYTHON) -B host/tests/otlp_metrics.py

TELEMETRY_TARGET ?= cortexm
.PHONY: test-telemetry
test-telemetry:
	ORP="$(ORP)" ORL="$(ORL)" ORTOOL0="$(ORTOOL0)" $(PYTHON) -B orp/tests/telemetry/check.py "$(TELEMETRY_TARGET)"

test-memshare-channel:
	$(PYTHON) -B orp/tests/memshare/interop.py
