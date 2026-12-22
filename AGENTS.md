# AGENTS.md — Diff-ensiv 

## Project Overview & Map 
Map Diff-ensiv is a Bash-based defensive security monitoring script (Diff-monitor) that collects technical data for a specified target, strips noise, compares it against a baseline, and generates a color-coded local HTML report. 

- `diff-ensiv.sh` — Main script 
- `assets/` — Diff-ensiv logo (embedded/linked in the HTML report) 
- `data/` — Stored baseline files (`baseline.txt`) 
- `reports/` — Generated HTML reports (`report_YYYY-MM-DD.html`) 
- `.opencode/skills/` — Reusable Agent Skills 
- `README.md` — User documentation and system requirements 
- `VISION.md` — Long-term project vision and scope boundaries 

## Commands (Lint, Run & Test) 
- **Linting:** `shellcheck diff-ensiv.sh` (must pass with zero warnings or errors) 
- **Help text:** `./diff-ensiv.sh --help\` 
- **Version:** `./diff-ensiv.sh --version\` 
- **Run:** `./diff-ensiv.sh -t <target>` (e.g., local lab IP or authorized test domain)

## Coding Standards (Bash) 
- Start with `#!/usr/bin/env bash` and `set -euo pipefail`.
- Prefer `printf` over `echo -e` for consistent output formatting.
- Always quote variables (`"$var"`) and avoid hardcoded local file paths.
- Handle missing or invalid input gracefully with clear error messages to `stderr` and appropriate exit codes.
- Keep inline comments minimal; only comment *why* something is done, never *what* the code does. Rules and decisions live in `AGENTS.md`.
- The script must support at least two flags in addition to `-t` (e.g., `-h`/`--help\` and `-v\`/`--version\`).

## Security Rules & Guardrails 
- **Human-in-the-Loop:** AI agents must never run `git push`, `gh pr merge`, `sudo`, or destructive commands (such as `rm -rf`). 
- **No Secrets:** API keys, tokens, or passwords must never be committed to the repository. 
- **Ethics & GDPR:** The script may only be used against owned lab environments or explicitly authorized test targets. No personal data (names, email addresses, or personally identifiable addresses) may be collected or stored — only technical service data (ports, HTTP headers, DNS records). 
- **Data Quality:** All collected data must be stripped of timestamps/noise and sorted with `sort` before diff comparison to prevent false positives.

## Git & PR Workflow 
- **Never** push directly to `main`. All development must happen in feature branches linked to GitHub Issues (e.g., `feat/1-flags`).
- Always run `shellcheck` and relevant test cases before committing and opening a PR. 
- Commits and PRs created with AI assistance must include `Assisted-by: OpenCode (<Model>)` in the commit message and the `ai-assisted` label on the Pull Request.
- Every PR must describe the purpose of the change, which tests were executed, and any Agent Skills applied.