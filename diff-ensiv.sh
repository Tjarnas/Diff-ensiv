#!/usr/bin/env bash

set -euo pipefail

VERSION="0.1.0"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/data"
BASELINE_FILE="${DATA_DIR}/baseline.txt"
REPORTS_DIR="${SCRIPT_DIR}/reports"
LOGO_FILE="${SCRIPT_DIR}/assets/Diff-ensiv.png"

usage() {
  cat <<EOF
Usage:
  ${SCRIPT_NAME} -t <target> [options]

Collect and compare a technical snapshot for a target.

Options:
  -t <target>      Target host, IP, or domain to monitor (required)
  -h, --help       Show this help text and exit
  -v, --version    Show version information and exit

Examples:
  ${SCRIPT_NAME} -t 192.168.1.10
  ${SCRIPT_NAME} -t example.com
  ${SCRIPT_NAME} --help
  ${SCRIPT_NAME} --version
EOF
}

err() {
  printf '%s: %s\n' "${SCRIPT_NAME}" "$*" >&2
}

die_usage() {
  err "$*"
  printf '\n' >&2
  usage >&2
  exit 2
}

check_os() {
  local os
  os="$(uname -s 2>/dev/null || true)"
  case "${os}" in
    Linux|Darwin)
      ;;
    *)
      err "unsupported operating system: ${os:-unknown}. Supported: Linux, Darwin."
      exit 1
      ;;
  esac
}

check_dependencies() {
  local missing=0
  local cmd
  for cmd in comm diff sort nmap; do
    if ! command -v "${cmd}" >/dev/null 2>&1; then
      err "required dependency not found: ${cmd}"
      missing=1
    fi
  done

  if [ "${missing}" -ne 0 ]; then
    err "please install the missing dependencies and try again."
    exit 1
  fi
}

parse_args() {
  TARGET=""

  if [ "$#" -eq 0 ]; then
    die_usage "missing required arguments."
  fi

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -v|--version)
        printf '%s %s\n' "${SCRIPT_NAME}" "${VERSION}"
        exit 0
        ;;
      -t)
        if [ "$#" -lt 2 ]; then
          die_usage "option -t requires a target argument."
        fi
        if [[ "$2" == -* ]]; then
          die_usage "option -t requires a target argument."
        fi
        TARGET="$2"
        shift 2
        ;;
      --)
        shift
        if [ "$#" -gt 0 ]; then
          die_usage "unexpected argument: $1"
        fi
        break
        ;;
      -*)
        die_usage "unknown option: $1"
        ;;
      *)
        die_usage "unexpected argument: $1"
        ;;
    esac
  done

  if [ -z "${TARGET}" ]; then
    die_usage "missing required option: -t <target>."
  fi

  if [[ "${TARGET}" =~ [[:space:]] ]]; then
    err "invalid target (contains whitespace): ${TARGET}"
    exit 1
  fi
}

ensure_dirs() {
  local dir
  for dir in "${DATA_DIR}" "${REPORTS_DIR}"; do
    if ! mkdir -p -- "${dir}"; then
      err "failed to create directory: ${dir}"
      exit 1
    fi
  done
}

TMP_FILES=()
NEW_FILE=""
REMOVED_FILE=""
UNCHANGED_FILE=""
NEW_COUNT=0
REMOVED_COUNT=0
UNCHANGED_COUNT=0
REPORT_STATE="no_changes"

cleanup_tmp_files() {
  local f
  for f in "${TMP_FILES[@]:-}"; do
    [ -n "${f}" ] && rm -f -- "${f}"
  done
}

register_tmp_file() {
  TMP_FILES+=("$1")
}

collect_scan() {
  local output_file="$1"
  local raw_file
  local nmap_err_file

  raw_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.nmap.XXXXXX")"
  nmap_err_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.nmap.err.XXXXXX")"
  register_tmp_file "${raw_file}"
  register_tmp_file "${nmap_err_file}"

  if ! nmap --open -Pn -n -- "${TARGET}" >"${raw_file}" 2>"${nmap_err_file}"; then
    err "nmap scan failed for target: ${TARGET}"
    if [ -s "${nmap_err_file}" ]; then
      cat -- "${nmap_err_file}" >&2
    fi
    exit 1
  fi

  # Keep only open port lines to avoid timestamps and other variable noise.
  grep -E '^[0-9]+/(tcp|udp)' "${raw_file}" | sort >"${output_file}" || true
}

