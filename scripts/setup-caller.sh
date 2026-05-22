#!/bin/bash
# setup-caller.sh
# Runs on vm-caller at first boot.
# ENGINE_IP is templated in by Terraform.
set -euo pipefail
exec > /var/log/setup-caller.log 2>&1

ENGINE_IP="${engine_ip}"

echo "=== [caller] Starting setup at $(date) ==="
echo "=== [caller] Will connect to engine at ws://$ENGINE_IP:49134 ==="

# ── System deps ──────────────────────────────────────────────────────────────
apt-get update -y
apt-get install -y git curl wget

# ── Install Node.js 20 ───────────────────────────────────────────────────────
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# ── Install iii ───────────────────────────────────────────────────────────────
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> /root/.bashrc

# ── Clone the repo ────────────────────────────────────────────────────────────
git clone https://github.com/Alchemyst-ai/hiring.git /opt/quickstart
cd /opt/quickstart/may-2026/devops/quickstart/workers/caller-worker

# ── Install Node deps ─────────────────────────────────────────────────────────
npm install

# ── Wait for engine to be ready ───────────────────────────────────────────────
echo "=== [caller] Waiting for engine to be reachable... ==="
for i in $(seq 1 30); do
  if nc -z "$ENGINE_IP" 49134 2>/dev/null; then
    echo "=== [caller] Engine is up ==="
    break
  fi
  echo "Attempt $i/30 — waiting 10s..."
  sleep 10
done

# ── Install the systemd service ───────────────────────────────────────────────
cat > /etc/systemd/system/caller-worker.service <<EOF
[Unit]
Description=iii Caller Worker (TypeScript / HTTP gateway)
After=network.target
Wants=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/quickstart/may-2026/devops/quickstart
ExecStart=/root/.local/bin/iii worker add ./workers/caller-worker
Restart=always
RestartSec=10
Environment=PATH=/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
Environment=III_ENGINE_URL=ws://$ENGINE_IP:49134

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable caller-worker
systemctl start caller-worker

echo "=== [caller] Setup complete at $(date) ==="
