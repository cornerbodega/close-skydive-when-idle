APP = build/IdleReview.app
BIN = $(APP)/Contents/MacOS/IdleReview
SDK_MAJOR = $(shell xcrun --sdk macosx --show-sdk-version | cut -d. -f1)
SWIFT_BASE = xcrun --sdk macosx swiftc -target $(shell uname -m)-apple-macosx26.0 -swift-version 6 -strict-concurrency=complete -warnings-as-errors
TAP_FLAG = $(shell if [ "$(SDK_MAJOR)" -ge 27 ]; then echo -DHAS_READ_ONLY_TAP; fi)
SWIFT = $(SWIFT_BASE) $(TAP_FLAG)

.PHONY: all test probe
all: $(BIN)
$(BIN): Sources/*.swift Info.plist Makefile
	@/bin/bash progress.sh 'Preparing the app bundle and validating Info.plist'
	mkdir -p $(APP)/Contents/MacOS
	plutil -lint Info.plist
	cp Info.plist $(APP)/Contents/
	@/bin/bash progress.sh 'Compiling Idle Review with Swift'
	$(SWIFT) -O Sources/*.swift -o $(BIN)
	@/bin/bash progress.sh 'Signing and verifying the local app'
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

test: all
	$(SWIFT) Sources/Idle.swift Sources/Microphone.swift Sources/Quit.swift Sources/Check.swift Tests/main.swift -o build/tests
	build/tests

probe: all
	$(BIN) --probe

.PHONY: try
try: all
	@echo 'Local preview starts stopped. Start Monitoring allows real Skydive quits.'
	open -n -g "$(APP)" --args --try

.PHONY: test-quit
test-quit:
	mkdir -p build/Disposable.app/Contents/MacOS
	cp Tests/Disposable/Info.plist build/Disposable.app/Contents/
	$(SWIFT) Tests/Disposable/main.swift -o build/Disposable.app/Contents/MacOS/Disposable
	codesign --force --sign - build/Disposable.app
	codesign --verify --strict build/Disposable.app
	$(SWIFT) -D DUMMY_QUIT_TEST Sources/Idle.swift Sources/Quit.swift Tests/GracefulQuit/main.swift -o build/test-quit
	build/test-quit

.PHONY: install stage test-install test-speech check check-compat test-identity test-menu source-zip
check: test test-speech test-quit test-install check-compat test-identity test-menu

test-menu:
	mkdir -p build
	$(SWIFT) Sources/Menu.swift Tests/Menu/main.swift -o build/test-menu
	build/test-menu

test-identity: all
	$(SWIFT) Sources/Idle.swift Sources/Quit.swift Sources/Identity.swift Tests/Identity/main.swift -o build/test-identity
	build/test-identity

source-zip:
	mkdir -p build
	git archive --format=zip --prefix=close-skydive-when-idle/ -o build/close-skydive-when-idle.zip HEAD
	unzip -tq build/close-skydive-when-idle.zip
	cd build && shasum -a 256 close-skydive-when-idle.zip > SHA256SUMS

check-compat: all
	$(SWIFT_BASE) -O Sources/*.swift -o build/compatibility-check
	xcrun vtool -show-build "$(BIN)" | grep -E 'minos 26\.0(\.0)?$$'
	@xcrun nm -u build/compatibility-check > build/compatibility-symbols.txt
	@if grep -Eq 'AVReadOnlyAudioPCMBuffer|installAudioTap' build/compatibility-symbols.txt; then echo "macOS 27 reference in fallback build"; exit 1; fi
	@echo 'PASS macOS 26 fallback has no dependency on the read-only tap'

test-install: all
	/bin/bash Tests/installer.sh

test-speech:
	mkdir -p build
	$(SWIFT) Sources/Idle.swift Sources/Microphone.swift Tests/SyntheticSpeech/main.swift -o build/test-speech
	@set -e; file="build/synthetic-$$$$.aiff"; trap 'rm -f "$$file"' EXIT; \
		say -r 145 -o "$$file" "Please keep the current application open while I am still speaking to you."; \
		build/test-speech "$$file"

.PHONY: start stop status update interval verify settings
export INTERVAL

settings:
	@/bin/bash control.sh settings

interval:
	@/bin/bash control.sh interval

verify:
	@/bin/bash control.sh verify

install:
	@/bin/bash progress.sh --run /bin/bash install.sh

update:
	@/bin/bash progress.sh --run /bin/bash install.sh --update

start:
	@/bin/bash control.sh start

stop: all
	@$(BIN) --stop-helper

status:
	@/bin/bash control.sh status

stage: all
	/bin/bash install.sh --stage
