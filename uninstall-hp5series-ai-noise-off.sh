#!/usr/bin/env bash
# HP 5 Series AI Noise Cancellation OFF uninstaller for Linux endpoints

set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-/opt/hp5series-ai-noise}"
LOG_DIR="${LOG_DIR:-/var/log/hp5series-ai-noise}"
SERVICE_NAME="hp5series-ai-noise-off"
UNINSTALL_LOG="$LOG_DIR/uninstall.log"

log() {
    local message="$1"
    mkdir -p "$LOG_DIR"
    printf '%s : %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$message" | tee -a "$UNINSTALL_LOG"
}

require_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        echo "This uninstaller must be run as root or with sudo." >&2
        exit 1
    fi
}

main() {
    require_root
    log "Starting HP 5 Series AI Noise Cancellation OFF Linux uninstall."

    if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now "${SERVICE_NAME}.timer" 2>/dev/null || true
        systemctl stop "${SERVICE_NAME}.service" 2>/dev/null || true
        rm -f "/etc/systemd/system/${SERVICE_NAME}.timer" "/etc/systemd/system/${SERVICE_NAME}.service"
        systemctl daemon-reload 2>/dev/null || true
        log "Removed systemd service/timer if present."
    fi

    if [[ -f "/etc/cron.d/${SERVICE_NAME}" ]]; then
        rm -f "/etc/cron.d/${SERVICE_NAME}"
        log "Removed cron fallback /etc/cron.d/${SERVICE_NAME}."
    fi

    if [[ -d "$INSTALL_DIR" ]]; then
        rm -rf "$INSTALL_DIR"
        log "Removed install directory $INSTALL_DIR."
    else
        log "Install directory $INSTALL_DIR was not found."
    fi

    log "Uninstall completed. Logs were left at $LOG_DIR for audit/troubleshooting."
    echo "Uninstalled HP 5 Series AI Noise Cancellation OFF Linux package. Logs remain at $LOG_DIR."
}

main "$@"
