#!/usr/bin/env bash

set -euo pipefail

VERSION="0.1.0"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/data"
BASELINE_FILE="${DATA_DIR}/baseline.txt"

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

ensure_data_dir() {
  if ! mkdir -p -- "${DATA_DIR}"; then
    err "failed to create data directory: ${DATA_DIR}"
    exit 1
  fi
}

TMP_FILES=()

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
  local new_file
  local removed_file
  local unchanged_file
  local new_count
  local removed_count
  local unchanged_count
  local total_changes

  if [ ! -f "${BASELINE_FILE}" ]; then
    if ! cp -- "${scan_file}" "${BASELINE_FILE}"; then
      err "failed to create baseline file: ${BASELINE_FILE}"
      exit 1
    fi
    printf 'Initial baseline created: %s\n' "${BASELINE_FILE}"
    return 0
  fi

  new_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.new.XXXXXX")"
  removed_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.removed.XXXXXX")"
  unchanged_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.unchanged.XXXXXX")"
  register_tmp_file "${new_file}"
  register_tmp_file "${removed_file}"
  register_tmp_file "${unchanged_file}"

  comm -13 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${new_file}"
  comm -23 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${removed_file}"
  comm -12 <(sort -- "${BASELINE_FILE}") "${scan_file}" >"${unchanged_file}"

  new_count=$(wc -l < "${new_file}" | tr -d '[:space:]')
  removed_count=$(wc -l < "${removed_file}" | tr -d '[:space:]')
  unchanged_count=$(wc -l < "${unchanged_file}" | tr -d '[:space:]')
  total_changes=$((new_count + removed_count))

  printf 'Comparison against baseline: %s\n' "${BASELINE_FILE}"
  printf 'New (%s):\n' "${new_count}"
  if [ "${new_count}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  + %s\n' "${line}"
    done < "${new_file}"
  else
    printf '  (none)\n'
  fi

  printf 'Removed (%s):\n' "${removed_count}"
  if [ "${removed_count}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  - %s\n' "${line}"
    done < "${removed_file}"
  else
    printf '  (none)\n'
  fi

  printf 'Unchanged (%s):\n' "${unchanged_count}"
  if [ "${unchanged_count}" -gt 0 ]; then
    while IFS= read -r line; do
      printf '  = %s\n' "${line}"
    done < "${unchanged_file}"
  else
    printf '  (none)\n'
  fi

  if [ "${total_changes}" -eq 0 ]; then
    printf 'Summary: 0 changes discovered (%s unchanged).\n' "${unchanged_count}"
  else
    printf 'Summary: %s changes discovered (%s new, %s removed, %s unchanged).\n' \
      "${total_changes}" "${new_count}" "${removed_count}" "${unchanged_count}"
  fi

  if ! cp -- "${scan_file}" "${BASELINE_FILE}"; then
    err "failed to update baseline file: ${BASELINE_FILE}"
    exit 1
  fi
  printf 'Baseline updated: %s\n' "${BASELINE_FILE}"
}

main() {
  local scan_file

  check_os
  check_dependencies
  parse_args "$@"
  ensure_data_dir

  trap cleanup_tmp_files EXIT

  scan_file="$(mktemp "${TMPDIR:-/tmp}/diff-ensiv.scan.XXXXXX")"
  register_tmp_file "${scan_file}"

  printf 'Scanning target: %s\n' "${TARGET}"
  collect_scan "${scan_file}"
  compare_and_update_baseline "${scan_file}"
}

main "$@"
