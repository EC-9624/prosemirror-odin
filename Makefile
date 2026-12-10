.PHONY: test vet fmt fmt-check clean oracle differential coverage conformance conformance-headless

ODIN_FLAGS := -collection:pm=core
ODIN_TEST_FLAGS := -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true
ODIN_VET_FLAGS := -vet -strict-style -vet-tabs -vet-nil-deref -vet-uninitialized -vet-using-param
NATIVE_SUITES := model transform state commands schema_list history
CORE_PACKAGES := core/model core/transform core/state core/commands core/schema_list core/history core/schema_basic
FMT_DIRS := core examples tools conformance tests
VET_PACKAGES := $(CORE_PACKAGES) \
	examples/headless examples/custom-editor \
	tools/replay tools/replay/cmd \
	conformance/probe conformance/fixtures-test \
	tests/builders $(addprefix tests/,$(NATIVE_SUITES)) tests/regressions
CORE_SOURCES := $(wildcard core/*/*.odin)
NATIVE_TEST_FILES := $(foreach suite,$(NATIVE_SUITES),$(wildcard tests/$(suite)/*_test.odin))
.PHONY: $(addprefix test-,$(NATIVE_SUITES)) test-inventory test-fixtures

test: test-inventory $(addprefix test-,$(NATIVE_SUITES)) | build
	odin test tests/regressions $(ODIN_FLAGS) $(ODIN_TEST_FLAGS) -out:build/test-regressions

vet:
	@set -e; for pkg in $(VET_PACKAGES); do \
		odin check $$pkg $(ODIN_FLAGS) -no-entry-point $(ODIN_VET_FLAGS); \
	done
	@echo "Vet passed across $$(echo $(VET_PACKAGES) | wc -w | tr -d ' ') packages"

fmt:
	@command -v odinfmt >/dev/null || { echo "odinfmt not installed (see https://github.com/DanielGavin/ols)"; exit 1; }
	@set -e; for dir in $(FMT_DIRS); do \
		odinfmt -w $$dir; \
	done

fmt-check:
	@command -v odinfmt >/dev/null || { echo "odinfmt not installed (see https://github.com/DanielGavin/ols)"; exit 1; }
	@set -e; failed=0; \
	for f in $$(find $(FMT_DIRS) -name '*.odin' | sort); do \
		if ! odinfmt -stdin < "$$f" | diff -u "$$f" -; then \
			failed=1; \
		fi; \
	done; \
	exit $$failed

test-inventory:
	@awk -f tests/inventory.awk COVERAGE.md $(NATIVE_TEST_FILES)

test-fixtures: | build
	odin test conformance/fixtures-test $(ODIN_FLAGS) $(ODIN_TEST_FLAGS) -out:build/test-fixtures

$(addprefix test-,$(NATIVE_SUITES)): test-%: | build
	odin test tests/$* $(ODIN_FLAGS) $(ODIN_TEST_FLAGS) -out:build/test-$*

oracle:
	cd conformance && npm ci && npm run check

build/replay: $(CORE_SOURCES) $(wildcard tools/replay/*.odin tools/replay/cmd/*.odin) | build
	odin build tools/replay/cmd $(ODIN_FLAGS) -out:$@

differential: build/replay
	node conformance/differential.mjs

build/probe: $(CORE_SOURCES) $(wildcard conformance/probe/*.odin) | build
	odin build conformance/probe $(ODIN_FLAGS) -out:$@

coverage: build/replay build/probe
	node conformance/coverage.mjs

conformance: build/replay build/probe
	node conformance/coverage.mjs --strict

conformance-headless: build/replay build/probe
	node conformance/coverage.mjs --strict --headless

clean:
	rm -rf build

build:
	mkdir -p build
