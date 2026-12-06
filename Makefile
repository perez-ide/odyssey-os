PYTHON ?= python3
DIST_DIR := dist
BUILD_DIR := build
MODEL_PATH ?= $(if $(wildcard models/Qwen3-4B-Q4_K_M.gguf),models/Qwen3-4B-Q4_K_M.gguf,models/Qwen3-1.7B-Q4_K_M.gguf)

.PHONY: test daemon-dev daemon-live llama-dev llama-dev-vm smoke-live eval-live vm-build vm-install vm-run vm-live-iso mac-app mac-app-portable mac-app-intel mac-app-intel-portable deb iso clean

test:
	PYTHONPATH=ai-daemon $(PYTHON) -m unittest discover -s ai-daemon/tests -v

daemon-dev:
	PYTHONPATH=ai-daemon $(PYTHON) -m odyssey_daemon.server --dry-run --port 11435

llama-dev:
	llama-server --model $(MODEL_PATH) --host 127.0.0.1 --port 8080 --ctx-size 8192 --jinja

llama-dev-vm:
	llama-server --model $(MODEL_PATH) --host 0.0.0.0 --port 8080 --ctx-size 8192 --jinja

daemon-live:
	ODYSSEY_AUDIT_LOG=./build/audit.jsonl PYTHONPATH=ai-daemon $(PYTHON) -m odyssey_daemon.server --port 11435

smoke-live:
	$(PYTHON) ai-daemon/scripts/smoke_live.py

eval-live:
	$(PYTHON) ai-daemon/scripts/eval_live.py

vm-build:
	mkdir -p $(BUILD_DIR)
	swiftc -O desktop/vm-macos/OdysseyVM.swift -o $(BUILD_DIR)/odyssey-vm
	codesign -s - --entitlements desktop/vm-macos/entitlements.plist --force $(BUILD_DIR)/odyssey-vm

vm-install: vm-build
	./$(BUILD_DIR)/odyssey-vm --install

vm-run: vm-build
	./$(BUILD_DIR)/odyssey-vm

vm-live-iso: vm-build
	@test -n "$(ISO)" || { echo "Usage: make vm-live-iso ISO=path/to/image.iso"; exit 1; }
	./$(BUILD_DIR)/odyssey-vm --live-iso "$(ISO)"

mac-app:
	./desktop/vm-macos/build-macos-app.sh

mac-app-portable:
	./desktop/vm-macos/build-macos-app.sh --portable

mac-app-intel:
	./desktop/vm-macos/build-macos-app.sh --arch x86_64

mac-app-intel-portable:
	./desktop/vm-macos/build-macos-app.sh --portable --arch x86_64

deb:
	@command -v nfpm >/dev/null 2>&1 || { echo "nfpm is required to build .deb packages (https://nfpm.goreleaser.com)"; exit 1; }
	mkdir -p $(DIST_DIR)
	nfpm package --config packaging/nfpm-daemon.yaml --packager deb --target $(DIST_DIR)/
	nfpm package --config packaging/nfpm-ui.yaml --packager deb --target $(DIST_DIR)/
	nfpm package --config packaging/nfpm-desktop.yaml --packager deb --target $(DIST_DIR)/

iso:
	./image/build-iso.sh

clean:
	rm -rf $(BUILD_DIR) $(DIST_DIR) live-build-work
	find ai-daemon -type d -name "__pycache__" -exec rm -rf {} +
