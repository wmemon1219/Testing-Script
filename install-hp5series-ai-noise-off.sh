#!/usr/bin/env bash
# HP 5 Series AI Noise Cancellation OFF installer for Linux endpoints
# Stages the worker, creates recurring execution through systemd timer or cron fallback.

set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-/opt/hp5series-ai-noise}"
LOG_DIR="${LOG_DIR:-/var/log/hp5series-ai-noise}"
SERVICE_NAME="hp5series-ai-noise-off"
WORKER_NAME="SetAINoiseOff.sh"
INSTALL_LOG="$LOG_DIR/install.log"
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() {
    local message="$1"
    mkdir -p "$LOG_DIR"
    printf '%s : %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$message" | tee -a "$INSTALL_LOG"
}

require_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        echo "This installer must be run as root or with sudo." >&2
        exit 1
    fi
}

install_worker() {
    local source_worker="$SOURCE_DIR/$WORKER_NAME"
    local target_worker="$INSTALL_DIR/$WORKER_NAME"

    if [[ ! -f "$source_worker" ]]; then
        echo "Worker script not found: $source_worker" >&2
        exit 1
    fi

    mkdir -p "$INSTALL_DIR" "$LOG_DIR"
    cp -f "$source_worker" "$target_worker"
    chmod 0755 "$target_worker"
    chown root:root "$target_worker" 2>/dev/null || true
    chmod 0755 "$INSTALL_DIR"
    chmod 0755 "$LOG_DIR"

    log "Copied worker script to $target_worker."
}

check_dependencies() {
    if ! command -v ddcutil >/dev/null 2>&1; then
        log "WARNING: ddcutil was not found. Install ddcutil before expecting the worker to control the monitor."
    else
        log "ddcutil found: $(command -v ddcutil)."
    fi

    if command -v modprobe >/dev/null 2>&1; then
        modprobe i2c-dev 2>/dev/null || log "WARNING: Unable to load i2c-dev module. It may already be loaded or unavailable on this platform."
    fi

    if compgen -G "/dev/i2c-*" >/dev/null; then
        log "I2C device nodes detected."
    else
        log "WARNING: No /dev/i2c-* device nodes detected at install time. External monitor DDC/CI access may not be available yet."
    fi
}

install_systemd_timer() {
    local worker="$INSTALL_DIR/$WORKER_NAME"
    local service_file="/etc/systemd/system/${SERVICE_NAME}.service"
    local timer_file="/etc/systemd/system/${SERVICE_NAME}.timer"

    cat > "$service_file" <<SERVICE
[Unit]
Description=HP 5 Series AI Noise Cancellation OFF worker
After=graphical.target

[Service]
Type=oneshot
ExecStart=$worker
Nice=10
SERVICE

    cat > "$timer_file" <<TIMER
[Unit]
Description=Run HP 5 Series AI Noise Cancellation OFF worker every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
AccuracySec=30s
Persistent=true
Unit=${SERVICE_NAME}.service

[Install]
WantedBy=timers.target
TIMER

    systemctl daemon-reload
    systemctl enable --now "${SERVICE_NAME}.timer"
    log "Created and enabled systemd timer ${SERVICE_NAME}.timer."

    # Try one immediate run. Do not fail install if this fails because monitor may not be connected yet.
    if systemctl start "${SERVICE_NAME}.service"; then
        log "Immediate worker run requested successfully."
    else
        log "Immediate worker run did not complete successfully. Timer will continue retrying."
    fi
}

install_cron_fallback() {
    local cron_file="/etc/cron.d/${SERVICE_NAME}"
    cat > "$cron_file" <<CRON
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/5 * * * * root $INSTALL_DIR/$WORKER_NAME >/dev/null 2>&1
CRON
    chmod 0644 "$cron_file"
    log "systemd not detected. Created cron fallback at $cron_file."
}

main() {
    require_root
    mkdir -p "$LOG_DIR"
    log "Starting HP 5 Series AI Noise Cancellation OFF Linux installer."
    install_worker
    check_dependencies

    if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
        install_systemd_timer
    else
        install_cron_fallback
    fi

    log "Installation completed. Runtime log: $LOG_DIR/SetAINoiseOff.log"
    echo "Installed HP 5 Series AI Noise Cancellation OFF Linux package."
}

main "$@"
