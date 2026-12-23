.PHONY: check format-check lint test

# Everything CI runs. Step 2.3 picks the language; its formatter, linter,
# tests and coverage limits join these targets when `core` starts in step 3.1.
check: format-check lint test

format-check:
	./scripts/check-format.sh

lint:
	for file in scripts/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done

test:
	./tests/repository_test.sh
