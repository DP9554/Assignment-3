#!/bin/bash
# =============================================================================
# File: cloud/gcp/create_instance.sh
# Description: Manually provisions a GCP Compute Engine VM instance.
#              Run this to test cloud provisioning independently.
#
# Prerequisites:
#   gcloud auth login
#   gcloud config set project YOUR_PROJECT_ID
# =============================================================================

set -e

# ── Configuration — EDIT THESE ─────────────────────────────────────────────
PROJECT_ID="${GCP_PROJECT:-YOUR_GCP_PROJECT_ID}"
ZONE="${GCP_ZONE:-us-central1-a}"
MACHINE_TYPE="n1-standard-2"
IMAGE_FAMILY="ubuntu-2204-lts"
IMAGE_PROJECT="ubuntu-os-cloud"
INSTANCE_NAME="autoscale-vm-$(date +%s)"
STARTUP_SCRIPT="$(dirname "$0")/deploy_app.sh"

echo "======================================================"
echo " Provisioning GCP VM Instance"
echo "======================================================"
echo " Project     : $PROJECT_ID"
echo " Zone        : $ZONE"
echo " Machine     : $MACHINE_TYPE"
echo " Name        : $INSTANCE_NAME"
echo "======================================================"

# ── Verify gcloud is configured ───────────────────────────────────────────────
if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | grep -q "@"; then
    echo "ERROR: Not authenticated. Run: gcloud auth login"
    exit 1
fi

# ── Create firewall rule (if not exists) ─────────────────────────────────────
gcloud compute firewall-rules describe allow-autoscale-traffic \
    --project="$PROJECT_ID" &>/dev/null || \
gcloud compute firewall-rules create allow-autoscale-traffic \
    --project="$PROJECT_ID" \
    --allow="tcp:22,tcp:80,tcp:443,tcp:5000" \
    --target-tags="http-server" \
    --description="Allow traffic to auto-scaled VMs"

# ── Create VM instance ────────────────────────────────────────────────────────
gcloud compute instances create "$INSTANCE_NAME" \
    --project="$PROJECT_ID" \
    --zone="$ZONE" \
    --machine-type="$MACHINE_TYPE" \
    --image-family="$IMAGE_FAMILY" \
    --image-project="$IMAGE_PROJECT" \
    --tags="http-server" \
    --metadata-from-file startup-script="$STARTUP_SCRIPT" \
    --boot-disk-size="20GB" \
    --boot-disk-type="pd-standard"

# ── Get External IP ───────────────────────────────────────────────────────────
sleep 5
EXT_IP=$(gcloud compute instances describe "$INSTANCE_NAME" \
    --zone="$ZONE" --project="$PROJECT_ID" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo ""
echo "======================================================"
echo " Instance created successfully!"
echo " Name       : $INSTANCE_NAME"
echo " External IP: $EXT_IP"
echo " App URL    : http://$EXT_IP:5000"
echo " SSH        : gcloud compute ssh $INSTANCE_NAME --zone=$ZONE"
echo "======================================================"

# ── List all auto-scale instances ─────────────────────────────────────────────
echo ""
echo "All auto-scale instances:"
gcloud compute instances list \
    --project="$PROJECT_ID" \
    --filter="name:autoscale-vm" \
    --format="table(name,zone,machineType,networkInterfaces[0].accessConfigs[0].natIP,status)"
