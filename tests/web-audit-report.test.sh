#!/usr/bin/env bash

set -u

script_path=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/web-audit-report.sh
tests_run=0
tests_failed=0

fail() {
  printf 'not ok - %s\n' "$1"
  tests_failed=$((tests_failed + 1))
}

pass() {
  printf 'ok - %s\n' "$1"
}

create_fixture() {
  fixture=$(mktemp -d "${TMPDIR:-/tmp}/web-audit-report-test.XXXXXX")
  mkdir -p "$fixture/bin"

  cat > "$fixture/bin/git" <<'EOF'
#!/bin/sh
printf '%s\n' 'abc123'
EOF

  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' '{"metadata":{"vulnerabilities":{"total":0}}}' ;;
  outdated) printf '%s\n' '{}' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF

  chmod +x "$fixture/bin/git" "$fixture/bin/npm"
}

test_has_valid_bash_syntax() {
  tests_run=$((tests_run + 1))

  if bash -n "$script_path"; then
    pass 'has valid Bash syntax'
  else
    fail 'has valid Bash syntax'
  fi
}

test_rejects_invalid_package_json() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{invalid json' > "$fixture/package.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm report 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid package.json'
  elif [[ "$output" != *'Error: package.json is not valid JSON.'* ]]; then
    fail 'rejects invalid package.json with a clear message'
  elif [ -e "$fixture/report--web-audit.json" ]; then
    fail 'does not create a report for invalid package.json'
  else
    pass 'rejects invalid package.json'
  fi

  rm -rf -- "$fixture"
}

test_requires_runtime() {
  tests_run=$((tests_run + 1))

  output=$("$script_path" 2>&1)
  status=$?

  if [ "$status" -ne 1 ] || [[ "$output" != *'Error: runtime is required (npm, yarn, pnpm, or bun).'* ]]; then
    fail 'requires a supported runtime in English'
  else
    pass 'requires a supported runtime in English'
  fi
}

test_requires_report_name() {
  tests_run=$((tests_run + 1))

  output=$("$script_path" npm 2>&1)
  status=$?

  if [ "$status" -ne 1 ] || [[ "$output" != *'Error: report name is required.'* ]]; then
    fail 'requires a report name in English'
  else
    pass 'requires a report name in English'
  fi
}

test_rejects_unsupported_runtime() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","devDependencies":{}}' > "$fixture/package.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" unsupported report 2>&1)
  status=$?

  if [ "$status" -eq 0 ] || [[ "$output" != *'Error: unsupported runtime "unsupported".'* ]]; then
    fail 'rejects unsupported runtimes'
  else
    pass 'rejects unsupported runtimes'
  fi

  rm -rf -- "$fixture"
}

test_generates_a_valid_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","devDependencies":{}}' > "$fixture/package.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ] || [ ! -s "$report_file" ]; then
    fail 'generates a report for valid input'
  elif ! jq -e '.runtime == "npm" and .name == "fixture" and .commit == "abc123"' "$report_file" >/dev/null; then
    fail 'generates valid JSON with package metadata'
  elif [[ "$output" != *'Checking the dependency tree.'* ]] ||
       [[ "$output" != *'Collecting npm, Node.js, and V8 versions.'* ]] ||
       [[ "$output" != *'Report saved to: security--web-audit.json'* ]]; then
    fail 'reports progress in English'
  else
    pass 'generates a valid report and reports progress in English'
  fi

  rm -rf -- "$fixture"
}

test_rejects_invalid_audit_json() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","devDependencies":{}}' > "$fixture/package.json"

  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' 'not-json' ;;
  outdated) printf '%s\n' '{}' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF
  chmod +x "$fixture/bin/npm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid audit JSON'
  elif [[ "$output" != *'Error: npm audit did not return valid JSON.'* ]]; then
    fail 'explains invalid audit JSON in English'
  elif [ -e "$fixture/security--web-audit.json" ]; then
    fail 'does not create a report for invalid audit JSON'
  else
    pass 'rejects invalid audit JSON'
  fi

  rm -rf -- "$fixture"
}

test_supports_packages_without_dev_dependencies() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ] || ! jq -e '.dependencies == {}' "$report_file" >/dev/null 2>&1; then
    fail 'supports package.json without devDependencies'
  else
    pass 'supports package.json without devDependencies'
  fi

  rm -rf -- "$fixture"
}

test_rejects_invalid_version_json() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"

  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' '{"metadata":{}}' ;;
  outdated) printf '%s\n' '{}' ;;
  version) printf '%s\n' 'not-json' ;;
esac
EOF
  chmod +x "$fixture/bin/npm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid runtime version JSON'
  elif [[ "$output" != *'Error: npm version did not return valid JSON.'* ]]; then
    fail 'explains invalid runtime version JSON in English'
  elif [ -e "$fixture/security--web-audit.json" ]; then
    fail 'does not create a report for invalid runtime version JSON'
  else
    pass 'rejects invalid runtime version JSON'
  fi

  rm -rf -- "$fixture"
}

test_rejects_invalid_dependency_json() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"

  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' '{"metadata":{}}' ;;
  outdated) printf '%s\n' 'not-json' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF
  chmod +x "$fixture/bin/npm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?

  if [ "$status" -eq 0 ]; then
    fail 'rejects invalid dependency JSON'
  elif [[ "$output" != *'Error: npm outdated did not return valid JSON.'* ]]; then
    fail 'explains invalid dependency JSON in English'
  elif [ -e "$fixture/security--web-audit.json" ]; then
    fail 'does not create a report for invalid dependency JSON'
  else
    pass 'rejects invalid dependency JSON'
  fi

  rm -rf -- "$fixture"
}

test_has_valid_bash_syntax
test_rejects_invalid_package_json
test_requires_runtime
test_requires_report_name
test_rejects_unsupported_runtime
test_generates_a_valid_report
test_rejects_invalid_audit_json
test_supports_packages_without_dev_dependencies
test_rejects_invalid_version_json
test_rejects_invalid_dependency_json

printf '\n%d test(s), %d failure(s)\n' "$tests_run" "$tests_failed"
exit "$tests_failed"
