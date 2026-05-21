#!/usr/bin/env bash
# HP 5 Series AI Noise Cancellation OFF worker for Linux endpoints
# Uses ddcutil to send HP vendor VCP command 0xE8 = 0x3300 to supported monitors.

set -uo pipefail

INSTALL_DIR="${INSTALL_DIR:-/opt/hp5series-ai-noise}"
LOG_DIR="${LOG_DIR:-/var/log/hp5series-ai-noise}"
LOG_FILE="${LOG_FILE:-$LOG_DIR/SetAINoiseOff.log}"
LOCK_FILE="${LOCK_FILE:-/tmp/hp5series-ai-noise-off.lock}"

VCP_CODE="${VCP_CODE:-0xE8}"
OFF_VALUE="${OFF_VALUE:-0x3300}"
RETRIES="${RETRIES:-3}"
RETRY_DELAY_SECONDS="${RETRY_DELAY_SECONDS:-5}"
SETVCP_RETRY_DELAY_SECONDS="${SETVCP_RETRY_DELAY_SECONDS:-1}"

VALID_MODELS=("534pm" "527pm" "524pm")

mkdir -p "$LOG_DIR" 2>/dev/null || true
if ! touch "$LOG_FILE" 2>/dev/null; then
    LOG_DIR="/tmp/hp5series-ai-noise"
    LOG_FILE="$LOG_DIR/SetAINoiseOff.log"
    mkdir -p "$LOG_DIR" 2>/dev/null || true
fi

log() {
    local message="$1"
    printf '%s : %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$message" >> "$LOG_FILE"
}

need_command() {
    command -v "$1" >/dev/null 2>&1
}

model_is_supported() {
    local text="${1,,}"
    local model
    for model in "${VALID_MODELS[@]}"; do
        if [[ "$text" == *"$model"* ]]; then
            return 0
        fi
    done
    return 1
}

extract_bus_number() {
    local block="$1"
    local bus_path
    bus_path="$(grep -Eo '/dev/i2c-[0-9]+' <<< "$block" | head -n 1 || true)"
    [[ -n "$bus_path" ]] || return 1
    sed -E 's#^/dev/i2c-##' <<< "$bus_path"
}

get_detect_output() {
    ddcutil detect 2>&1
}

get_target_buses() {
    local detect_output="$1"
    local blocks=()
    local block=""
    local line

    while IFS= read -r line; do
        if [[ "$line" =~ ^Display[[:space:]]+[0-9]+ ]]; then
            if [[ -n "$block" ]]; then
                blocks+=("$block")
            fi
            block="$line"$'\n'
        else
            block+="$line"$'\n'
        fi
    done <<< "$detect_output"

    if [[ -n "$block" ]]; then
        blocks+=("$block")
    fi

    local item bus
    for item in "${blocks[@]}"; do
        if model_is_supported "$item"; then
            bus="$(extract_bus_number "$item" || true)"
            if [[ -n "$bus" ]]; then
                printf '%s\n' "$bus"
            fi
        fi
    done | sort -u
}

set_ai_noise_off_on_bus() {
    local bus="$1"
    local attempt

    for attempt in $(seq 1 "$RETRIES"); do
        local output=""
        if output="$(ddcutil --bus "$bus" setvcp "$VCP_CODE" "$OFF_VALUE" 2>&1)"; then
            log "Set AI Noise Cancellation OFF succeeded on I2C bus $bus using VCP $VCP_CODE value $OFF_VALUE on attempt $attempt."
            return 0
        fi

        log "ddcutil setvcp failed on I2C bus $bus attempt $attempt. Output: $output"
        sleep "$SETVCP_RETRY_DELAY_SECONDS"
    done

    log "Unable to set AI Noise Cancellation OFF on I2C bus $bus after $RETRIES attempts."
    return 1
}

run_once() {
    if ! need_command ddcutil; then
        log "ddcutil is not installed or not in PATH. Cannot send DDC/CI VCP command."
        return 2
    fi

    local detect_output
    detect_output="$(get_detect_output)"

    if [[ -z "${detect_output//[[:space:]]/}" ]]; then
        log "ddcutil detect returned no output. No display buses were found."
        return 1
    fi

    local buses=()
    mapfile -t buses < <(get_target_buses "$detect_output")

    if [[ "${#buses[@]}" -eq 0 ]]; then
        log "No supported HP 5 Series monitor model detected. Supported models: ${VALID_MODELS[*]}. No VCP command was sent."
        log "ddcutil detect summary: $(tr '\n' ' ' <<< "$detect_output" | cut -c1-700)"
        return 1
    fi

    log "Supported HP 5 Series monitor bus targets detected: ${buses[*]}."

    local successes=0
    local bus
    for bus in "${buses[@]}"; do
        if set_ai_noise_off_on_bus "$bus"; then
            successes=$((successes + 1))
        fi
    done

    log "Target buses detected: ${#buses[@]}. Successes: $successes."
    [[ "$successes" -gt 0 ]]
}

main() {
    exec 9>"$LOCK_FILE"
    if ! flock -n 9; then
        log "Another instance is already running. Exiting."
        exit 0
    fi

    log "Starting AI Noise Cancellation OFF run."

    local run_attempt
    for run_attempt in $(seq 1 "$RETRIES"); do
        if run_once; then
            log "AI Noise Cancellation OFF run completed successfully."
            exit 0
        fi

        log "Run attempt $run_attempt did not apply successfully. Retrying after delay."
        sleep "$RETRY_DELAY_SECONDS"
    done

    log "AI Noise Cancellation OFF was not confirmed after retries."
    exit 1
}

main "$@"
