#!/usr/bin/env bash

set -u

script_path=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/web-audit-report.sh
schema_path=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/schemas/web-audit-report.v1.schema.json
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
    keys == ["audit","generatedAt","outdated","packageManager","project","runtime","schemaVersion","source"] and
    .schemaVersion == 1 and
    (.generatedAt | type) == "string" and
    (.project | keys) == ["commit","name"] and
    (.packageManager | keys) == ["name","version"] and
    (.runtime | keys) == ["engine","engineVersion","name","version"] and
    (.audit | keys) == ["status","summary","vulnerabilities"] and
    (.audit.summary | keys) == ["critical","high","info","low","moderate","total"] and
    (.audit.vulnerabilities | type) == "array" and
    (.outdated | keys) == ["packages","status"] and
    (.outdated.packages | type) == "array" and
    (.source | keys) == ["auditRaw","outdatedRaw"] and
    (.source.auditRaw | type) == "string"
  ' "$1" >/dev/null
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
  --version) printf '%s\n' '10.0.0' ;;
  audit) printf '%s\n' '{"auditReportVersion":2,"vulnerabilities":{},"metadata":{"vulnerabilities":{"info":0,"low":0,"moderate":0,"high":0,"critical":0,"total":0}}}' ;;
  outdated) printf '%s\n' '{}' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF

  cat > "$fixture/bin/node" <<'EOF'
#!/bin/sh
case "$1" in
  --version) printf '%s\n' 'v20.0.0' ;;
  -p) printf '%s\n' '11.0.0' ;;
esac
EOF

  chmod +x "$fixture/bin/git" "$fixture/bin/node" "$fixture/bin/npm"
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
    .["$id"] == "urn:bash-scripts:web-audit-report:v1" and
    .additionalProperties == false and
    .required == ["schemaVersion","generatedAt","project","packageManager","runtime","audit","outdated","source"] and
    .properties.schemaVersion.const == 1 and
    .properties.packageManager.properties.name.enum == ["npm","yarn","pnpm","bun"]
  ' "$schema_path" >/dev/null 2>&1; then
    fail 'defines the canonical JSON Schema v1'
  else
    pass 'defines the canonical JSON Schema v1'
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
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for npm'
  elif ! jq -e '
    .schemaVersion == 1 and
    (.generatedAt | type) == "string" and
    .project == {"name":"fixture","commit":"abc123"} and
    .packageManager == {"name":"npm","version":"10.0.0"} and
    .runtime == {"name":"node","version":"20.0.0","engine":"v8","engineVersion":"11.0.0"} and
    .audit.status == "completed" and
    .audit.summary == {"total":0,"info":0,"low":0,"moderate":0,"high":0,"critical":0} and
    .audit.vulnerabilities == [] and
    .outdated.status == "completed" and
    .outdated.packages == [] and
    (.source.auditRaw | fromjson | .auditReportVersion) == 2 and
    (.source.outdatedRaw | fromjson) == {}
  ' "$report_file" >/dev/null; then
    fail 'generates the canonical v1 report for npm'
  elif [[ "$output" != *'Checking the dependency tree.'* ]] ||
       [[ "$output" != *'Collecting npm, Node.js, and V8 versions.'* ]] ||
       [[ "$output" != *'Report saved to: security--web-audit.json'* ]]; then
    fail 'reports progress in English'
  else
    pass 'generates the canonical v1 report for npm'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_npm_findings() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","devDependencies":{"lodash":"4.17.20"}}' > "$fixture/package.json"

  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' '{"auditReportVersion":2,"vulnerabilities":{"lodash":{"name":"lodash","severity":"high","isDirect":true,"via":[{"source":1106913,"name":"lodash","dependency":"lodash","title":"Command Injection","url":"https://example.test/GHSA-test","severity":"high","range":"<4.17.21"}],"range":"<4.17.21","fixAvailable":true}},"metadata":{"vulnerabilities":{"info":0,"low":0,"moderate":0,"high":1,"critical":0,"total":1}}}' ;;
  outdated) printf '%s\n' '{"lodash":{"current":"4.17.20","wanted":"4.17.21","latest":"4.17.21"}}' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF
  chmod +x "$fixture/bin/npm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'normalizes npm findings'
  elif ! jq -e '
    .audit.summary.high == 1 and
    .audit.summary.total == 1 and
    .audit.vulnerabilities == [{
      "id":"1106913",
      "package":"lodash",
      "severity":"high",
      "title":"Command Injection",
      "url":"https://example.test/GHSA-test",
      "range":"<4.17.21",
      "direct":true,
      "fixAvailable":true
    }] and
    .outdated.packages == [{
      "name":"lodash",
      "current":"4.17.20",
      "wanted":"4.17.21",
      "latest":"4.17.21",
      "type":"development"
    }]
  ' "$report_file" >/dev/null; then
    fail 'normalizes npm findings into canonical records'
  else
    pass 'normalizes npm findings into canonical records'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_npm_workspace_outdated() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture"}' > "$fixture/package.json"

  # In npm workspaces, `npm outdated --json` reports a duplicated/hoisted
  # package as an array of per-location entries instead of a single object.
  cat > "$fixture/bin/npm" <<'EOF'
