#!/usr/bin/env bash

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/data"
PID_FILE="${DATA_DIR}/test-ports.pids"
LISTENER_MARKER="diff-ensiv-test-ports-listener"

RECORDS=()
SPAWNED_PID=""

usage() {
  cat <<EOF
Usage:
  ${SCRIPT_NAME} <open|extra|revert>

Simulate port changes on 127.0.0.1 for testing diff-ensiv.

Commands:
  open     Start dummy TCP listeners on 127.0.0.1:8081 and 127.0.0.1:8082
  extra    Start dummy TCP listeners on 127.0.0.1:9090 and 127.0.0.1:9091
  revert   Stop listeners started by this script and remove ${PID_FILE}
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

check_dependencies() {
  local missing=0
  local cmd
  for cmd in python3 sort mktemp mv; do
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

ensure_data_dir() {
  if ! mkdir -p -- "${DATA_DIR}"; then
    err "failed to create directory: ${DATA_DIR}"
    exit 1
  fi
}

load_records() {
  local line
  local port
  local pid

  RECORDS=()
  if [ ! -f "${PID_FILE}" ]; then
    return 0
  fi

  while IFS= read -r line || [ -n "${line}" ]; do
    [[ "${line}" =~ ^[[:space:]]*$ ]] && continue
    read -r port pid <<< "${line}"
    if [[ "${port}" =~ ^[0-9]+$ ]] && [[ "${pid}" =~ ^[0-9]+$ ]]; then
      RECORDS+=("${port} ${pid}")
    else
      err "ignoring malformed line in ${PID_FILE}: ${line}"
    fi
  done < "${PID_FILE}"
}

save_records() {
  local tmp_file
  local entry

  tmp_file="$(mktemp "${DATA_DIR}/test-ports.pids.XXXXXX")"
  if [ "${#RECORDS[@]}" -gt 0 ]; then
    printf '%s\n' "${RECORDS[@]}" | sort -n > "${tmp_file}"
  else
    : > "${tmp_file}"
  fi

  if ! mv -f -- "${tmp_file}" "${PID_FILE}"; then
    rm -f -- "${tmp_file}"
    err "failed to write PID file: ${PID_FILE}"
    exit 1
  fi
}

recorded_pid() {
  local port="$1"
  local entry
  local p
  local pid

  if [ "${#RECORDS[@]}" -eq 0 ]; then
    return 1
  fi

  for entry in "${RECORDS[@]}"; do
    read -r p pid <<< "${entry}"
    if [ "${p}" = "${port}" ]; then
      printf '%s\n' "${pid}"
      return 0
    fi
  done
  return 1
}

is_our_listener() {
  local pid="$1"
  local cmdline=""

  if [ -r "/proc/${pid}/cmdline" ]; then
    cmdline="$(tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null || true)"
  elif command -v ps >/dev/null 2>&1; then
    cmdline="$(ps -p "${pid}" -o command= 2>/dev/null || true)"
  fi

  [[ "${cmdline}" == *"${LISTENER_MARKER}"* && "${cmdline}" == *"${PID_FILE}"* ]]
}

start_listener() {
  local port="$1"
  local i

  python3 -c '
import signal, socket, sys
# Minimal loopback-only dummy TCP listener; no data is served.
signal.signal(signal.SIGHUP, signal.SIG_IGN)
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", int(sys.argv[1])))
sock.listen(5)
while True:
    conn, _ = sock.accept()
    conn.close()
' "${port}" "${LISTENER_MARKER}" "${PID_FILE}" >/dev/null 2>&1 &

  SPAWNED_PID="$!"
  disown "${SPAWNED_PID}" 2>/dev/null || true

  for ((i = 0; i < 20; i++)); do
    if ! kill -0 "${SPAWNED_PID}" 2>/dev/null; then
      err "failed to start listener on 127.0.0.1:${port} (port may be in use)"
      return 1
    fi
    if is_our_listener "${SPAWNED_PID}"; then
      return 0
    fi
    sleep 0.05
  done

  err "unable to verify listener on 127.0.0.1:${port}"
  return 1
}

start_ports() {
  local port
  local started=0

  check_dependencies
  ensure_data_dir
  load_records

  for port in "$@"; do
    if recorded_pid "${port}" >/dev/null; then
      printf 'Port %s already recorded in %s, skipping.\n' "${port}" "${PID_FILE}"
      continue
    fi

    if ! start_listener "${port}"; then
      continue
    fi

    RECORDS+=("${port} ${SPAWNED_PID}")
    started=$((started + 1))
    printf 'Started dummy listener on 127.0.0.1:%s (pid %s)\n' "${port}" "${SPAWNED_PID}"
  done

  if [ "${started}" -gt 0 ] || [ -f "${PID_FILE}" ]; then
    save_records
  fi
  printf '%s listener(s) started.\n' "${started}"
}

revert_ports() {
  local entry
  local port
  local pid
  local stopped=0
  local stale=0
  local i

  if [ ! -f "${PID_FILE}" ]; then
    printf 'No PID file found: %s\n' "${PID_FILE}"
    return 0
  fi

  load_records
  if [ "${#RECORDS[@]}" -gt 0 ]; then
    for entry in "${RECORDS[@]}"; do
      read -r port pid <<< "${entry}"

      if ! kill -0 "${pid}" 2>/dev/null; then
        printf 'Stale entry for port %s (pid %s not running), removing.\n' "${port}" "${pid}"
        stale=$((stale + 1))
        continue
      fi

      if ! is_our_listener "${pid}"; then
        err "refusing to stop pid ${pid} for port ${port}: not a listener started by this script"
        continue
      fi

      if ! kill -TERM "${pid}" 2>/dev/null; then
        printf 'Stale entry for port %s (pid %s already stopped), removing.\n' "${port}" "${pid}"
        stale=$((stale + 1))
        continue
      fi

      for ((i = 0; i < 10; i++)); do
        if ! kill -0 "${pid}" 2>/dev/null; then
          break
        fi
        sleep 0.05
      done

      if kill -0 "${pid}" 2>/dev/null && is_our_listener "${pid}"; then
        kill -KILL "${pid}" 2>/dev/null || true
      fi

      printf 'Stopped listener on 127.0.0.1:%s (pid %s)\n' "${port}" "${pid}"
      stopped=$((stopped + 1))
    done
  fi

  rm -f -- "${PID_FILE}"
  printf 'Reverted: %s stopped, %s stale removed. PID file removed.\n' "${stopped}" "${stale}"
}

main() {
  local subcommand="${1:-}"

  case "${subcommand}" in
    open)
      if [ "$#" -ne 1 ]; then
        die_usage "open takes no arguments."
      fi
      start_ports 8081 8082
      ;;
    extra)
      if [ "$#" -ne 1 ]; then
        die_usage "extra takes no arguments."
      fi
      start_ports 9090 9091
      ;;
    revert)
      if [ "$#" -ne 1 ]; then
        die_usage "revert takes no arguments."
      fi
      revert_ports
      ;;
    "")
      die_usage "missing subcommand."
      ;;
    *)
      die_usage "unknown subcommand: ${subcommand}"
      ;;
  esac
}

main "$@"
