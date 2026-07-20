# Bash Scripts

Small command-line utilities for generating dependency audit and Git version reports for JavaScript projects.

## Requirements

- Bash for `web-audit-report.sh`; a POSIX shell for the other scripts
- `git` and `jq`
- A supported package runtime: npm, Yarn, pnpm, or Bun
- A valid `package.json` in the current directory

## Generate a web audit report

Run the script from the JavaScript project you want to inspect:

```sh
/path/to/web-audit-report.sh <runtime> <report-name> [audit-option]
```

Examples:

```sh
./web-audit-report.sh npm security-report
./web-audit-report.sh npm production-audit --omit=dev
./web-audit-report.sh bun security-report
```

The optional third argument is forwarded as one audit option. The generated file is named `<report-name>--web-audit.json` and contains the runtime, timestamp, Git commit, package name, audit result, outdated dependencies, and runtime versions.

Before writing the report, the script validates:

- required arguments and the selected runtime;
- the syntax of `package.json`;
- JSON returned by the runtime's `audit`, `outdated`, and `version` commands.

Invalid input exits with a nonzero status and an English error message. Package-manager audit commands may themselves report vulnerabilities with a nonzero status; their valid JSON output is still processed.

## Other utilities

```sh
./application-versions.sh
./web-audit-versions.sh security-report--web-audit
```

The first command records the current project's Git history. The second records the history of an existing `security-report--web-audit.json` file.

## Tests

Run the dependency-free integration suite from this repository's root:

```sh
bash tests/web-audit-report.test.sh
```

The suite checks Bash syntax and invokes the public script with isolated fake Git and npm boundaries. It covers successful report generation, argument errors, unsupported runtimes, missing `devDependencies`, and malformed JSON responses.
