#!/usr/bin/env bash

set -euo pipefail

VERSION="0.1.0"
SCRIPT_NAME="$(basename "$0")"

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
  for cmd in diff sort; do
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

main() {
  check_os
  check_dependencies
  parse_args "$@"

  printf 'Target validated: %s\n' "${TARGET}"
}

main "$@"
