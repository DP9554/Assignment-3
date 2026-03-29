"""
File: local-vm/app/app.py
Description: Sample Flask web application for the auto-scale demo.
             Exposes resource metrics at /health and simulates load at /stress.

Usage:
    pip3 install -r requirements.txt
    python3 app.py
"""

import os
import socket
import threading
import time

import psutil
from flask import Flask, jsonify, render_template_string

app = Flask(__name__)

# ── HTML Template ─────────────────────────────────────────────────────────────
HOME_HTML = """
<!DOCTYPE html>
<html>
<head>
  <title>AutoScale Demo App</title>
  <meta http-equiv="refresh" content="5">
  <style>
    body { font-family: Arial, sans-serif; background: #0d1117; color: #c9d1d9; padding: 2rem; }
    h1 { color: #58a6ff; }
    .card { background: #161b22; border: 1px solid #30363d; border-radius: 8px;
            padding: 1rem 1.5rem; margin: 1rem 0; }
    .metric { display: flex; justify-content: space-between; margin: 0.4rem 0; }
    .bar-bg { background: #21262d; border-radius: 4px; height: 10px; flex: 1; margin: 0 1rem; }
    .bar { height: 10px; border-radius: 4px; transition: width 0.3s; }
    .ok { background: #2ea043; }
    .warn { background: #d29922; }
    .alert { background: #f85149; }
    .tag { background: #388bfd26; border: 1px solid #388bfd; border-radius: 4px;
           padding: 2px 8px; font-size: 0.8rem; color: #58a6ff; }
  </style>
</head>
<body>
  <h1>🚀 AutoScale Demo App</h1>
  <div class="card">
    <p><strong>Hostname:</strong> {{ hostname }}
       <span class="tag">{{ env }}</span></p>
    <p><strong>Uptime:</strong> {{ uptime }}</p>
  </div>
  <div class="card">
    <h3>Live Resource Usage</h3>
    {% for name, val in metrics.items() %}
    <div class="metric">
      <span style="width:80px">{{ name }}</span>
      <div class="bar-bg">
        <div class="bar {{ 'alert' if val >= 75 else 'warn' if val >= 50 else 'ok' }}"
             style="width: {{ val }}%"></div>
      </div>
      <span style="width:50px;text-align:right">{{ val }}%</span>
    </div>
    {% endfor %}
  </div>
  <div class="card">
    <p style="color:#8b949e;font-size:0.85rem">
      Auto-refreshes every 5s · 
      <a href="/health" style="color:#58a6ff">JSON Health</a> · 
      <a href="/stress" style="color:#f85149">Trigger Stress Test</a>
    </p>
  </div>
</body>
</html>
"""


def get_uptime():
    boot = psutil.boot_time()
    elapsed = time.time() - boot
    hours, rem = divmod(int(elapsed), 3600)
    mins, secs = divmod(rem, 60)
    return f"{hours}h {mins}m {secs}s"


# ── Routes ────────────────────────────────────────────────────────────────────
@app.route("/")
def home():
    metrics = {
        "CPU":    round(psutil.cpu_percent(interval=1)),
        "Memory": round(psutil.virtual_memory().percent),
        "Disk":   round(psutil.disk_usage("/").percent),
    }
    env = os.environ.get("DEPLOY_ENV", "local-vm")
    return render_template_string(
        HOME_HTML,
        hostname=socket.gethostname(),
        metrics=metrics,
        uptime=get_uptime(),
        env=env,
    )


@app.route("/health")
def health():
    """JSON health endpoint — used by load balancers and monitoring."""
    cpu = psutil.cpu_percent(interval=1)
    mem = psutil.virtual_memory()
    disk = psutil.disk_usage("/")
    net = psutil.net_io_counters()

    status = "critical" if (cpu >= 75 or mem.percent >= 75 or disk.percent >= 75) \
             else "warning" if (cpu >= 50 or mem.percent >= 50) \
             else "healthy"

    return jsonify({
        "status": status,
        "hostname": socket.gethostname(),
        "environment": os.environ.get("DEPLOY_ENV", "local-vm"),
        "uptime": get_uptime(),
        "resources": {
            "cpu_percent": cpu,
            "memory_percent": round(mem.percent, 1),
            "memory_used_mb": round(mem.used / 1024 / 1024),
            "memory_total_mb": round(mem.total / 1024 / 1024),
            "disk_percent": round(disk.percent, 1),
            "disk_used_gb": round(disk.used / 1024**3, 2),
            "disk_total_gb": round(disk.total / 1024**3, 2),
        },
        "network": {
            "bytes_sent_mb": round(net.bytes_sent / 1024 / 1024, 2),
            "bytes_recv_mb": round(net.bytes_recv / 1024 / 1024, 2),
        },
        "threshold": 75,
        "threshold_breached": status == "critical",
    })


@app.route("/stress")
def stress():
    """Simulates CPU load for 60 seconds to demonstrate auto-scaling trigger."""
    def burn():
        end = time.time() + 60
        while time.time() < end:
            _ = [x**2 for x in range(10000)]

    threads = []
    for _ in range(psutil.cpu_count()):
        t = threading.Thread(target=burn, daemon=True)
        t.start()
        threads.append(t)

    return jsonify({
        "message": "Stress test started — burning CPU for 60 seconds.",
        "threads": len(threads),
        "tip": "Watch /health and Grafana to see metrics spike above 75%."
    })


@app.route("/ping")
def ping():
    return jsonify({"pong": True, "hostname": socket.gethostname()})


# ── Entry Point ───────────────────────────────────────────────────────────────
if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    debug = os.environ.get("DEBUG", "false").lower() == "true"
    print(f"Starting AutoScale Demo App on port {port}...")
    app.run(host="0.0.0.0", port=port, debug=debug)
