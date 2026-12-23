APP = target/SkyedRust.app

.PHONY: app
app:
	MACOSX_DEPLOYMENT_TARGET=27.0 cargo build --release --locked
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/
	cp target/release/skyed-prototype-rust $(APP)/Contents/MacOS/
	codesign --force --sign - $(APP)
