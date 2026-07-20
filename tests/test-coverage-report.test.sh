#!/usr/bin/env bash

set -u

script_path=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/test-coverage-report.sh
schema_path=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/schemas/test-coverage-report.v1.schema.json
tests_run=0
tests_failed=0

fail() {
  printf 'not ok - %s\n' "$1"
  tests_failed=$((tests_failed + 1))
}

pass() {
  printf 'ok - %s\n' "$1"
}

is_canonical_report() {
  jq -e '
    keys == ["coverage","coverageTool","generatedAt","project","schemaVersion","source"] and
    .schemaVersion == 1 and
    (.generatedAt | type) == "string" and
    (.project | keys) == ["commit","name"] and
    (.coverageTool | keys) == ["format","name"] and
    (.coverage | keys) == ["files","status","summary"] and
    (.coverage.summary | keys) == ["branches","functions","lines","statements"] and
    (.coverage.files | type) == "array" and
    (.source | keys) == ["format","raw"] and
    (.source.raw | type) == "string"
  ' "$1" >/dev/null
}

create_fixture() {
  fixture=$(mktemp -d "${TMPDIR:-/tmp}/test-coverage-report-test.XXXXXX")
  mkdir -p "$fixture/bin"

  cat > "$fixture/bin/git" <<'EOF'
#!/bin/sh
printf '%s\n' 'abc123'
EOF
  chmod +x "$fixture/bin/git"
}

json_summary_fixture() {
  cat <<'EOF'
{
  "total": {
    "lines": {"total":100,"covered":80,"skipped":0,"pct":80},
    "statements": {"total":100,"covered":80,"skipped":0,"pct":80},
    "functions": {"total":20,"covered":18,"skipped":0,"pct":90},
    "branches": {"total":40,"covered":30,"skipped":0,"pct":75}
  },
  "src/index.js": {
    "lines": {"total":10,"covered":8,"skipped":0,"pct":80},
    "statements": {"total":10,"covered":8,"skipped":0,"pct":80},
    "functions": {"total":2,"covered":2,"skipped":0,"pct":100},
    "branches": {"total":4,"covered":3,"skipped":0,"pct":75}
  }
}
EOF
}

test_has_valid_bash_syntax() {
  tests_run=$((tests_run + 1))

  if bash -n "$script_path"; then
    pass 'has valid Bash syntax'
  else
    fail 'has valid Bash syntax'
  fi
}

test_defines_the_canonical_schema() {
  tests_run=$((tests_run + 1))

  if ! jq -e '
    .["$schema"] == "https://json-schema.org/draft/2020-12/schema" and
    .["$id"] == "urn:bash-scripts:test-coverage-report:v1" and
    .additionalProperties == false and
    .required == ["schemaVersion","generatedAt","project","coverageTool","coverage","source"] and
    .properties.schemaVersion.const == 1 and
    .properties.coverageTool.properties.name.enum == ["jest","vitest","nyc","c8","lcov"]
  ' "$schema_path" >/dev/null 2>&1; then
    fail 'defines the canonical JSON Schema v1'
  else
    pass 'defines the canonical JSON Schema v1'
  fi
}

test_requires_tool() {
  tests_run=$((tests_run + 1))

  output=$("$script_path" 2>&1)
  status=$?

  if [ "$status" -ne 1 ] || [[ "$output" != *'Error: coverage tool is required (jest, vitest, nyc, c8, or lcov).'* ]]; then
    fail 'requires a supported coverage tool in English'
  else
    pass 'requires a supported coverage tool in English'
  fi
}

test_requires_report_name() {
  tests_run=$((tests_run + 1))

  output=$("$script_path" jest 2>&1)
  status=$?

  if [ "$status" -ne 1 ] || [[ "$output" != *'Error: report name is required.'* ]]; then
    fail 'requires a report name in English'
  else
    pass 'requires a report name in English'
  fi
}

test_requires_input_file() {
  tests_run=$((tests_run + 1))

  output=$("$script_path" jest security 2>&1)
  status=$?

  if [ "$status" -ne 1 ] || [[ "$output" != *'Error: input file is required.'* ]]; then
    fail 'requires an input file in English'
  else
    pass 'requires an input file in English'
  fi
}

