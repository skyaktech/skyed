.PHONY: app bench check download format-check fuzz fuzzer lint mutate release tap test test-app test-app-big test-app-most test-bench test-cli test-core test-fuzz \
	test-repository testdata

# Where `make testdata` puts the sample files.
TESTDATA = testdata

# Everything CI runs, but there several Macs share the work.
check: format-check lint test

format-check:
	./scripts/check-format.sh
	swift format lint --strict --recursive app bench cli core

lint:
	for file in app/*.sh scripts/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done

test: test-repository test-core test-fuzz test-cli test-bench test-app

test-repository:
	./tests/repository_test.sh
	/usr/bin/python3 tests/testdata_test.py
	/usr/bin/python3 tests/coverage_test.py
	/usr/bin/python3 tests/mutate_test.py
	/usr/bin/python3 tests/project_page_test.py
	/usr/bin/python3 tests/release_test.py
	/usr/bin/python3 tests/homebrew_test.py
	/usr/bin/python3 tests/ci_test.py

# Loads every sample file, so it makes them first. Only Swift lines count toward
# SkyedCore coverage. Mapping the C parsers too adds nearly 4 GB to the report.
test-core: testdata
	swift test --package-path core --enable-code-coverage -Xcc -fno-coverage-mapping --parallel
	./scripts/check-coverage.py "$$(swift test --package-path core --show-codecov-path)"

# Tries random files for a few seconds only. `make fuzz` does it for longer.
test-fuzz: fuzzer
	/usr/bin/python3 tests/fuzz_test.py $(FUZZER)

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

# make download VERSION=1.2.3
# Builds app/.build/Skyed-1.2.3.zip, but not signed.
download:
	./scripts/make-download.sh "$(VERSION)"

# make release VERSION=1.2.3
# Uploads a signed download as a draft. Only for maintainers, see CONTRIBUTING.md.
release:
	./scripts/draft-release.sh "$(VERSION)"

# make tap VERSION=1.2.3
# Has Homebrew install that version from now on. Only for maintainers, after publishing it.
tap:
	./scripts/update-tap.sh "$(VERSION)"

# Each test launches its own copy of the real app, in the background. Some open sample files.
# The ones that minimize windows run first, because they fail if the Mac is too busy. The ones with big files
# and long lines run after the others, because each would slow down the rest.
test-app: test-app-most test-app-big

test-app-most: testdata
	swift test --package-path app --only-use-versions-from-resolved-file --filter MinimizeTests
	swift test --package-path app --only-use-versions-from-resolved-file --skip 'MinimizeTests|BigFilesTests|LongLinesTests'

test-app-big: testdata
	swift test --package-path app --only-use-versions-from-resolved-file --filter BigFilesTests
	swift test --package-path app --only-use-versions-from-resolved-file --filter LongLinesTests

# make bench APP="/Applications/CotEditor.app" FILE=some.rs ARGS="--json report.json"
bench:
	@test -n "$(APP)" || { echo 'usage: make bench APP=<app> [FILE=<file>] [ARGS=<options>]' >&2; exit 2; }
	swift build --package-path bench -c release --product bench
	bench/.build/release/bench run "$(APP)" $(if $(FILE),--file "$(FILE)") $(ARGS)

FUZZER = core/.build/fuzz/release/Fuzz
SECONDS = 600

# Optimized, as Skyed is. It stops when memory is used wrongly, and it sees which code an input reaches.
fuzzer:
	swift build --package-path core -c release --scratch-path core/.build/fuzz --product Fuzz \
		--sanitize address -Xswiftc -sanitize-coverage=edge,trace-pc-guard

# make fuzz SECONDS=3600
# Feeds random input to loading, saving and find, all three at once, for 10 minutes or as long as you say.
# Run it after changing one of them.
# If it finds a crash, `$(FUZZER) load core/.build/fuzz/load.input` repeats it.
fuzz: fuzzer
	@for target in load save find; do \
		$(FUZZER) $$target core/.build/fuzz/$$target.input $(SECONDS) & pids="$$pids $$!"; \
	done; \
	for pid in $$pids; do wait $$pid || failed=1; done; \
	[ -z "$$failed" ] || { echo "Found a crash. Its input is in core/.build/fuzz." >&2; exit 1; }

# Breaks the loading and saving code in hundreds of ways. Fails if no test notices one of them, unless
# core/Tests/explained-mutations.txt says why. Run it after changing that code or its tests.
mutate: testdata
	./scripts/mutate.py
