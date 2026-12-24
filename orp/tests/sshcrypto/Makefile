ORP ?= ORP
ORL ?= ORL
ORTOOL0 ?= ORTool0
.PHONY: test clean
test:
	cp ../../../*.smb ../../../*.rsc .
	$(ORP) Compile SSHCryptoTest.Mod/as SSHCryptoCoop.Mod/as AESCTRTest.Mod/as > compile.log
	cat compile.log
	! grep -E 'FAILED|error|not found' compile.log
	@set -e; for name in SSHCryptoTest SSHCryptoCoop AESCTRTest; do \
	  flags=; if test "$$name" = SSHCryptoCoop; then flags=/i; fi; \
	  rm -f "$$name.bin"; \
	  $(ORL) Link "$$name$$flags" > "$$name-link.log"; \
	  ! grep 'Link error' "$$name-link.log"; \
	  test -s "$$name.bin"; \
	  $(ORTOOL0) Execute "$$name.bin$$flags" > "$$name.log"; \
	  cat "$$name.log"; \
	  grep "$$name PASS" "$$name.log"; \
	  ! grep 'TRAP' "$$name.log"; \
	done
clean:
	rm -f *.smb *.rsc *.pos *.bin *.lst *.log Oberon.Log
