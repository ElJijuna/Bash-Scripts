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
  error "coverage tool is required (jest, vitest, nyc, c8, or lcov)."
fi

if [ -z "$2" ]; then
  error "report name is required."
fi

if [ -z "$3" ]; then
  error "input file is required."
fi

tool=$1
report_name=$2
input_file=$3
final_report_file="$report_name--test-coverage.json"

case "$tool" in
  jest|vitest|nyc|c8|lcov) ;;
  *)
    error "unsupported coverage tool \"$tool\"."
    ;;
esac

if ! jq empty package.json >/dev/null 2>&1; then
  error "package.json is not valid JSON."
fi

if [ ! -f "$input_file" ] || [ ! -r "$input_file" ]; then
  error "input file \"$input_file\" does not exist or is not readable."
fi

# Read the package name
name=$(jq -r '.name' package.json)

# Current time in UTC
generated_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# Current commit
commit=$(git rev-parse --short HEAD)

input_content=$(cat "$input_file")

echo "Normalizing $tool coverage report."

if [ "$tool" = "lcov" ]; then
  format="lcov"

  if ! printf '%s\n' "$input_content" | grep -q '^SF:'; then
    error "lcov file does not contain any records."
  fi

  coverage=$(printf '%s' "$input_content" | jq -R -s '
    def pct(total; covered):
      if total == 0 then null
      else ((covered / total * 10000) | round) / 100
      end;

    def to_metric(total; covered):
      {
        total: total,
        covered: covered,
        skipped: null,
        pct: pct(total; covered)
      };

    (reduce (split("\n")[]) as $line
      ({files: [], current: null};
        if ($line | startswith("SF:")) then
          .current = {path: ($line[3:]), lf:0, lh:0, fnf:0, fnh:0, brf:0, brh:0}
        elif ($line | startswith("LF:")) then
          .current.lf = ($line[3:] | tonumber)
        elif ($line | startswith("LH:")) then
          .current.lh = ($line[3:] | tonumber)
        elif ($line | startswith("FNF:")) then
          .current.fnf = ($line[4:] | tonumber)
        elif ($line | startswith("FNH:")) then
          .current.fnh = ($line[4:] | tonumber)
        elif ($line | startswith("BRF:")) then
          .current.brf = ($line[4:] | tonumber)
        elif ($line | startswith("BRH:")) then
          .current.brh = ($line[4:] | tonumber)
        elif ($line == "end_of_record") then
          .files += [.current] | .current = null
        else
          .
        end)
    ) as $state
    | ($state.files + (if $state.current != null then [$state.current] else [] end)) as $records
    | {
        files: [
          $records[] | {
            path: .path,
            lines: to_metric(.lf; .lh),
            statements: null,
            functions: to_metric(.fnf; .fnh),
            branches: to_metric(.brf; .brh)
          }
        ],
        summary: (
          ($records | map(.lf) | add // 0) as $lf |
          ($records | map(.lh) | add // 0) as $lh |
          ($records | map(.fnf) | add // 0) as $fnf |
          ($records | map(.fnh) | add // 0) as $fnh |
          ($records | map(.brf) | add // 0) as $brf |
          ($records | map(.brh) | add // 0) as $brh |
          {
            lines: to_metric($lf; $lh),
            statements: null,
            functions: to_metric($fnf; $fnh),
            branches: to_metric($brf; $brh)
          }
        )
      }')

  if ! is_valid_json "$coverage"; then
    error "failed to parse lcov file \"$input_file\"."
  fi
else
  format="json-summary"

  if ! is_valid_json "$input_content"; then
    error "$tool coverage summary is not valid JSON."
  fi

  if ! printf '%s' "$input_content" | jq -e 'type == "object" and has("total")' >/dev/null 2>&1; then
    error "$tool coverage summary is missing a \"total\" entry."
  fi

  coverage=$(printf '%s' "$input_content" | jq '
    def norm_metric:
      if . == null then null
      else
        {
          total: (.total // 0),
          covered: (.covered // 0),
          skipped: (.skipped // null),
          pct: (if (.pct | type) == "number" then .pct else null end)
        }
      end;

    def norm_metrics:
      {
        lines: (.lines // null | norm_metric),
        statements: (.statements // null | norm_metric),
        functions: (.functions // null | norm_metric),
        branches: (.branches // null | norm_metric)
      };

    {
      summary: (.total | norm_metrics),
      files: [to_entries[] | select(.key != "total") | {path: .key} + (.value | norm_metrics)]
    }')
fi

summary=$(printf '%s' "$coverage" | jq '.summary')
files=$(printf '%s' "$coverage" | jq '.files')

# Build the canonical report
final_report=$(jq -n \
  --arg generatedAt "$generated_at" \
  --arg name "$name" \
  --arg commit "$commit" \
  --arg toolName "$tool" \
  --arg format "$format" \
  --argjson summary "$summary" \
  --argjson files "$files" \
  --arg raw "$input_content" \
  '{
    schemaVersion: 1,
    generatedAt: $generatedAt,
    project: {name: $name, commit: $commit},
    coverageTool: {name: $toolName, format: $format},
    coverage: {status: "completed", summary: $summary, files: $files},
    source: {format: $format, raw: $raw}
  }')

# Save the report
printf '%s\n' "$final_report" | jq -c > "$final_report_file"
echo "Report saved to: ${final_report_file}"
