# Bash Scripts

Command-line utilities for generating dependency audit, test coverage, and Git version reports for JavaScript projects.

## Requirements

- Bash, `git`, and `jq`
- A valid `package.json`
- For `web-audit-report.sh`: npm, Yarn, or pnpm with Node.js; or Bun, plus the package manager's lockfile
- For `test-coverage-report.sh`: a coverage report already produced by Jest, Vitest, nyc, c8, or any lcov-compatible tool

## Generate a web audit report

Run the script from the Git-tracked JavaScript project to inspect:

```sh
/path/to/web-audit-report.sh <package-manager> <report-name> [audit-option]
```

Examples:

```sh
./web-audit-report.sh npm security-report
./web-audit-report.sh yarn security-report
./web-audit-report.sh pnpm security-report --prod
./web-audit-report.sh bun security-report --prod
```

The optional third argument is passed directly to the selected audit command, so use that package manager's syntax. The generated filename is `<report-name>--web-audit.json`.

## Package manager support

| Package manager | Security audit | Outdated packages | JavaScript runtime |
| --- | --- | --- | --- |
| npm | `npm audit --json` | `npm outdated --json` | Node.js / V8 |
| Yarn 1 | `yarn audit --json` | Unsupported | Node.js / V8 |
| Yarn 2+ | `yarn npm audit --json` | Unsupported | Node.js / V8 |
| pnpm | `pnpm audit --json` | `pnpm outdated --format json` | Node.js / V8 |
| Bun | `bun audit --json` | Unsupported | Bun / JavaScriptCore |

Unsupported outdated checks still produce the same JSON structure with `outdated.status` set to `"unsupported"` and an empty `packages` array.

## Canonical report format

Every package manager produces version 1 of the same public contract:

```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-07-20T12:00:00Z",
  "project": { "name": "example", "commit": "abc123" },
  "packageManager": { "name": "pnpm", "version": "10.12.0" },
  "runtime": {
    "name": "node",
    "version": "20.0.0",
    "engine": "v8",
    "engineVersion": "11.0.0"
  },
  "audit": {
    "status": "completed",
    "summary": {
      "total": 0,
      "info": 0,
      "low": 0,
      "moderate": 0,
      "high": 0,
      "critical": 0
    },
    "vulnerabilities": []
  },
  "outdated": { "status": "completed", "packages": [] },
  "source": { "auditRaw": "{...}", "outdatedRaw": "{...}" }
}
```

Applications should consume `audit` and `outdated`, not parse `source`. The `source` strings preserve each tool's original output for diagnostics. The authoritative contract is [schemas/web-audit-report.v1.schema.json](schemas/web-audit-report.v1.schema.json). Breaking field or type changes require a new `schemaVersion` and schema file.

The script rejects invalid arguments, unsupported package managers, invalid `package.json`, and malformed command output. Audit commands may exit nonzero when vulnerabilities exist; valid JSON is still normalized.

## Generate a test coverage report

Run the script from the Git-tracked JavaScript project, pointing it at a coverage report already produced by your test runner:

```sh
/path/to/test-coverage-report.sh <coverage-tool> <report-name> <input-file>
```

Examples:

```sh
./test-coverage-report.sh jest security coverage/coverage-summary.json
./test-coverage-report.sh vitest security coverage/coverage-summary.json
./test-coverage-report.sh nyc security coverage/coverage-summary.json
./test-coverage-report.sh c8 security coverage/coverage-summary.json
./test-coverage-report.sh lcov security coverage/lcov.info
```

The script does not run your tests — it only normalizes a report you already generated. The generated filename is `<report-name>--test-coverage.json`.

### Coverage tool support

| Coverage tool | Input file | Source format |
| --- | --- | --- |
| Jest | `coverage-summary.json` (`--coverageReporters=json-summary`) | Istanbul JSON summary |
| Vitest | `coverage-summary.json` (`coverage.reporter: ["json-summary"]`) | Istanbul JSON summary |
| nyc | `coverage-summary.json` (`--reporter=json-summary`) | Istanbul JSON summary |
| c8 | `coverage-summary.json` (`--reporter json-summary`) | Istanbul JSON summary |
| lcov | `lcov.info` | lcov |

Jest, Vitest, nyc, and c8 all emit the same Istanbul-compatible `coverage-summary.json` shape, so they share one normalization path; `lcov` files are parsed from their line-oriented text format instead. lcov has no statement-level tracking, so `statements` is always `null` for lcov-sourced reports.

### Canonical coverage report format

Every coverage tool produces version 1 of the same public contract:

```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-07-20T12:00:00Z",
  "project": { "name": "example", "commit": "abc123" },
  "coverageTool": { "name": "vitest", "format": "json-summary" },
  "coverage": {
    "status": "completed",
    "summary": {
      "lines": { "total": 100, "covered": 80, "skipped": 0, "pct": 80 },
      "statements": { "total": 100, "covered": 80, "skipped": 0, "pct": 80 },
      "functions": { "total": 20, "covered": 18, "skipped": 0, "pct": 90 },
      "branches": { "total": 40, "covered": 30, "skipped": 0, "pct": 75 }
    },
    "files": []
  },
  "source": { "format": "json-summary", "raw": "{...}" }
}
```

Applications should consume `coverage`, not parse `source`. The `source.raw` string preserves the tool's original output for diagnostics. The authoritative contract is [schemas/test-coverage-report.v1.schema.json](schemas/test-coverage-report.v1.schema.json). Breaking field or type changes require a new `schemaVersion` and schema file.

A metric's `pct` is `null` whenever its `total` is `0` (Istanbul reports this case as the string `"Unknown"`; the script normalizes it to `null`).

The script rejects invalid arguments, unsupported coverage tools, invalid `package.json`, a missing or unreadable input file, malformed JSON summaries, summaries without a `total` entry, and lcov files without any `SF:` records.

## Other utilities

```sh
./application-versions.sh
./web-audit-versions.sh security-report--web-audit
```

The first command records the current project's Git history. The second records the history of an existing audit report.

## Tests

Run the dependency-free integration suites from the repository root:

```sh
bash tests/web-audit-report.test.sh
bash tests/test-coverage-report.test.sh
```

The first suite checks Bash syntax, the JSON Schema, validation failures, and canonical output from isolated npm, Yarn Modern, Yarn Classic, pnpm, and Bun fixtures. The second checks the same for `test-coverage-report.sh` across Jest, Vitest, nyc, c8, and lcov fixtures.