#!/bin/sh
case "$1" in
  audit) printf '%s\n' '{"metadata":{}}' ;;
  outdated) printf '%s\n' '{"lodash":[{"current":"4.17.20","wanted":"4.17.21","latest":"4.17.21","location":"packages/a/node_modules/lodash"},{"current":"4.17.19","wanted":"4.17.21","latest":"4.17.21","location":"packages/b/node_modules/lodash"}]}' ;;
  version) printf '%s\n' '{"npm":"10.0.0","node":"20.0.0","v8":"11.0.0"}' ;;
esac
EOF
  chmod +x "$fixture/bin/npm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" npm security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'normalizes npm workspace-duplicated outdated entries'
  elif [ ! -s "$report_file" ]; then
    fail 'does not leave an empty report for workspace-duplicated outdated entries'
  elif ! jq -e '
    .outdated.packages == [{
      "name":"lodash",
      "current":"4.17.20",
      "wanted":"4.17.21",
      "latest":"4.17.21",
      "type":"production"
    }]
  ' "$report_file" >/dev/null; then
    fail 'takes the first location for workspace-duplicated outdated entries'
  else
    pass 'normalizes npm workspace-duplicated outdated entries'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_yarn_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","dependencies":{"lodash":"4.17.20"}}' > "$fixture/package.json"

  cat > "$fixture/bin/yarn" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> yarn-commands.log
if [ "$1" = "--version" ]; then
  printf '%s\n' '4.5.0'
elif [ "$1" = "npm" ] && [ "$2" = "audit" ]; then
  printf '%s\n' '{"lodash":[{"id":1106913,"title":"Command Injection","url":"https://example.test/GHSA-yarn","severity":"moderate","vulnerable_versions":"<4.17.21"}]}'
else
  exit 2
fi
EOF
  chmod +x "$fixture/bin/yarn"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" yarn security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'generates a canonical report for Yarn'
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for Yarn'
  elif ! jq -e '
    .schemaVersion == 1 and
    .packageManager == {"name":"yarn","version":"4.5.0"} and
    .runtime == {"name":"node","version":"20.0.0","engine":"v8","engineVersion":"11.0.0"} and
    .audit.summary == {"total":1,"info":0,"low":0,"moderate":1,"high":0,"critical":0} and
    .audit.vulnerabilities == [{
      "id":"1106913",
      "package":"lodash",
      "severity":"moderate",
      "title":"Command Injection",
      "url":"https://example.test/GHSA-yarn",
      "range":"<4.17.21",
      "direct":null,
      "fixAvailable":null
    }] and
    .outdated == {"status":"unsupported","packages":[]} and
    (.source.auditRaw | type) == "string" and
    .source.outdatedRaw == null
  ' "$report_file" >/dev/null; then
    fail 'normalizes Yarn into the canonical v1 structure'
  elif ! grep -qx 'npm audit --json' "$fixture/yarn-commands.log"; then
    fail 'uses the Yarn modern audit command'
  else
    pass 'normalizes Yarn into the canonical v1 structure'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_yarn_classic_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","dependencies":{"lodash":"4.17.20"}}' > "$fixture/package.json"

  cat > "$fixture/bin/yarn" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> yarn-commands.log
if [ "$1" = "--version" ]; then
  printf '%s\n' '1.22.22'
elif [ "$1" = "audit" ] && [ "$2" = "--json" ]; then
  printf '%s\n' '{"type":"auditAdvisory","data":{"resolution":{"id":1106913,"path":"lodash"},"advisory":{"id":1106913,"module_name":"lodash","title":"Command Injection","url":"https://example.test/GHSA-yarn-classic","severity":"high","vulnerable_versions":"<4.17.21"}}}'
  printf '%s\n' '{"type":"auditSummary","data":{"vulnerabilities":{"info":0,"low":0,"moderate":0,"high":1,"critical":0}}}'
else
  exit 2
fi
EOF
  chmod +x "$fixture/bin/yarn"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" yarn security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'generates a canonical report for Yarn Classic'
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for Yarn Classic'
  elif ! jq -e '
    .packageManager == {"name":"yarn","version":"1.22.22"} and
    .audit.summary.high == 1 and
    .audit.summary.total == 1 and
    .audit.vulnerabilities == [{
      "id":"1106913",
      "package":"lodash",
      "severity":"high",
      "title":"Command Injection",
      "url":"https://example.test/GHSA-yarn-classic",
      "range":"<4.17.21",
      "direct":null,
      "fixAvailable":null
    }]
  ' "$report_file" >/dev/null; then
    fail 'normalizes Yarn Classic JSON Lines'
  elif ! grep -qx 'audit --json' "$fixture/yarn-commands.log"; then
    fail 'uses the Yarn Classic audit command'
  else
    pass 'normalizes Yarn Classic JSON Lines'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_pnpm_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","dependencies":{"chalk":"4.0.0"}}' > "$fixture/package.json"

  cat > "$fixture/bin/pnpm" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> pnpm-commands.log
