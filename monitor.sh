#!/bin/bash
# =============================================================================
# File: local-vm/autoscale/monitor.sh
# Description: Monitors local VM CPU, Memory, and Disk usage every 60 seconds.
#              When any metric exceeds THRESHOLD (75%), triggers auto-scaling
#              to a public cloud (GCP by default).
#
# Usage:
#   sudo chmod +x monitor.sh
#   sudo ./monitor.sh           # Run directly
#   sudo systemctl start autoscale-monitor   # Run as service
#
# Requirements:
#   - gcloud CLI authenticated (run: gcloud auth login)
#   - GCP project configured (run: gcloud config set project YOUR_PROJECT_ID)
# =============================================================================

# ── Configuration ────────────────────────────────────────────────────────────
THRESHOLD=75                          # Resource usage % to trigger scaling
POLL_INTERVAL=60                      # Seconds between each check
LOG_FILE="/var/log/autoscale.log"     # Log file path
SCALE_LOCK="/tmp/scaling_in_progress.lock"  # Prevent duplicate triggers
COOLDOWN=300                          # Seconds to wait before allowing re-scale

# GCP Configuration — EDIT THESE:
GCP_PROJECT="YOUR_GCP_PROJECT_ID"    # e.g. my-project-123
GCP_ZONE="us-central1-a"
GCP_MACHINE_TYPE="n1-standard-2"
GCP_IMAGE_FAMILY="ubuntu-2204-lts"
GCP_IMAGE_PROJECT="ubuntu-os-cloud"
GCP_NETWORK_TAG="http-server"

# Notification (optional — set Slack webhook URL):
SLACK_WEBHOOK=""   # e.g. https://hooks.slack.com/services/xxx/yyy/zzz

# ── Logging ──────────────────────────────────────────────────────────────────
log() {
    local level="$1"; shift
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $*" | tee -a "$LOG_FILE"
}

# ── Metric Collection ─────────────────────────────────────────────────────────
get_cpu_usage() {
    # Returns integer CPU usage percentage (0-100)
    top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d'%' -f1 | cut -d'.' -f1
}

get_mem_usage() {
    # Returns integer memory usage percentage (0-100)
    free | grep Mem | awk '{printf "%.0f", $3/$2 * 100}'
}

get_disk_usage() {
    # Returns integer disk usage percentage for root filesystem (0-100)
    df / | tail -1 | awk '{print $5}' | sed 's/%//'
}

# ── Notification ──────────────────────────────────────────────────────────────
send_notification() {
    local message="$1"
    log "INFO" "$message"
    if [ -n "$SLACK_WEBHOOK" ]; then
        curl -s -X POST "$SLACK_WEBHOOK" \
            -H 'Content-type: application/json' \
            --data "{\"text\":\"🚨 *Auto-Scale Alert* — $message\"}" \
            > /dev/null 2>&1
    fi
}

# ── Cloud Provisioning ────────────────────────────────────────────────────────
trigger_gcp_scale() {
    local cpu="$1" mem="$2" disk="$3"
    local instance_name="autoscale-vm-$(date +%s)"

    # Get path to startup script
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    STARTUP_SCRIPT="${SCRIPT_DIR}/../../cloud/gcp/deploy_app.sh"

    log "ALERT" "Threshold breached! CPU:${cpu}% MEM:${mem}% DISK:${disk}%"
    log "INFO"  "Provisioning GCP instance: $instance_name in $GCP_ZONE..."

    if gcloud compute instances create "$instance_name" \
        --project="$GCP_PROJECT" \
        --zone="$GCP_ZONE" \
        --machine-type="$GCP_MACHINE_TYPE" \
        --image-family="$GCP_IMAGE_FAMILY" \
        --image-project="$GCP_IMAGE_PROJECT" \
        --tags="$GCP_NETWORK_TAG" \
        --metadata-from-file startup-script="$STARTUP_SCRIPT" \
        --format="value(networkInterfaces[0].accessConfigs[0].natIP)" 2>>"$LOG_FILE"; then

        local ext_ip
        ext_ip=$(gcloud compute instances describe "$instance_name" \
            --zone="$GCP_ZONE" --project="$GCP_PROJECT" \
            --format="value(networkInterfaces[0].accessConfigs[0].natIP)" 2>/dev/null)

        log "SUCCESS" "GCP instance '$instance_name' created. External IP: $ext_ip"
        send_notification "Auto-scale triggered! GCP VM '$instance_name' provisioned. IP: $ext_ip"
        echo "$instance_name" >> "$LOG_FILE"
    else
        log "ERROR" "Failed to create GCP instance. Check gcloud auth and project settings."
        send_notification "Auto-scale FAILED for instance '$instance_name'. Check logs."
    fi
}

# ── Cooldown Management ───────────────────────────────────────────────────────
is_cooling_down() {
    if [ -f "$SCALE_LOCK" ]; then
        local lock_time
        lock_time=$(cat "$SCALE_LOCK")
        local now
        now=$(date +%s)
        local elapsed=$(( now - lock_time ))
        if [ "$elapsed" -lt "$COOLDOWN" ]; then
            log "INFO" "Cooldown active. ${elapsed}s elapsed of ${COOLDOWN}s. Skipping."
            return 0
        fi
    fi
    return 1
}

set_cooldown() {
    date +%s > "$SCALE_LOCK"
}

clear_cooldown() {
    rm -f "$SCALE_LOCK"
}

# ── Main Monitor Loop ─────────────────────────────────────────────────────────
main() {
    log "INFO" "=========================================="
    log "INFO" "Auto-Scale Monitor started"
    log "INFO" "Threshold: ${THRESHOLD}% | Poll: ${POLL_INTERVAL}s"
    log "INFO" "Cloud: GCP | Zone: $GCP_ZONE"
    log "INFO" "=========================================="

    while true; do
        CPU=$(get_cpu_usage)
        MEM=$(get_mem_usage)
        DISK=$(get_disk_usage)

        log "METRICS" "CPU: ${CPU}% | MEM: ${MEM}% | DISK: ${DISK}%"

        # Check if any metric exceeds threshold
        if [ "$CPU" -ge "$THRESHOLD" ] || \
           [ "$MEM" -ge "$THRESHOLD" ] || \
           [ "$DISK" -ge "$THRESHOLD" ]; then

            log "WARN" "THRESHOLD BREACHED — CPU:${CPU}% MEM:${MEM}% DISK:${DISK}%"

            if is_cooling_down; then
                log "INFO" "Scaling skipped (cooldown active)."
            else
                set_cooldown
                trigger_gcp_scale "$CPU" "$MEM" "$DISK"
            fi
        else
            log "OK" "All metrics within safe range."
        fi

        sleep "$POLL_INTERVAL"
    done
}

# Run
main
