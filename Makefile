APP = build/IdleReview.app
BIN = $(APP)/Contents/MacOS/IdleReview
SWIFT = swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors

.PHONY: all test probe
all: $(BIN)
$(BIN): Sources/*.swift Info.plist Makefile
	mkdir -p $(APP)/Contents/MacOS
	plutil -lint Info.plist
	cp Info.plist $(APP)/Contents/
	$(SWIFT) -O Sources/*.swift -o $(BIN)
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

test: all
	$(SWIFT) Sources/Idle.swift Sources/Microphone.swift Sources/Quit.swift Tests/main.swift -o build/tests
	build/tests

probe: all
	$(BIN) --probe

.PHONY: try
try: all
	@echo 'Local run only. Keep Open starts on. Unchecking it allows real Skydive quits.'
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

.PHONY: install stage test-install test-speech check
check: test test-speech test-quit test-install

test-install: all
	/bin/bash Tests/installer.sh

test-speech:
	mkdir -p build
	$(SWIFT) Sources/Idle.swift Sources/Microphone.swift Tests/SyntheticSpeech/main.swift -o build/test-speech
	@set -e; file="build/synthetic-$$$$.aiff"; trap 'rm -f "$$file"' EXIT; \
		say -r 145 -o "$$file" "Please keep the current application open while I am still speaking to you."; \
		build/test-speech "$$file"

install: all
	/bin/bash install.sh

stage: all
	/bin/bash install.sh --stage
