# Compare identities, not aggregate pass counts. COVERAGE.md's inventory is
# recorded from upstream's test registration, including generated case names.
function error(message) {
	print message > "/dev/stderr"
	errors++
}

FILENAME == ARGV[1] {
	if ($0 !~ /^- (verified|failing|unsupported): `/) next
	split($0, parts, "`")
	path = parts[2]
	if (path == "model/test/test-dom.ts") next
	title = $0
	sub(/^.*` — /, "", title)
	sub(/ \[step replay: [^]]*\]$/, "", title)
	id = path " — " title
	if (id in required) error("Duplicate upstream case: " id)
	required[id] = 1
	total++
	next
}

FNR == 1 { source = "" }

/^\/\/ Upstream: / {
	source = substr($0, length("// Upstream: ") + 1)
	next
}

/^\/\/ Case: / {
	id = source " — " substr($0, length("// Case: ") + 1)
	if (!(id in required)) error(FILENAME ": unknown upstream case: " id)
	if (id in seen) error(FILENAME ": duplicate of " seen[id] ": " id)
	seen[id] = FILENAME
	if (getline <= 0 || $0 != "@(test)") {
		error(FILENAME ": missing @(test) after " id)
	}
	if (getline <= 0 || $0 !~ /^[a-zA-Z0-9_]+ :: proc\(t: \^testing.T\) \{$/) {
		error(FILENAME ": missing test procedure after " id)
	}
	count++
	next
}
/^@\(test\)/ { error(FILENAME ":" FNR ": no upstream case for test") }

END {
	for (id in required) {
		if (!(id in seen)) error("Missing native test: " id)
	}
	if (total != 703) error("Expected 703 pinned headless cases; found " total)
	if (errors) exit 1
	printf "Native case inventory: %d/%d unique headless counterparts\n", count, total
}
