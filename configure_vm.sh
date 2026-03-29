#!/bin/bash
# =============================================================================
# File: local-vm/setup/configure_vm.sh
# Description: Post-install VM configuration — installs dependencies, sets up
#              directories, and prepares the VM for the auto-scale demo.
# Usage: sudo ./configure_vm.sh
# =============================================================================

set -e

log() { echo "[$(date '+%H:%M:%S')] $1"; }

log "Updating system packages..."
sudo apt-get update -y && sudo apt-get upgrade -y

log "Installing required packages..."
sudo apt-get install -y \
    python3 python3-pip python3-venv \
    curl wget git unzip htop \
    stress sysstat \
    net-tools ufw \
    docker.io

log "Enabling Docker..."
sudo systemctl enable docker
sudo systemctl start docker
sudo usermod -aG docker "$USER"

log "Creating app directories..."
sudo mkdir -p /opt/app /opt/autoscale /var/log

log "Installing Python dependencies..."
pip3 install flask psutil requests --break-system-packages 2>/dev/null || \
    pip3 install flask psutil requests

log "Configuring firewall rules..."
sudo ufw allow 22/tcp    # SSH
sudo ufw allow 5000/tcp  # Flask app
sudo ufw allow 9090/tcp  # Prometheus
sudo ufw allow 9100/tcp  # Node Exporter
sudo ufw allow 3000/tcp  # Grafana
sudo ufw --force enable

log "Installing gcloud CLI (Google Cloud SDK)..."
if ! command -v gcloud &> /dev/null; then
    curl -sSL https://sdk.cloud.google.com | bash -s -- --disable-prompts
    echo 'source /root/google-cloud-sdk/path.bash.inc' >> ~/.bashrc
    echo 'source /root/google-cloud-sdk/completion.bash.inc' >> ~/.bashrc
    log "gcloud installed. Run 'gcloud auth login' to authenticate."
else
    log "gcloud already installed: $(gcloud version 2>/dev/null | head -1)"
fi

log "VM configuration complete!"
echo ""
echo "Next steps:"
echo "  1. Run: sudo ./install_monitoring.sh"
echo "  2. Run: gcloud auth login"
echo "  3. Run: gcloud config set project YOUR_PROJECT_ID"
echo "  4. Start the app: python3 /opt/app/app.py &"
echo "  5. Enable monitor: sudo systemctl start autoscale-monitor"
