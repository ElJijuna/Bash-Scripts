#!/bin/bash

error() {
  echo "Error: $1" >&2
  exit 1
}

is_valid_json() {
  printf '%s' "$1" | jq empty >/dev/null 2>&1
}

# Validate arguments
if [ -z "$1" ]; then
  error "runtime is required (npm, yarn, pnpm, or bun)."
fi

if [ -z "$2" ]; then
  error "report name is required."
fi

runtime=$1
report_name=$2
final_report_file="$report_name--web-audit.json"
audit_mode=${3:-}

case "$runtime" in
  npm|yarn|pnpm|bun) ;;
  *)
    error "unsupported runtime \"$runtime\"."
    ;;
esac

if ! jq empty package.json >/dev/null 2>&1; then
  error "package.json is not valid JSON."
fi

# Read the package name
name=$(jq -r '.name' package.json)

# Current time in milliseconds
timestamp_ms=$(($(date +%s) * 1000))

# Current commit
commit=$(git rev-parse --short HEAD)

# Run the audit
if [ -n "$audit_mode" ]; then
  report=$("$runtime" audit --json "$audit_mode")
else
  report=$("$runtime" audit --json)
fi

if ! is_valid_json "$report"; then
  error "$runtime audit did not return valid JSON."
fi

# Read development dependency names
dev_deps=$(jq -r '(.devDependencies // {}) | keys' package.json)

# Read dependency updates when supported
if [ "$runtime" = "npm" ] || [ "$runtime" = "yarn" ] || [ "$runtime" = "pnpm" ]; then
  echo "Checking the dependency tree."
  outdated=$("$runtime" outdated --json)
  if ! is_valid_json "$outdated"; then
    error "$runtime outdated did not return valid JSON."
  fi
  dependencies=$(printf '%s' "$outdated" | jq \
    --argjson devDeps "$dev_deps" '
      with_entries(
        .key as $k |
        .value |= {
          current: .current,
          wanted: .wanted,
          latest: .latest,
          dev: ($devDeps | index($k) != null)
        }
      )')
else
  dependencies="{}"
fi

# Collect runtime versions
if [ "$runtime" = "bun" ]; then
  echo "Collecting Bun, Node.js, and V8 versions."
  bun_version=$(bun --version)
  node_version=$(node --version)
  v8_version=$(node -p "process.versions.v8")
  versions=$(jq -n --arg bun "$bun_version" --arg node "$node_version" --arg v8 "$v8_version" \
    '{bun: $bun, node: $node, v8: $v8}')
else
  echo "Collecting npm, Node.js, and V8 versions."
  versions_raw=$("$runtime" version --json)
  if ! is_valid_json "$versions_raw"; then
    error "$runtime version did not return valid JSON."
  fi
  versions=$(printf '%s' "$versions_raw" | jq '{npm, node, v8}')
fi

# Build the final report
final_report=$(jq -n \
  --arg runtime "$runtime" \
  --arg name "$name" \
  --arg date "$timestamp_ms" \
  --arg commit "$commit" \
  --argjson report "$report" \
  --argjson dependencies "$dependencies" \
  --argjson versions "$versions" \
  '{runtime: $runtime, date: $date, commit: $commit, name: $name, report: $report, dependencies: $dependencies, versions: $versions}')

# Save the report
printf '%s\n' "$final_report" | jq -c > "$final_report_file"
echo "Report saved to: ${final_report_file}"
