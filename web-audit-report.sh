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

# Current time in UTC
generated_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# Current commit
commit=$(git rev-parse --short HEAD)

# Run the audit
if [ "$runtime" = "yarn" ]; then
  package_manager_version=$(yarn --version)
  yarn_major=${package_manager_version%%.*}
  if [ "$yarn_major" = "1" ]; then
    if [ -n "$audit_mode" ]; then
      report=$(yarn audit --json "$audit_mode")
    else
      report=$(yarn audit --json)
    fi
  elif [ -n "$audit_mode" ]; then
    report=$(yarn npm audit --json "$audit_mode")
  else
    report=$(yarn npm audit --json)
  fi
elif [ -n "$audit_mode" ]; then
  report=$("$runtime" audit --json "$audit_mode")
else
  report=$("$runtime" audit --json)
fi

if ! is_valid_json "$report"; then
  error "$runtime audit did not return valid JSON."
fi

audit_document=$(printf '%s' "$report" | jq -s '
  if length == 1 then
    .[0]
  else
    .
  end')

# Read development dependency names
dev_deps=$(jq -r '(.devDependencies // {}) | keys' package.json)

# Read dependency updates when supported
outdated_status="completed"
has_outdated_source=true
if [ "$runtime" = "npm" ]; then
  echo "Checking the dependency tree."
  outdated=$(npm outdated --json)
  if ! is_valid_json "$outdated"; then
    error "$runtime outdated did not return valid JSON."
  fi
  dependencies=$(printf '%s' "$outdated" | jq \
    --argjson devDeps "$dev_deps" '
      with_entries(
        .key as $k |
        # npm reports duplicate/hoisted packages in workspaces as an array of
        # per-location entries instead of a single object; use the first one.
        (if (.value | type) == "array" then .value[0] else .value end) as $entry |
        .value = {
          current: $entry.current,
          wanted: $entry.wanted,
          latest: $entry.latest,
          dev: ($devDeps | index($k) != null)
        }
      )')
elif [ "$runtime" = "pnpm" ]; then
  echo "Checking the dependency tree."
  outdated=$(pnpm outdated --format json)
  if ! is_valid_json "$outdated"; then
    error "$runtime outdated did not return valid JSON."
  fi
  dependencies="$outdated"
elif [ "$runtime" = "yarn" ]; then
  outdated_status="unsupported"
  has_outdated_source=false
  outdated="{}"
  dependencies="{}"
else
  outdated_status="unsupported"
  has_outdated_source=false
  outdated="{}"
  dependencies="{}"
fi

# Collect runtime versions
runtime_name="node"
engine_name="v8"
if [ "$runtime" = "bun" ]; then
  echo "Collecting Bun and JavaScriptCore versions."
  package_manager_version=$(bun --version)
  runtime_name="bun"
  runtime_version="$package_manager_version"
  engine_name="javascriptcore"
  engine_version=$(bun -e 'process.stdout.write(process.versions.webkit || "")')
elif [ "$runtime" = "npm" ]; then
  echo "Collecting npm, Node.js, and V8 versions."
  versions_raw=$("$runtime" version --json)
  if ! is_valid_json "$versions_raw"; then
    error "$runtime version did not return valid JSON."
  fi
  versions=$(printf '%s' "$versions_raw" | jq '{npm, node, v8}')
else
  echo "Collecting $runtime, Node.js, and V8 versions."
  if [ -z "$package_manager_version" ]; then
    package_manager_version=$("$runtime" --version)
  fi
  runtime_version=$(node --version)
  runtime_version=${runtime_version#v}
  engine_version=$(node -p "process.versions.v8")
fi

# Normalize the npm-compatible report sections
audit_vulnerabilities=$(printf '%s' "$audit_document" | jq '
  def nullable_string: if . == null then null else tostring end;
  def bulk_advisories:
    [
      to_entries[] as $entry |
      select(($entry.value | type) == "array") |
      $entry.value[] |
      {
        id: ((.source // .id // null) | nullable_string),
        package: $entry.key,
        severity: (.severity // "unknown"),
        title: (.title // null),
        url: (.url // null),
        range: (.vulnerable_versions // .range // null),
        direct: null,
        fixAvailable: null
      }
    ];
  if type == "array" then
    if any(.[]; .type == "auditAdvisory") then
      [
        .[] |
        select(.type == "auditAdvisory") |
        .data as $data |
        {
          id: (($data.advisory.id // $data.resolution.id // null) | nullable_string),
          package: ($data.advisory.module_name // $data.resolution.path // "unknown"),
          severity: ($data.advisory.severity // "unknown"),
          title: ($data.advisory.title // null),
          url: ($data.advisory.url // null),
          range: ($data.advisory.vulnerable_versions // null),
          direct: null,
          fixAvailable: null
        }
      ]
    else
      [.[] | bulk_advisories[]]
    end
  elif (.vulnerabilities | type) == "object" then
    [
      (.vulnerabilities | to_entries[]) as $entry |
      $entry.value as $vulnerability |
      ($vulnerability.via // [] | map(select(type == "object"))) as $advisories |
      if ($advisories | length) > 0 then
        $advisories[] |
        {
          id: ((.source // .id // null) | nullable_string),
          package: (.dependency // .name // $entry.key),
          severity: (.severity // $vulnerability.severity // "unknown"),
          title: (.title // null),
          url: (.url // null),
          range: (.range // $vulnerability.range // null),
          direct: (if ($vulnerability | has("isDirect")) then $vulnerability.isDirect else null end),
          fixAvailable: (
            if ($vulnerability | has("fixAvailable") | not) then null
            elif $vulnerability.fixAvailable == false then false
            elif $vulnerability.fixAvailable == null then null
            else true
            end
          )
        }
      else
        {
          id: null,
          package: ($vulnerability.name // $entry.key),
          severity: ($vulnerability.severity // "unknown"),
          title: null,
          url: null,
          range: ($vulnerability.range // null),
          direct: (if ($vulnerability | has("isDirect")) then $vulnerability.isDirect else null end),
          fixAvailable: (
            if ($vulnerability | has("fixAvailable") | not) then null
            elif $vulnerability.fixAvailable == false then false
            elif $vulnerability.fixAvailable == null then null
            else true
            end
          )
        }
      end
    ]
  else
    bulk_advisories
  end')
audit_summary=$(printf '%s' "$audit_vulnerabilities" | jq '
  {
    total: length,
    info: (map(select(.severity == "info")) | length),
    low: (map(select(.severity == "low")) | length),
    moderate: (map(select(.severity == "moderate")) | length),
    high: (map(select(.severity == "high")) | length),
    critical: (map(select(.severity == "critical")) | length)
  }')
if [ "$runtime" = "pnpm" ]; then
  outdated_packages=$(printf '%s' "$dependencies" | jq --argjson devDeps "$dev_deps" '
    map({
      name: (.packageName // .name),
      current: .current,
      wanted: .wanted,
      latest: .latest,
      type: (
        (.packageName // .name) as $name |
        if .dependencyType == "devDependencies" or .dependencyType == "dev" or ($devDeps | index($name) != null)
        then "development"
        else "production"
        end
      )
    })')
else
  outdated_packages=$(printf '%s' "$dependencies" | jq '
    to_entries | map({
      name: .key,
      current: .value.current,
      wanted: .value.wanted,
      latest: .value.latest,
      type: (if .value.dev then "development" else "production" end)
    })')
fi
if [ "$runtime" = "npm" ]; then
  package_manager_version=$(printf '%s' "$versions" | jq -r '.npm')
  runtime_version=$(printf '%s' "$versions" | jq -r '.node')
  engine_version=$(printf '%s' "$versions" | jq -r '.v8')
fi

# Build the canonical report
final_report=$(jq -n \
  --arg generatedAt "$generated_at" \
  --arg name "$name" \
  --arg commit "$commit" \
  --arg packageManager "$runtime" \
  --arg packageManagerVersion "$package_manager_version" \
  --arg runtimeName "$runtime_name" \
  --arg runtimeVersion "$runtime_version" \
  --arg engineName "$engine_name" \
  --arg engineVersion "$engine_version" \
  --argjson auditSummary "$audit_summary" \
  --argjson auditVulnerabilities "$audit_vulnerabilities" \
  --argjson outdatedPackages "$outdated_packages" \
  --arg auditRaw "$report" \
  --arg outdatedRaw "$outdated" \
  --arg outdatedStatus "$outdated_status" \
  --argjson hasOutdatedSource "$has_outdated_source" \
  '{
    schemaVersion: 1,
    generatedAt: $generatedAt,
    project: {name: $name, commit: $commit},
    packageManager: {name: $packageManager, version: $packageManagerVersion},
    runtime: {name: $runtimeName, version: $runtimeVersion, engine: $engineName, engineVersion: $engineVersion},
    audit: {status: "completed", summary: $auditSummary, vulnerabilities: $auditVulnerabilities},
    outdated: {status: $outdatedStatus, packages: $outdatedPackages},
    source: {auditRaw: $auditRaw, outdatedRaw: (if $hasOutdatedSource then $outdatedRaw else null end)}
  }')

if ! is_valid_json "$final_report"; then
  error "failed to assemble the final report."
fi

# Save the report
printf '%s\n' "$final_report" | jq -c > "$final_report_file"
echo "Report saved to: ${final_report_file}"
