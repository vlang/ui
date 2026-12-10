V ?= v

.PHONY: test ide check-ide examples examples-custom screenshot check-macos check-ios check-android check-linux check-windows check-custom-macos check-custom-windows check-custom check-backends c-api c-example c-test c-smoke

# Optional: C_API_FLAGS='-d ui2_custom_rendering'
c-api:
	$(V) run c/build.vsh library $(C_API_FLAGS)

c-example:
	$(V) run c/build.vsh example $(C_API_FLAGS)

c-test:
	$(V) run c/build.vsh test $(C_API_FLAGS)

c-smoke:
	$(V) run c/build.vsh smoke $(C_API_FLAGS)

test:
	$(V) test .

ide:
	$(V) run ide

check-ide:
	$(V) -check ide

examples:
	$(V) run examples/build_examples.vsh

examples-custom:
	$(V) run examples/build_examples.vsh -d ui2_custom_rendering

# Writes one frame of a custom-rendered example to a PNG, e.g.
#   make screenshot EXAMPLE=message
screenshot:
	$(V) run examples/screenshot_example.vsh $(EXAMPLE)

check-macos:
	$(V) -shared -os macos -check .

check-ios:
	$(V) -enable-globals -shared -os ios -check .

check-android:
	$(V) -shared -os android -check .

check-linux:
	$(V) -shared -os linux -check .
	$(V) -os linux -check core/ui_linux_test.v

check-windows:
	$(V) -enable-globals -shared -os windows -check .
	$(V) -enable-globals -os windows -check windows/ui_windows_test.v

check-custom-macos:
	$(V) -d ui2_custom_rendering -shared -os macos -check .
	$(V) -d ui2_custom_rendering -os macos -check core/ui_custom_test.v

check-custom-windows:
	$(V) -d ui2_custom_rendering -shared -os windows -check .
	$(V) -d ui2_custom_rendering -os windows -check core/ui_custom_test.v

check-custom: check-custom-macos check-custom-windows

check-backends: check-macos check-ios check-android check-linux check-windows check-custom