compare_and_update_baseline() {
  local scan_file="$1"
  local total_changes
  local line

  if [ ! -f "${BASELINE_FILE}" ]; then
    if ! cp -- "${scan_file}" "${BASELINE_FILE}"; then
      err "failed to create baseline file: ${BASELINE_FILE}"
      exit 1
    fi
    REPORT_STATE="baseline_created"
    printf 'Initial baseline created: %s\n' "${BASELINE_FILE}"
    return 0
  fi

  NEW_FILE="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.new.XXXXXX")"
  REMOVED_FILE="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.removed.XXXXXX")"
  UNCHANGED_FILE="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.unchanged.XXXXXX")"
  register_tmp_file "${NEW_FILE}"
  register_tmp_file "${REMOVED_FILE}"
  register_tmp_file "${UNCHANGED_FILE}"

  comm -13 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${NEW_FILE}"
  comm -23 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${REMOVED_FILE}"
  comm -12 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${UNCHANGED_FILE}"

  NEW_COUNT=$(wc -l < "${NEW_FILE}" | tr -d '[:space:]')
  REMOVED_COUNT=$(wc -l < "${REMOVED_FILE}" | tr -d '[:space:]')
  UNCHANGED_COUNT=$(wc -l < "${UNCHANGED_FILE}" | tr -d '[:space:]')
  total_changes=$((NEW_COUNT + REMOVED_COUNT))
  REPORT_STATE="no_changes"
  if [ "${total_changes}" -gt 0 ]; then
    REPORT_STATE="changes"
  fi

  printf 'Comparison against baseline: %s\n' "${BASELINE_FILE}"
  printf 'New (%s):\n' "${NEW_COUNT}"
  if [ "${NEW_COUNT}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  + %s\n' "${line}"
    done < "${NEW_FILE}"
  else
    printf '  (none)\n'
  fi

  printf 'Removed (%s):\n' "${REMOVED_COUNT}"
  if [ "${REMOVED_COUNT}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  - %s\n' "${line}"
    done < "${REMOVED_FILE}"
  else
    printf '  (none)\n'
  fi

  printf 'Unchanged (%s):\n' "${UNCHANGED_COUNT}"
  if [ "${UNCHANGED_COUNT}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  = %s\n' "${line}"
    done < "${UNCHANGED_FILE}"
  else
    printf '  (none)\n'
  fi

  if [ "${total_changes}" -eq 0 ]; then
    printf 'Summary: 0 changes discovered (%s unchanged).\n' "${UNCHANGED_COUNT}"
  else
    printf 'Summary: %s changes discovered (%s new, %s removed, %s unchanged).\n' \
      "${total_changes}" "${NEW_COUNT}" "${REMOVED_COUNT}" "${UNCHANGED_COUNT}"
  fi

  if ! cp -- "${scan_file}" "${BASELINE_FILE}"; then
    err "failed to update baseline file: ${BASELINE_FILE}"
    exit 1
  fi
  printf 'Baseline updated: %s\n' "${BASELINE_FILE}"
}

html_escape() {
  printf '%s' "$1" | sed \
    -e 's/&/\&amp;/g' \
    -e 's/</\&lt;/g' \
    -e 's/>/\&gt;/g' \
    -e 's/"/\&quot;/g' \
    -e "s/'/\&apos;/g"
}

render_lines_html() {
  local input_file="$1"
  local css_class="$2"
  local prefix="$3"
  local line
  local html=""

  if [ -n "${input_file}" ] && [ -s "${input_file}" ]; then
    while IFS= read -r line; do
      html+="      <li class=\"${css_class}\">${prefix} $(html_escape "${line}")</li>"$'\n'
    done < "${input_file}"
  else
    html="      <li class=\"none\">(none)</li>"$'\n'
  fi

  printf '%s' "${html}"
}

generate_html_report() {
  local report_date
  local timestamp
  local report_file
  local logo_src
  local status_class
  local status_text
  local status_text_html
  local new_html
  local removed_html
  local unchanged_html

  report_date="$(date '+%Y-%m-%d')"
  timestamp="$(date '+%Y-%m-%d %H:%M:%S %Z')"
  report_file="${REPORTS_DIR}/report_${report_date}.html"

  logo_src="../assets/Diff-ensiv.png"
  if [ -f "${LOGO_FILE}" ] && command -v base64 >/dev/null 2>&1; then
    logo_src="data:image/png;base64,$(base64 < "${LOGO_FILE}" | tr -d '\n')"
  fi

  case "${REPORT_STATE}" in
    baseline_created)
      status_class="baseline"
      status_text="Initial baseline created: ${BASELINE_FILE}"
      ;;
    no_changes)
      status_class="ok"
      status_text="0 ändringar upptäckta"
      ;;
    *)
      status_class="changed"
      status_text="$((NEW_COUNT + REMOVED_COUNT)) ändringar upptäckta (${NEW_COUNT} new, ${REMOVED_COUNT} removed, ${UNCHANGED_COUNT} unchanged)"
      ;;
  esac
  status_text_html="$(html_escape "${status_text}")"

  new_html="$(render_lines_html "${NEW_FILE}" "new" "+")"
  removed_html="$(render_lines_html "${REMOVED_FILE}" "removed" "-")"
  unchanged_html="$(render_lines_html "${UNCHANGED_FILE}" "unchanged" "=")"

  if ! cat > "${report_file}" <<EOF
