.PHONY: app bench check format-check lint test test-app test-bench test-cli test-core test-repository testdata

# Where `make testdata` puts the sample files.
TESTDATA = testdata

# Everything CI runs.
check: format-check lint test

format-check:
	./scripts/check-format.sh
	swift format lint --strict --recursive app bench cli core

lint:
	for file in app/*.sh scripts/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done

test: test-repository test-core test-cli test-bench test-app

test-repository:
	./tests/repository_test.sh
	/usr/bin/python3 tests/testdata_test.py
	/usr/bin/python3 tests/coverage_test.py

# Loads every sample file, so it makes them first.
test-core: testdata
	swift test --package-path core --enable-code-coverage --parallel
	./scripts/check-coverage.py "$$(swift test --package-path core --show-codecov-path)"

test-cli:
	swift test --package-path cli

# Every run makes identical files, about 260 MB in total.
testdata:
	/usr/bin/python3 scripts/make-testdata.py "$(TESTDATA)"

# Each test launches its own copy of a small app and mostly waits, so they can overlap.
test-bench:
	swift test --package-path bench --parallel

# Builds app/.build/Skyed.app.
app:
	./app/build.sh

# Each test launches its own copy of the real app, in the background. Some open sample files.
# The ones with big files and long lines run after the others, because each would slow down the rest.
test-app: testdata
	swift test --package-path app --only-use-versions-from-resolved-file --skip 'BigFilesTests|LongLinesTests'
	swift test --package-path app --only-use-versions-from-resolved-file --filter BigFilesTests
	swift test --package-path app --only-use-versions-from-resolved-file --filter LongLinesTests

# make bench APP="/Applications/CotEditor.app" FILE=some.rs ARGS="--json report.json"
bench:
	@test -n "$(APP)" || { echo 'usage: make bench APP=<app> [FILE=<file>] [ARGS=<options>]' >&2; exit 2; }
	swift build --package-path bench -c release --product bench
	bench/.build/release/bench run "$(APP)" $(if $(FILE),--file "$(FILE)") $(ARGS)
