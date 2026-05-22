#!/bin/bash
# setup-inference.sh
# Runs on vm-inference at first boot.
# ENGINE_IP is templated in by Terraform.
set -euo pipefail
exec > /var/log/setup-inference.log 2>&1

ENGINE_IP="${engine_ip}"

echo "=== [inference] Starting setup at $(date) ==="
echo "=== [inference] Will connect to engine at ws://$ENGINE_IP:49134 ==="

# ── System deps ──────────────────────────────────────────────────────────────
apt-get update -y
apt-get install -y git curl wget python3 python3-pip python3-venv

# ── Install Node.js 20 (iii CLI is Node-based) ───────────────────────────────
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# ── Install iii ───────────────────────────────────────────────────────────────
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> /root/.bashrc

# ── Clone the repo ────────────────────────────────────────────────────────────
git clone https://github.com/Alchemyst-ai/hiring.git /opt/quickstart
cd /opt/quickstart/may-2026/devops/quickstart/workers/inference-worker

# ── Install Python deps ───────────────────────────────────────────────────────
python3 -m venv /opt/inference-venv
/opt/inference-venv/bin/pip install --upgrade pip
# Install deps from requirements.txt if present, else install transformers manually
if [ -f requirements.txt ]; then
  /opt/inference-venv/bin/pip install -r requirements.txt
else
  /opt/inference-venv/bin/pip install transformers torch accelerate
fi

# ── Wait for engine to be ready ───────────────────────────────────────────────
echo "=== [inference] Waiting for engine to be reachable... ==="
for i in $(seq 1 30); do
  if curl -sf "http://$ENGINE_IP:3111" > /dev/null 2>&1 || \
     nc -z "$ENGINE_IP" 49134 2>/dev/null; then
    echo "=== [inference] Engine is up ==="
    break
  fi
  echo "Attempt $i/30 — waiting 10s..."
  sleep 10
done

# ── Install the systemd service ───────────────────────────────────────────────
cat > /etc/systemd/system/inference-worker.service <<EOF
[Unit]
Description=iii Inference Worker (Python / Gemma)
After=network.target
Wants=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/quickstart/may-2026/devops/quickstart
ExecStart=/root/.local/bin/iii worker add ./workers/inference-worker
Restart=always
RestartSec=10
Environment=PATH=/root/.local/bin:/opt/inference-venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
Environment=III_ENGINE_URL=ws://$ENGINE_IP:49134
Environment=VIRTUAL_ENV=/opt/inference-venv

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable inference-worker
systemctl start inference-worker

echo "=== [inference] Setup complete at $(date) ==="
