# Lệnh thường dùng. Chạy `make` để xem danh sách.
DERIVED := .build/DerivedData
XCB := xcodebuild -workspace Nodal.xcworkspace -derivedDataPath $(DERIVED) -allowProvisioningUpdates

.PHONY: help test test-xcode deps mac ios open clean

help:
	@echo "make test   — chạy test của cả 3 package (swift test)"
	@echo "make test-xcode — chạy cùng bộ test qua scheme NodalMac (như CI)"
	@echo "make deps   — kiểm tra quy tắc phụ thuộc giữa các tầng"
	@echo "make mac    — build app macOS"
	@echo "make ios    — build app iOS/iPadOS (Simulator)"
	@echo "make open   — mở workspace trong Xcode"

test:
	@for p in Core Engine UI; do echo "▸ $$p"; (cd Packages/$$p && swift test) || exit 1; done

test-xcode:
	$(XCB) -scheme NodalMac test

deps:
	@Tools/check-dependencies.sh

mac:
	$(XCB) -scheme NodalMac -configuration Debug build

ios:
	$(XCB) -scheme NodalMobile -configuration Debug -destination 'generic/platform=iOS Simulator' build

open:
	open Nodal.xcworkspace

clean:
	rm -rf .build Packages/*/.build
