# Diff-ensiv

Diff-ensiv is a Bash-based defensive security monitor for owned lab environments and explicitly authorized test targets. It collects a technical snapshot of a target, strips variable noise, compares it against a saved baseline, and writes a color-coded local HTML report so small but important changes are easy to spot.

Version: `0.1.0`

## Features

- Single-command snapshot, comparison, and report generation
- Noise-free input: only open `tcp`/`udp` port lines are kept, stripped of timestamps and sorted before comparison
- Baseline tracking in `data/baseline.txt` — created on the first run, compared and updated on subsequent runs
- Clear terminal summary of **new**, **removed**, and **unchanged** entries
- Local HTML report with green for new ports, red for removed ports, and a status banner (no changes / changes / initial baseline)
- HTML-escaped output and an embedded logo (falls back to `../assets/Diff-ensiv.png` if `base64` is unavailable)
- Graceful error messages on `stderr`, input validation, and automatic cleanup of temporary files

## Requirements

| Requirement | Details |
| --- | --- |
| Operating system | Linux or macOS (`Darwin`) |
| Shell | Bash |
| Required commands | `nmap`, `sort`, `comm`, `diff` |
| Optional | `base64` (to embed the logo directly in the HTML report) |

On Debian/Ubuntu:

```bash
sudo apt install nmap
```

On macOS with Homebrew:

```bash
brew install nmap
```

## Usage

```text
./diff-ensiv.sh -t <target> [options]

Options:
  -t <target>      Target host, IP, or domain to monitor (required)
  -h, --help       Show help text and exit
  -v, --version    Show version information and exit
```

Examples:

```bash
./diff-ensiv.sh -t 192.168.1.10
./diff-ensiv.sh -t lab-server.local
./diff-ensiv.sh --help
./diff-ensiv.sh --version
```

Exit codes: `0` on success, `1` on runtime/dependency errors, `2` on invalid or missing arguments.

## How it works

```text
[START: Specify target (e.g., domain/IP)]
                 │
                 ▼
  [Fetch current data (Collection)]
                 │
                 ▼
    [Clean and sort the results]
                 │
                 ▼
  <Does a previous baseline exist?>
          /             \
        NO              YES
        /                 \
       ▼                   ▼
[Create initial      [Compare new data with
  baseline]            old baseline (Diff)]
       │                   │
       │                   ▼
       │             [Categorize: Added,
       │              Removed, Unchanged]
       │                   │
       └─────────┬─────────┘
                 ▼
 [Generate color-coded HTML report]
                 │
                 ▼
     [Save new data as baseline]
                 │
                 ▼
               [END]
```

1. **Collect:** runs `nmap --open -Pn -n -- <target>` and keeps only sorted lines matching open `tcp`/`udp` ports.
2. **Compare:** on the first run, saves the result as `data/baseline.txt`. On later runs, uses `comm` to split the difference into new, removed, and unchanged entries, prints a summary, and updates the baseline to the current snapshot.
3. **Report:** writes `reports/report_YYYY-MM-DD.html` with the target, timestamp, status banner, and the three categorized lists.

Because the baseline is updated after every comparison, each run is compared against the immediately preceding snapshot. If you want to start fresh, remove or archive `data/baseline.txt` and run the script again to create a new initial baseline.

## Project structure

```text
diff-ensiv.sh                 Main monitoring script
test-ports.sh                 Helper script to simulate local port changes for testing
assets/Diff-ensiv.png         Logo used in the HTML report
data/baseline.txt             Stored baseline (created on first run)
data/test-ports.pids          PID file created by test-ports.sh (when listeners are running)
reports/                      Generated report_YYYY-MM-DD.html files
.github/workflows/            CI checks (ShellCheck, Gitleaks, ClamAV)
AGENTS.md                     Rules and conventions for contributors and AI agents
VISION.md                     Long-term goals and scope boundaries
README.md                     Project documentation
```

## Project documentation

This repo includes two key Markdown documents that guide how the project is built and maintained:

- **[VISION.md](VISION.md):** Defines the problem Diff-ensiv solves, who it is for, and what it must *not* do (e.g., no unauthorized scanning, no personal data collection, no scope creep in v1.0). It also outlines the post-v1.0 roadmap (notifications, multiple targets, scheduling, additional data sources). Read it to understand the project's direction and boundaries before proposing new features.
- **[AGENTS.md](AGENTS.md):** The contributor/AI-agent rulebook. It documents the project map, the commands to lint/run/test, Bash coding standards, security/ethics guardrails, and the Git/PR workflow (feature branches, `shellcheck` before PRs, AI-assisted commit/PR labeling). Read it before making changes to keep contributions consistent and safe.

