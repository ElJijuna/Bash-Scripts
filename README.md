# Bash Scripts

Command-line utilities for generating dependency audit and Git version reports for JavaScript projects.

## Requirements

- Bash, `git`, and `jq`
- npm, Yarn, or pnpm with Node.js; or Bun
- A valid `package.json` and the package manager's lockfile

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

## Other utilities

```sh
./application-versions.sh
./web-audit-versions.sh security-report--web-audit
```

The first command records the current project's Git history. The second records the history of an existing audit report.

## Tests

Run the dependency-free integration suite from the repository root:

```sh
bash tests/web-audit-report.test.sh
```

The suite checks Bash syntax, the JSON Schema, validation failures, and canonical output from isolated npm, Yarn Modern, Yarn Classic, pnpm, and Bun fixtures.
