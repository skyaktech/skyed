.PHONY: check format-check lint test testdata

# Where `make testdata` puts the sample files.
TESTDATA = testdata

# Everything CI runs. Step 2.3 picks the language; its formatter, linter,
# tests and coverage limits join these targets when `core` starts in step 3.1.
check: format-check lint test

format-check:
	./scripts/check-format.sh

lint:
	for file in scripts/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done

test:
	./tests/repository_test.sh
	/usr/bin/python3 tests/testdata_test.py

# Every run makes identical files, about 260 MB in total.
testdata:
	/usr/bin/python3 scripts/make-testdata.py "$(TESTDATA)"
