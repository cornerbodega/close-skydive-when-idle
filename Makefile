APP = build/IdleReview.app
BIN = $(APP)/Contents/MacOS/IdleReview

.PHONY: all test probe
all: $(BIN)
$(BIN): Sources/*.swift Info.plist Makefile
	mkdir -p $(APP)/Contents/MacOS
	plutil -lint Info.plist
	cp Info.plist $(APP)/Contents/
	swiftc -swift-version 5 -O Sources/*.swift -o $(BIN)
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

test: all
	swiftc Sources/Idle.swift Sources/Microphone.swift Sources/Quit.swift Tests/main.swift -o build/tests
	build/tests

probe: all
	$(BIN) --probe

.PHONY: test-quit
test-quit:
	mkdir -p build/Disposable.app/Contents/MacOS
	cp Tests/Disposable/Info.plist build/Disposable.app/Contents/
	swiftc Tests/Disposable/main.swift -o build/Disposable.app/Contents/MacOS/Disposable
	codesign --force --sign - build/Disposable.app
	codesign --verify --strict build/Disposable.app
	swiftc -D DUMMY_QUIT_TEST Sources/Idle.swift Sources/Quit.swift Tests/GracefulQuit/main.swift -o build/test-quit
	build/test-quit

.PHONY: install stage
install: all
	/bin/bash install.sh

stage: all
	/bin/bash install.sh --stage
