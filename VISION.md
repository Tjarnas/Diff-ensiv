# VISION.md — Diff-ensiv 

## Vision & Problem Statement 
Recurring security checks in the terminal (such as inspecting open ports, DNS records, or HTTP headers) often produce long, hard-to-read text outputs where small but critical changes are easily overlooked. 

**Diff-ensiv** solves this by automating the collection of a technical snapshot, comparing it against the previous run (baseline), and presenting the differences — new items in green and removed items in red — in a clean, local HTML report in under five seconds. 

## Target Audience 
This tool is built for IT and cybersecurity students, junior security analysts, and system administrators who need a beginner-friendly, reliable, and traceable way to monitor changes in their own lab or test environments. 

## Scope & Boundaries — What Diff-ensiv Must NOT Do 
- **No Unauthorized Scanning:** The script is a defensive monitoring tool and must never be used to scan external systems or networks without explicit permission. 
- **No Personal Data Collection (GDPR):** The script must strictly collect technical service data and never gather or store personal names, email addresses, or other personally identifiable information. 
- **No Scope Creep in v1.0:** The core workflow (single data source, cleanup, baseline, diff, and HTML report) must work reliably before any additional features are added. 

## Future Development (Post-v1.0 MVP) 
Once version 1.0 is tested and verified, the long-term roadmap for the project includes: 
1. **Automated Notifications:** Send alerts to Discord or email when critical changes are detected between runs. 
2. **Multiple Targets & Parallelization:** Support monitoring multiple domains or lab servers simultaneously. 
3. **Scheduled Execution:** Integration and documentation for automated runs via `cron` or systemd timers. 
4. **Additional Data Sources:** Modular support for combining multiple checks (e.g., ports, DNS, and HTTP headers) in the same report.