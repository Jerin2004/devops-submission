#!/bin/bash
# setup-engine.sh
# Runs on vm-engine at first boot via GCP startup script
set -euo pipefail
exec > /var/log/setup-engine.log 2>&1

echo "=== [engine] Starting setup at $(date) ==="

# ── System deps ──────────────────────────────────────────────────────────────
apt-get update -y
apt-get install -y git curl wget unzip

# ── Install Node.js 20 (iii needs Node) ──────────────────────────────────────
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# ── Install iii engine ────────────────────────────────────────────────────────
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> /root/.bashrc

# ── Clone the quickstart project ─────────────────────────────────────────────
git clone https://github.com/Alchemyst-ai/hiring.git /opt/quickstart
cd /opt/quickstart/may-2026/devops/quickstart

# ── Write a config.yaml that listens on all interfaces ───────────────────────
# (so that workers on other VMs can connect over the private subnet)
cat > /opt/quickstart/may-2026/devops/quickstart/config.yaml <<'EOF'
workers:
  - name: iii-http
    config:
      port: 3111
      host: 0.0.0.0
  - name: iii-state
    config:
      adapter:
        name: kv
        config:
          store_method: file_based
          file_path: /opt/quickstart/data/state_store.db
EOF

mkdir -p /opt/quickstart/data

# ── Install the systemd service ───────────────────────────────────────────────
cat > /etc/systemd/system/iii-engine.service <<'EOF'
[Unit]
Description=iii Engine
After=network.target
Wants=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/quickstart/may-2026/devops/quickstart
ExecStart=/root/.local/bin/iii --config config.yaml
Restart=always
RestartSec=5
Environment=PATH=/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable iii-engine
systemctl start iii-engine

echo "=== [engine] Setup complete at $(date) ==="