test_rejects_unsupported_tool() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  json_summary_fixture > "$fixture/coverage-summary.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" unsupported security coverage-summary.json 2>&1)
  status=$?

  if [ "$status" -eq 0 ] || [[ "$output" != *'Error: unsupported coverage tool "unsupported".'* ]]; then
    fail 'rejects unsupported coverage tools'
  else
    pass 'rejects unsupported coverage tools'
  fi

  rm -rf -- "$fixture"
}

test_rejects_invalid_package_json() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{invalid json' > "$fixture/package.json"
  json_summary_fixture > "$fixture/coverage-summary.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" jest security coverage-summary.json 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid package.json'
  elif [[ "$output" != *'Error: package.json is not valid JSON.'* ]]; then
    fail 'rejects invalid package.json with a clear message'
  elif [ -e "$fixture/security--test-coverage.json" ]; then
    fail 'does not create a report for invalid package.json'
  else
    pass 'rejects invalid package.json'
  fi

  rm -rf -- "$fixture"
}

test_rejects_missing_input_file() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" jest security missing.json 2>&1)
  status=$?

  if [ "$status" -eq 0 ] || [[ "$output" != *'does not exist or is not readable'* ]]; then
    fail 'rejects a missing input file'
  else
    pass 'rejects a missing input file'
  fi

  rm -rf -- "$fixture"
}

test_generates_a_valid_report_for() {
  tool=$1
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  json_summary_fixture > "$fixture/coverage-summary.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" "$tool" security coverage-summary.json 2>&1)
  status=$?
  report_file="$fixture/security--test-coverage.json"

  if [ "$status" -ne 0 ] || [ ! -s "$report_file" ]; then
    fail "generates a report for $tool"
  elif ! is_canonical_report "$report_file"; then
    fail "generates the canonical v1 shape for $tool"
  elif ! jq -e --arg tool "$tool" '
    .schemaVersion == 1 and
    .project == {"name":"fixture","commit":"abc123"} and
    .coverageTool == {"name":$tool,"format":"json-summary"} and
    .coverage.status == "completed" and
    .coverage.summary.lines == {"total":100,"covered":80,"skipped":0,"pct":80} and
    .coverage.files == [{
      "path":"src/index.js",
      "lines":{"total":10,"covered":8,"skipped":0,"pct":80},
      "statements":{"total":10,"covered":8,"skipped":0,"pct":80},
      "functions":{"total":2,"covered":2,"skipped":0,"pct":100},
      "branches":{"total":4,"covered":3,"skipped":0,"pct":75}
    }] and
    (.source.raw | fromjson | .total.lines.total) == 100
  ' "$report_file" >/dev/null; then
    fail "generates the canonical v1 report for $tool"
  elif [[ "$output" != *'Report saved to: security--test-coverage.json'* ]]; then
    fail "reports progress in English for $tool"
  else
    pass "generates the canonical v1 report for $tool"
  fi

  rm -rf -- "$fixture"
}

test_generates_a_valid_report_for_jest() {
  test_generates_a_valid_report_for jest
}

test_generates_a_valid_report_for_vitest() {
  test_generates_a_valid_report_for vitest
}

test_generates_a_valid_report_for_nyc() {
  test_generates_a_valid_report_for nyc
}

test_generates_a_valid_report_for_c8() {
  test_generates_a_valid_report_for c8
}

test_handles_unknown_pct() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  cat > "$fixture/coverage-summary.json" <<'EOF'
{
  "total": {
    "lines": {"total":0,"covered":0,"skipped":0,"pct":"Unknown"},
    "statements": {"total":0,"covered":0,"skipped":0,"pct":"Unknown"},
    "functions": {"total":0,"covered":0,"skipped":0,"pct":"Unknown"},
    "branches": {"total":0,"covered":0,"skipped":0,"pct":"Unknown"}
  }
}
EOF

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" jest security coverage-summary.json 2>&1)
  status=$?
  report_file="$fixture/security--test-coverage.json"

  if [ "$status" -ne 0 ]; then
    fail 'handles an Unknown pct'
  elif ! jq -e '.coverage.summary.lines.pct == null and .coverage.files == []' "$report_file" >/dev/null; then
    fail 'normalizes an Unknown pct to null'
  else
    pass 'normalizes an Unknown pct to null'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_lcov_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  cat > "$fixture/lcov.info" <<'EOF'
