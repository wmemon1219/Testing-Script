#!/usr/bin/env bash
# Basic verification helper for HP 5 Series AI Noise Cancellation OFF Linux package.

set -uo pipefail

INSTALL_DIR="${INSTALL_DIR:-/opt/hp5series-ai-noise}"
LOG_DIR="${LOG_DIR:-/var/log/hp5series-ai-noise}"
SERVICE_NAME="hp5series-ai-noise-off"

printf 'Install directory: '
[[ -d "$INSTALL_DIR" ]] && echo "Present" || echo "Missing"

printf 'Worker script: '
[[ -x "$INSTALL_DIR/SetAINoiseOff.sh" ]] && echo "Present/executable" || echo "Missing/not executable"

printf 'ddcutil: '
command -v ddcutil >/dev/null 2>&1 && ddcutil --version | head -n 1 || echo "Missing"

printf 'I2C device nodes: '
if compgen -G "/dev/i2c-*" >/dev/null; then
    ls /dev/i2c-* | tr '\n' ' '; echo
else
    echo "None detected"
fi

if command -v systemctl >/dev/null 2>&1; then
    echo
    echo "systemd timer status:"
    systemctl --no-pager --full status "${SERVICE_NAME}.timer" 2>/dev/null || true
fi

echo
if [[ -f "$LOG_DIR/SetAINoiseOff.log" ]]; then
    echo "Recent runtime log:"
    tail -n 30 "$LOG_DIR/SetAINoiseOff.log"
else
    echo "Runtime log not found: $LOG_DIR/SetAINoiseOff.log"
fi