if [ "$1" = "--version" ]; then
  printf '%s\n' '10.12.0'
elif [ "$1" = "audit" ] && [ "$2" = "--json" ]; then
  printf '%s\n' '{"auditReportVersion":2,"vulnerabilities":{},"metadata":{"vulnerabilities":{"info":0,"low":0,"moderate":0,"high":0,"critical":0,"total":0}}}'
elif [ "$1" = "outdated" ] && [ "$2" = "--format" ] && [ "$3" = "json" ]; then
  printf '%s\n' '[{"packageName":"chalk","current":"4.0.0","wanted":"4.1.2","latest":"5.0.0","dependencyType":"dependencies"}]'
else
  exit 2
fi
EOF
  chmod +x "$fixture/bin/pnpm"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" pnpm security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'generates a canonical report for pnpm'
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for pnpm'
  elif ! jq -e '
    .schemaVersion == 1 and
    .packageManager == {"name":"pnpm","version":"10.12.0"} and
    .runtime == {"name":"node","version":"20.0.0","engine":"v8","engineVersion":"11.0.0"} and
    .audit.summary.total == 0 and
    .audit.vulnerabilities == [] and
    .outdated == {
      "status":"completed",
      "packages":[{"name":"chalk","current":"4.0.0","wanted":"4.1.2","latest":"5.0.0","type":"production"}]
    } and
    (.source.outdatedRaw | fromjson | .[0].packageName) == "chalk"
  ' "$report_file" >/dev/null; then
    fail 'normalizes pnpm into the canonical v1 structure'
  elif ! grep -qx 'outdated --format json' "$fixture/pnpm-commands.log"; then
    fail 'uses pnpm JSON output for outdated packages'
  else
    pass 'normalizes pnpm into the canonical v1 structure'
  fi

  rm -rf -- "$fixture"
}

test_normalizes_bun_report() {
  tests_run=$((tests_run + 1))
  create_fixture
  printf '%s\n' '{"name":"fixture","dependencies":{"minimist":"1.2.0"}}' > "$fixture/package.json"

  cat > "$fixture/bin/bun" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> bun-commands.log
if [ "$1" = "--version" ]; then
  printf '%s\n' '1.3.14'
elif [ "$1" = "audit" ] && [ "$2" = "--json" ]; then
  printf '%s\n' '{"minimist":[{"id":1179,"title":"Prototype Pollution","url":"https://example.test/GHSA-bun","severity":"critical","vulnerable_versions":"<1.2.6"}]}'
elif [ "$1" = "-e" ]; then
  printf '%s\n' 'webkit-test-version'
else
  exit 2
fi
EOF
  chmod +x "$fixture/bin/bun"

  output=$(cd "$fixture" && PATH="$fixture/bin:$PATH" "$script_path" bun security 2>&1)
  status=$?
  report_file="$fixture/security--web-audit.json"

  if [ "$status" -ne 0 ]; then
    fail 'generates a canonical report for Bun'
  elif ! is_canonical_report "$report_file"; then
    fail 'generates the canonical v1 shape for Bun'
  elif ! jq -e '
    .schemaVersion == 1 and
    .packageManager == {"name":"bun","version":"1.3.14"} and
    .runtime == {"name":"bun","version":"1.3.14","engine":"javascriptcore","engineVersion":"webkit-test-version"} and
    .audit.summary == {"total":1,"info":0,"low":0,"moderate":0,"high":0,"critical":1} and
    .audit.vulnerabilities == [{
      "id":"1179",
      "package":"minimist",
      "severity":"critical",
      "title":"Prototype Pollution",
      "url":"https://example.test/GHSA-bun",
      "range":"<1.2.6",
      "direct":null,
      "fixAvailable":null
    }] and
    .outdated == {"status":"unsupported","packages":[]} and
    .source.outdatedRaw == null
  ' "$report_file" >/dev/null; then
    fail 'normalizes Bun into the canonical v1 structure'
  elif grep -q '^outdated' "$fixture/bun-commands.log"; then
    fail 'does not parse Bun table output as JSON'
  else
    pass 'normalizes Bun into the canonical v1 structure'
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

  if [ "$status" -ne 0 ] || ! jq -e '.outdated.packages == []' "$report_file" >/dev/null 2>&1; then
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
test_defines_the_canonical_schema
test_rejects_invalid_package_json
test_requires_runtime
test_requires_report_name
test_rejects_unsupported_runtime
test_generates_a_valid_report
test_normalizes_npm_findings
test_normalizes_npm_workspace_outdated
test_normalizes_yarn_report
test_normalizes_yarn_classic_report
test_normalizes_pnpm_report
test_normalizes_bun_report
test_rejects_invalid_audit_json
test_supports_packages_without_dev_dependencies
test_rejects_invalid_version_json
test_rejects_invalid_dependency_json

printf '\n%d test(s), %d failure(s)\n' "$tests_run" "$tests_failed"
exit "$tests_failed"
