#!/usr/bin/env bash

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/data"
PID_FILE="${DATA_DIR}/test-ports.pids"

OPEN_PORTS=(8081 8082)
EXTRA_PORTS=(9090 9091)

usage() {
    echo "Usage: ${SCRIPT_NAME} {open|extra|revert}"
    echo "  open    Start dummy listeners on ${OPEN_PORTS[*]}"
    echo "  extra   Start dummy listeners on ${EXTRA_PORTS[*]}"
    echo "  revert  Stop all dummy listeners started by this script"
    exit 1
}

ensure_data_dir() {
    mkdir -p "${DATA_DIR}"
    touch "${PID_FILE}"
}

is_pid_alive() {
    local pid="$1"
    kill -0 "${pid}" 2>/dev/null
}

port_already_tracked() {
    local port="$1"
    grep -q ":${port}$" "${PID_FILE}" 2>/dev/null
}

wait_for_listener() {
    local port="$1"
    local tries=20

    while (( tries > 0 )); do
        if (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null; then
            exec 3>&- 3<&-
            return 0
        fi
        sleep 0.1
        ((tries--))
    done

    echo "[!] Warning: listener on port ${port} did not come up in time" >&2
    return 1
}

start_listener() {
    local port="$1"

    if port_already_tracked "${port}"; then
        echo "[*] Port ${port} is already tracked, skipping."
        return
    fi

    python3 -c "
import socket, time
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', ${port}))
s.listen(5)
while True:
    time.sleep(3600)
" &
    local pid=$!

    echo "${pid}:${port}" >> "${PID_FILE}"
    wait_for_listener "${port}"
    echo "[+] Started dummy listener on 127.0.0.1:${port} (pid ${pid})"
}

cmd_open() {
    ensure_data_dir
    for port in "${OPEN_PORTS[@]}"; do
        start_listener "${port}"
    done
}

cmd_extra() {
    ensure_data_dir
    for port in "${EXTRA_PORTS[@]}"; do
        start_listener "${port}"
    done
}

cmd_revert() {
    ensure_data_dir

    if [[ ! -s "${PID_FILE}" ]]; then
        echo "[*] No tracked listeners to revert."
        return
    fi

    while IFS=: read -r pid port; do
        [[ -z "${pid}" ]] && continue

        if is_pid_alive "${pid}"; then
            kill "${pid}" 2>/dev/null
            wait "${pid}" 2>/dev/null || true
            echo "[-] Stopped dummy listener on 127.0.0.1:${port} (pid ${pid})"
        else
            echo "[*] Pid ${pid} (port ${port}) already stopped, nothing to do."
        fi
    done < "${PID_FILE}"

    : > "${PID_FILE}"
}

case "${1:-}" in
    open)
        cmd_open
        ;;
    extra)
        cmd_extra
        ;;
    revert)
        cmd_revert
        ;;
    *)
        usage
        ;;
esac
