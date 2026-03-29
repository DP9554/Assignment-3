#!/bin/bash
# =============================================================================
# File: local-vm/setup/install_monitoring.sh
# Description: Installs Node Exporter, Prometheus, and Grafana on Ubuntu 22.04
# Usage: sudo ./install_monitoring.sh
# =============================================================================

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log() { echo -e "${GREEN}[INSTALL]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

NODE_EXPORTER_VERSION="1.7.0"
PROMETHEUS_VERSION="2.48.0"

log "Starting monitoring stack installation..."
sudo apt-get update -y
sudo apt-get install -y curl wget tar adduser libfontconfig1 apt-transport-https software-properties-common

# ── Node Exporter ──────────────────────────────────────────────────────────
log "Installing Node Exporter v${NODE_EXPORTER_VERSION}..."
cd /tmp
wget -q "https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VERSION}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz"
tar xzf "node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz"
sudo cp "node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64/node_exporter" /usr/local/bin/
sudo useradd --no-create-home --shell /bin/false node_exporter 2>/dev/null || true

sudo tee /etc/systemd/system/node_exporter.service > /dev/null << 'EOF'
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable node_exporter
sudo systemctl start node_exporter
log "Node Exporter running on port 9100 ✓"

# ── Prometheus ──────────────────────────────────────────────────────────────
log "Installing Prometheus v${PROMETHEUS_VERSION}..."
cd /tmp
wget -q "https://github.com/prometheus/prometheus/releases/download/v${PROMETHEUS_VERSION}/prometheus-${PROMETHEUS_VERSION}.linux-amd64.tar.gz"
tar xzf "prometheus-${PROMETHEUS_VERSION}.linux-amd64.tar.gz"
sudo cp "prometheus-${PROMETHEUS_VERSION}.linux-amd64/prometheus" /usr/local/bin/
sudo cp "prometheus-${PROMETHEUS_VERSION}.linux-amd64/promtool" /usr/local/bin/
sudo mkdir -p /etc/prometheus /var/lib/prometheus
sudo useradd --no-create-home --shell /bin/false prometheus 2>/dev/null || true

# Copy prometheus config from repo if available, else write default
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
PROM_CONFIG="${REPO_ROOT}/local-vm/monitoring/prometheus.yml"

if [ -f "$PROM_CONFIG" ]; then
    sudo cp "$PROM_CONFIG" /etc/prometheus/prometheus.yml
    log "Copied prometheus.yml from repo."
else
    sudo tee /etc/prometheus/prometheus.yml > /dev/null << 'EOF'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'node_exporter'
    static_configs:
      - targets: ['localhost:9100']
EOF
fi

sudo chown -R prometheus:prometheus /etc/prometheus /var/lib/prometheus

sudo tee /etc/systemd/system/prometheus.service > /dev/null << 'EOF'
[Unit]
Description=Prometheus
After=network.target

[Service]
User=prometheus
ExecStart=/usr/local/bin/prometheus \
  --config.file=/etc/prometheus/prometheus.yml \
  --storage.tsdb.path=/var/lib/prometheus \
  --web.listen-address=0.0.0.0:9090
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable prometheus
sudo systemctl start prometheus
log "Prometheus running on port 9090 ✓"

# ── Grafana ─────────────────────────────────────────────────────────────────
log "Installing Grafana..."
wget -q -O - https://packages.grafana.com/gpg.key | sudo apt-key add -
echo "deb https://packages.grafana.com/oss/deb stable main" | sudo tee /etc/apt/sources.list.d/grafana.list
sudo apt-get update -y
sudo apt-get install -y grafana
sudo systemctl enable grafana-server
sudo systemctl start grafana-server
log "Grafana running on port 3000 ✓ (admin/admin)"

# ── Summary ─────────────────────────────────────────────────────────────────
echo ""
echo "============================================================"
echo " Installation Complete!"
echo "============================================================"
echo " Node Exporter : http://$(hostname -I | awk '{print $1}'):9100/metrics"
echo " Prometheus    : http://$(hostname -I | awk '{print $1}'):9090"
echo " Grafana       : http://$(hostname -I | awk '{print $1}'):3000"
echo " Grafana creds : admin / admin"
echo "============================================================"