<!DOCTYPE html>
<html lang="sv">
<head>
  <meta charset="UTF-8">
  <title>Diff-ensiv report — $(html_escape "${TARGET}") — ${report_date}</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; margin: 2rem auto; max-width: 60rem; color: #e2e8f0; background: #000000; line-height: 1.5; }
    header { display: flex; align-items: center; gap: 1.5rem; border-bottom: 1px solid #27272a; padding-bottom: 1rem; }
    header img { max-width: 180px; height: auto; }
    h1, h2 { color: #f8fafc; }
    h1 { margin: 0; font-size: 1.6rem; }
    .meta { color: #94a3b8; font-size: 0.9rem; }
    .status { padding: 0.75rem 1rem; border-radius: 6px; font-weight: 600; }
    .status.ok { background: #052e16; color: #4ade80; }
    .status.changed { background: #431407; color: #fb923c; }
    .status.baseline { background: #0c1f45; color: #60a5fa; }
    section { background: #111114; border: 1px solid #27272a; border-radius: 6px; padding: 0.5rem 1.25rem; margin: 1rem 0; }
    ul { list-style: none; padding: 0; }
    li { padding: 0.25rem 0.5rem; border-radius: 4px; font-family: ui-monospace, monospace; }
    li.new { color: #4ade80; background: #052e16; }
    li.removed { color: #f87171; background: #3b0d0d; }
    li.unchanged { color: #cbd5e1; }
    li.none { color: #64748b; font-family: inherit; }
  </style>
</head>
<body>
  <header>
    <img src="${logo_src}" alt="Diff-ensiv logo">
    <div>
      <h1>Diff-ensiv report</h1>
      <p class="meta">Target: $(html_escape "${TARGET}")<br>
      Timestamp: ${timestamp}</p>
    </div>
  </header>

  <p class="status ${status_class}">${status_text_html}</p>

  <section>
    <h2>New (${NEW_COUNT})</h2>
    <ul>
${new_html}    </ul>
  </section>

  <section>
    <h2>Removed (${REMOVED_COUNT})</h2>
    <ul>
${removed_html}    </ul>
  </section>

  <section>
    <h2>Unchanged (${UNCHANGED_COUNT})</h2>
    <ul>
${unchanged_html}    </ul>
  </section>
</body>
</html>
EOF
  then
    err "failed to write HTML report: ${report_file}"
    exit 1
  fi

  printf 'HTML report generated: %s\n' "${report_file}"
}

main() {
  local scan_file

  check_os
  check_dependencies
  parse_args "$@"
  ensure_dirs

  trap cleanup_tmp_files EXIT

  scan_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.scan.XXXXXX")"
  register_tmp_file "${scan_file}"

  printf 'Scanning target: %s\n' "${TARGET}"
  collect_scan "${scan_file}"
  compare_and_update_baseline "${scan_file}"
  generate_html_report
}

main "$@"