## Ethics and privacy

Diff-ensiv is a **defensive** monitoring tool:

- Only scan your own lab environment or systems you have explicit written permission to test.
- Only technical service data (open ports) is collected and stored — no names, email addresses, or other personal data (GDPR).
- Never commit secrets, API keys, tokens, or passwords to the repository.

## Development

Run linting before committing:

```bash
shellcheck diff-ensiv.sh
```

Smoke-test the CLI and a local authorized target:

```bash
./diff-ensiv.sh --help
./diff-ensiv.sh --version
./diff-ensiv.sh -t 127.0.0.1
```

All development happens on feature branches linked to GitHub Issues (for example `feat/1-flags`), never directly on `main`. See [AGENTS.md](AGENTS.md) for the full coding standards, security guardrails, and PR workflow, and [VISION.md](VISION.md) for the roadmap and scope boundaries.

## Testing helper (`test-ports.sh`)

`test-ports.sh` is a small helper script for safely simulating network state changes when developing, testing, or demonstrating Diff-ensiv. Instead of manually starting ad-hoc services (for example, `python3 -m http.server`) or modifying system services, it provides three deterministic commands — `open`, `extra`, and `revert` — that let you exercise every report state: **Initial baseline**, **New**, **Unchanged**, and **Removed**.

### Usage

```bash
./test-ports.sh open     # Start dummy TCP listeners on 127.0.0.1:8081 and 127.0.0.1:8082
./test-ports.sh extra    # Start dummy TCP listeners on 127.0.0.1:9090 and 127.0.0.1:9091
./test-ports.sh revert   # Stop only listeners started by this script and remove data/test-ports.pids
```

### Example workflow

```bash
./test-ports.sh open
./diff-ensiv.sh -t 127.0.0.1   # Initial baseline (or shows 8081/8082 as new)

./test-ports.sh extra
./diff-ensiv.sh -t 127.0.0.1   # 9090/9091 as New, 8081/8082 as Unchanged

./test-ports.sh revert
./diff-ensiv.sh -t 127.0.0.1   # Test ports as Removed
```

### Why it is safe

- **Local-only, no exposure:** Dummy TCP listeners bind strictly to `127.0.0.1` (loopback only), so test ports are not reachable from your LAN or the internet. No firewall rules are changed and `sudo` is not required.
- **No accidental file sharing:** The listeners use minimal Python sockets and do not serve local directory contents over HTTP just to keep a port open.
- **Deterministic, non-destructive cleanup:** Started listener PIDs are recorded in `data/test-ports.pids`. `revert` terminates only the exact dummy listeners started by this script, leaving real system/user processes (such as VS Code or Firefox) untouched.
- **Idempotent and resilient state handling:** The script checks the PID file before starting a port to prevent duplicate listeners, and verifies whether a PID is still alive during `revert` so already-stopped or stale processes are handled cleanly.
- **Clean multi-stage diffs:** Separating `open` (`8081`, `8082`) and `extra` (`9090`, `9091`) lets you verify in one workflow that Diff-ensiv keeps previously discovered ports as **Unchanged** while flagging newly added ones as **New**, then marks all four as **Removed** after `revert`.

### Screenshots
First image to last shows the process from creating the baseline and comparing new baseline with the old, flagging changes which are to be seen in the html report.

<img width="1648" height="1362" alt="Skärmbild 2026-12-28 232524" src="https://github.com/user-attachments/assets/d103c35e-bdf1-4fd4-8149-31e9c0ada927" />
<img width="1650" height="1361" alt="Skärmbild 2026-12-28 232555" src="https://github.com/user-attachments/assets/a91dbe40-7d8b-409f-ab76-6255a48f019c" />
<img width="1651" height="1360" alt="Skärmbild 2026-12-28 232619" src="https://github.com/user-attachments/assets/71ed8c55-7451-483c-9be2-6856764c4615" />
<img width="1648" height="1325" alt="Skärmbild 2026-12-28 232653" src="https://github.com/user-attachments/assets/60cef219-97d3-49c5-8fdd-d54185ede7c7" />






