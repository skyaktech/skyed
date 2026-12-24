.PHONY: bench check format-check lint test test-bench test-core test-repository testdata

# Where `make testdata` puts the sample files.
TESTDATA = testdata

# Everything CI runs.
check: format-check lint test

format-check:
	./scripts/check-format.sh
	swift format lint --strict --recursive bench core

lint:
	for file in scripts/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done

test: test-repository test-core test-bench

test-repository:
	./tests/repository_test.sh
	/usr/bin/python3 tests/testdata_test.py
	/usr/bin/python3 tests/coverage_test.py

# Loads every sample file, so it makes them first.
test-core: testdata
	swift test --package-path core --enable-code-coverage --parallel
	./scripts/check-coverage.py "$$(swift test --package-path core --show-codecov-path)"

# Every run makes identical files, about 260 MB in total.
testdata:
	/usr/bin/python3 scripts/make-testdata.py "$(TESTDATA)"

# Each test launches its own copy of a small app and mostly waits, so they can overlap.
test-bench:
	swift test --package-path bench --parallel

# make bench APP="/Applications/CotEditor.app" FILE=some.rs ARGS="--json report.json"
bench:
	@test -n "$(APP)" || { echo 'usage: make bench APP=<app> [FILE=<file>] [ARGS=<options>]' >&2; exit 2; }
	swift build --package-path bench -c release --product bench
	bench/.build/release/bench run "$(APP)" $(if $(FILE),--file "$(FILE)") $(ARGS)
