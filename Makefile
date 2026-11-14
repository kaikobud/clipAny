# clipAny developer entry points (architecture §12.1).
# Locally, a non-16 Xcode needs CLIPANY_ALLOW_ANY_XCODE=1 (ADR-0012 §3), e.g.
#   CLIPANY_ALLOW_ANY_XCODE=1 make bootstrap generate lint build test
#   CLIPANY_ALLOW_ANY_XCODE=1 make ci
# Works with the GNU Make 3.81 that ships with macOS.

SHELL := /bin/bash
.DEFAULT_GOAL := build

ROOT := $(CURDIR)
export PATH := $(ROOT)/.tools/bin:$(PATH)

# The pinned tool from .tools/bin when bootstrapped, else the one on PATH. Make 3.81
# runs simple recipe lines without a shell, so it must get an explicit path.
tool = $(if $(wildcard $(ROOT)/.tools/bin/$(1)),$(ROOT)/.tools/bin/$(1),$(1))

PACKAGE := Packages/ClipAnyKit
DESTINATION := platform=macOS,arch=arm64
# Outside the checkout on purpose: when the repository lives in a TCC-protected
# folder (~/Documents), the ad-hoc signed XCUITest runner blocks on a privacy
# prompt while loading the app from there. Override with CLIPANY_DERIVED_DATA.
DERIVED_DATA := $(or $(CLIPANY_DERIVED_DATA),$(HOME)/Library/Developer/Xcode/DerivedData/clipAny)
XCODEBUILD_FLAGS := -scheme clipAny -destination '$(DESTINATION)' -derivedDataPath '$(DERIVED_DATA)'

# Selects Xcode (scripts/select-xcode.sh) and exports DEVELOPER_DIR for the recipe.
WITH_XCODE := DEVELOPER_DIR="$$(scripts/select-xcode.sh)" && export DEVELOPER_DIR &&

.PHONY: bootstrap generate lint format build test coverage perf ci clean

bootstrap: ## Install the pinned XcodeGen, SwiftLint, SwiftFormat and actionlint into .tools/bin
	scripts/bootstrap.sh

generate: ## Generate clipAny.xcodeproj from project.yml
	$(call tool,xcodegen) generate

lint: ## swiftlint --strict and swiftformat --lint
	$(WITH_XCODE) scripts/lint.sh

format: ## Apply SwiftFormat
	$(call tool,swiftformat) .

build: generate ## swift build (package) and xcodebuild build (app)
	$(WITH_XCODE) swift build --package-path $(PACKAGE) && \
		xcodebuild $(XCODEBUILD_FLAGS) build -quiet

test: generate ## swift test (package), then the Unit test plan (app)
	$(WITH_XCODE) swift test --package-path $(PACKAGE) && \
		xcodebuild $(XCODEBUILD_FLAGS) -testPlan Unit test -quiet

coverage: ## Package tests with coverage, then a per-file line-coverage report
	$(WITH_XCODE) swift test --package-path $(PACKAGE) --enable-code-coverage && \
		codecov="$$(dirname "$$(swift test --package-path $(PACKAGE) --show-codecov-path)")" && \
		objects=() && for bundle in "$$codecov"/../*.xctest; do \
			objects+=(-object "$$bundle/Contents/MacOS/$$(basename "$$bundle" .xctest)"); done && \
		xcrun llvm-cov report "$${objects[@]}" -instr-profile "$$codecov/default.profdata" \
			-ignore-filename-regex '(\.build|/Tests/)'

perf: generate ## The Performance test plan (scheme clipAny-Perf)
	$(WITH_XCODE) xcodebuild -scheme clipAny-Perf -destination '$(DESTINATION)' \
		-derivedDataPath '$(DERIVED_DATA)' -testPlan Performance test -quiet

ci: ## The exact CI step sequence (scripts/ci-local.sh, same steps as .github/workflows/ci.yml)
	scripts/ci-local.sh

clean: ## Remove build output (keeps .tools)
	rm -rf .build $(PACKAGE)/.build clipAny.xcodeproj TestResults.xcresult coverage.lcov coverage-summary.txt