TN:
SF:src/index.js
FNF:2
FNH:1
LF:10
LH:8
BRF:4
BRH:3
end_of_record
SF:src/util.js
FNF:0
FNH:0
LF:5
LH:0
BRF:0
BRH:0
end_of_record
EOF

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" lcov security lcov.info 2>&1)
  status=$?
  report_file="$fixture/security--test-coverage.json"

  if [ "$status" -ne 0 ]; then
    fail 'generates a canonical report for lcov'
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for lcov'
  elif ! jq -e '
    .coverageTool == {"name":"lcov","format":"lcov"} and
    .coverage.summary.lines == {"total":15,"covered":8,"skipped":null,"pct":53.33} and
    .coverage.summary.statements == null and
    .coverage.summary.functions == {"total":2,"covered":1,"skipped":null,"pct":50} and
    .coverage.summary.branches == {"total":4,"covered":3,"skipped":null,"pct":75} and
    (.coverage.files | length) == 2 and
    .coverage.files[0] == {
      "path":"src/index.js",
      "lines":{"total":10,"covered":8,"skipped":null,"pct":80},
      "statements":null,
      "functions":{"total":2,"covered":1,"skipped":null,"pct":50},
      "branches":{"total":4,"covered":3,"skipped":null,"pct":75}
    } and
    .coverage.files[1] == {
      "path":"src/util.js",
      "lines":{"total":5,"covered":0,"skipped":null,"pct":0},
      "statements":null,
      "functions":{"total":0,"covered":0,"skipped":null,"pct":null},
      "branches":{"total":0,"covered":0,"skipped":null,"pct":null}
    } and
    .source.format == "lcov"
  ' "$report_file" >/dev/null; then
    fail 'normalizes lcov into the canonical v1 structure'
  else
    pass 'normalizes lcov into the canonical v1 structure'
  fi

  rm -rf -- "$fixture"
}

test_rejects_invalid_json_summary() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  printf '%s\n' 'not-json' > "$fixture/coverage-summary.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" jest security coverage-summary.json 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid coverage summary JSON'
  elif [[ "$output" != *'Error: jest coverage summary is not valid JSON.'* ]]; then
    fail 'explains invalid coverage summary JSON in English'
  elif [ -e "$fixture/security--test-coverage.json" ]; then
    fail 'does not create a report for invalid coverage summary JSON'
  else
    pass 'rejects invalid coverage summary JSON'
  fi

  rm -rf -- "$fixture"
}

test_rejects_missing_total_key() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  printf '%s\n' '{"src/index.js":{"lines":{"total":1,"covered":1,"skipped":0,"pct":100}}}' > "$fixture/coverage-summary.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" jest security coverage-summary.json 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects a coverage summary without a total entry'
  elif [[ "$output" != *'Error: jest coverage summary is missing a "total" entry.'* ]]; then
    fail 'explains the missing total entry in English'
  elif [ -e "$fixture/security--test-coverage.json" ]; then
    fail 'does not create a report for a missing total entry'
  else
    pass 'rejects a coverage summary without a total entry'
  fi

  rm -rf -- "$fixture"
}

test_rejects_empty_lcov_file() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"
  printf '%s\n' '' > "$fixture/lcov.info"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" lcov security lcov.info 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects an empty lcov file'
  elif [[ "$output" != *'Error: lcov file does not contain any records.'* ]]; then
    fail 'explains the empty lcov file in English'
  elif [ -e "$fixture/security--test-coverage.json" ]; then
    fail 'does not create a report for an empty lcov file'
  else
    pass 'rejects an empty lcov file'
  fi

  rm -rf -- "$fixture"
}

test_has_valid_bash_syntax
test_defines_the_canonical_schema
test_requires_tool
test_requires_report_name
test_requires_input_file
test_rejects_unsupported_tool
test_rejects_invalid_package_json
test_rejects_missing_input_file
test_generates_a_valid_report_for_jest
test_generates_a_valid_report_for_vitest
test_generates_a_valid_report_for_nyc
test_generates_a_valid_report_for_c8
test_handles_unknown_pct
test_normalizes_lcov_report
test_rejects_invalid_json_summary
test_rejects_missing_total_key
test_rejects_empty_lcov_file

printf '\n%d test(s), %d failure(s)\n' "$tests_run" "$tests_failed"
exit "$tests_failed"
