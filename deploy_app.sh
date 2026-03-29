#!/bin/bash
# =============================================================================
# File: cloud/gcp/deploy_app.sh
# Description: Startup script that runs automatically on the newly provisioned
#              GCP VM. Installs dependencies and deploys the Flask application.
#              This file is passed to --metadata-from-file startup-script=...
# =============================================================================

set -e

LOG="/var/log/startup-deploy.log"
exec > >(tee -a "$LOG") 2>&1

echo "[$(date)] GCP VM startup script executing..."

# ── System Setup ─────────────────────────────────────────────────────────────
apt-get update -y
apt-get install -y python3 python3-pip git curl docker.io ufw

systemctl enable docker
systemctl start docker

# ── Firewall ──────────────────────────────────────────────────────────────────
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 5000/tcp
ufw --force enable

# ── Clone Repo & Deploy App ──────────────────────────────────────────────────
cd /opt
git clone https://github.com/DP9554/Assignment-3.git app 2>/dev/null || \
    (cd app && git pull)

cd /opt/app

pip3 install -r local-vm/app/requirements.txt --break-system-packages 2>/dev/null || \
    pip3 install -r local-vm/app/requirements.txt

# ── Run App as Systemd Service ────────────────────────────────────────────────
cp local-vm/app/app.py /opt/webapp.py

tee /etc/systemd/system/webapp.service > /dev/null << 'EOF'
[Unit]
Description=AutoScale Demo Flask App
After=network.target

[Service]
User=root
WorkingDirectory=/opt
Environment=PORT=5000
Environment=DEPLOY_ENV=gcp-cloud-vm
ExecStart=python3 /opt/webapp.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable webapp
systemctl start webapp

# ── Verify ────────────────────────────────────────────────────────────────────
sleep 3
if curl -s http://localhost:5000/ping | grep -q "pong"; then
    echo "[$(date)] App deployed successfully on GCP VM. Port 5000 is live."
else
    echo "[$(date)] WARNING: App may not be running. Check: systemctl status webapp"
fi

echo "[$(date)] Startup script complete."
