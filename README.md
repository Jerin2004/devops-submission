# DevOps Internship Assignment — Distributed Inference on GCP

Deploys the [Alchemyst AI quickstart](https://github.com/Alchemyst-ai/hiring/tree/main/may-2026/devops/quickstart) project across three GCP VMs in a private subnet. The `inference-worker` (Python, Gemma-3-270M) and `caller-worker` (TypeScript, HTTP gateway) communicate through the `iii` engine over WebSocket RPC. Only the engine VM has a public IP — the worker VMs are completely private.

---

## Architecture

```
                        Internet
                            │
                    POST /v1/chat/completions
                            │
                    ┌───────▼────────┐
                    │   vm-engine    │  ← Only VM with public IP
                    │  (e2-medium)   │
                    │                │
                    │  iii Engine    │
                    │  :49134 (WS)   │  ← Workers connect here
                    │  :3111  (HTTP) │  ← Public API
                    └───────┬────────┘
                            │
              Private Subnet 10.0.1.0/24
              (no direct internet access)
                 ┌──────────┴──────────┐
                 │                     │
        ┌────────▼──────┐    ┌─────────▼────────┐
        │  vm-inference  │    │    vm-caller      │
        │  (e2-medium)   │    │   (e2-medium)     │
        │                │    │                   │
        │ inference-     │    │  caller-worker    │
        │ worker (Python)│    │  (TypeScript)     │
        │                │    │                   │
        │ Loads Gemma    │    │ Registers HTTP    │
        │ 3-270M model   │    │ trigger on engine │
        │                │    │ Calls inference   │
        │ Exposes:       │    │ worker via RPC    │
        │ inference::    │    │                   │
        │ run_inference  │    │ Exposes:          │
        └────────────────┘    │ POST /v1/chat/    │
                              │      completions  │
                              └───────────────────┘

RPC Flow:
  curl → vm-engine:3111 (HTTP)
       → caller-worker (TypeScript) via iii engine
       → inference-worker (Python) via iii engine RPC
       → Gemma model runs inference
       → response bubbles back up the same chain
       → JSON returned to caller
```

---

## API Schema

**Endpoint:** `POST /v1/chat/completions`

**Request body:**
```json
{
  "messages": [
    { "role": "user", "content": "Your question here" }
  ]
}
```

**Response:**
```json
{
  "response": "Model's answer here",
  "model": "gemma-3-270m"
}
```

---

## curl Command

Replace `ENGINE_PUBLIC_IP` with the IP from `terraform output engine_public_ip`.

```bash
curl -X POST http://ENGINE_PUBLIC_IP:3111/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"messages": [{"role": "user", "content": "What is the capital of France?"}]}'
```

**Sample response:**
```json
{
  "response": "The capital of France is Paris.",
  "model": "gemma-3-270m"
}
```

---

## Redeploy from Scratch (Fresh GCP Account)

### Prerequisites

Install these on your local machine:

```bash
# Google Cloud CLI
curl https://sdk.cloud.google.com | bash
exec -l $SHELL

# Terraform
# Ubuntu/Debian:
sudo apt-get install -y gnupg software-properties-common
wget -O- https://apt.releases.hashicorp.com/gpg | gpg --dearmor | \
  sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] \
  https://apt.releases.hashicorp.com $(lsb_release -cs) main" | \
  sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install terraform

# Mac:
brew install terraform google-cloud-sdk
```

### Step 1 — GCP account setup

```bash
gcloud auth login
gcloud projects create devops-assignment-$(date +%s)
# Note the project ID printed above

gcloud config set project YOUR-PROJECT-ID

# Enable required APIs
gcloud services enable compute.googleapis.com
```

### Step 2 — Clone this repo

```bash
git clone https://github.com/YOUR-USERNAME/devops-submission.git
cd devops-submission
```

### Step 3 — Configure Terraform

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars

# Edit terraform.tfvars and set your project_id
nano terraform.tfvars
```

### Step 4 — Deploy everything

```bash
# Authenticate Terraform with GCP
gcloud auth application-default login

# Init and apply
terraform init
terraform plan    # review what will be created
terraform apply   # type "yes" when prompted
```

Terraform will output the public IP of the engine:

```
engine_public_ip = "34.x.x.x"
api_endpoint     = "http://34.x.x.x:3111/v1/chat/completions"
```

### Step 5 — Wait for startup (~3-5 minutes)

The VMs run their setup scripts automatically on first boot. The inference worker takes the longest because it downloads the Gemma model weights. You can monitor progress:

```bash
# SSH into the engine VM to check logs
gcloud compute ssh vm-engine --zone=us-central1-a
sudo journalctl -u iii-engine -f

# Check inference worker (via IAP tunnel since it has no public IP)
gcloud compute ssh vm-inference --zone=us-central1-a --tunnel-through-iap
sudo cat /var/log/setup-inference.log
sudo journalctl -u inference-worker -f

# Check caller worker
gcloud compute ssh vm-caller --zone=us-central1-a --tunnel-through-iap
sudo journalctl -u caller-worker -f
```

### Step 6 — Test the API

```bash
curl -X POST http://$(terraform output -raw engine_public_ip):3111/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"messages": [{"role": "user", "content": "Explain gravity in one sentence."}]}'
```

### Tear down

```bash
cd terraform
terraform destroy   # type "yes" — deletes all VMs, VPC, firewall rules
```

---

## File Structure

```
devops-submission/
├── terraform/
│   ├── main.tf                   # VPC, subnet, VMs, firewall, NAT
│   ├── variables.tf              # project_id, region, zone
│   ├── outputs.tf                # public IP, API URL
│   └── terraform.tfvars.example  # copy to terraform.tfvars
├── scripts/
│   ├── setup-engine.sh           # runs on vm-engine at boot
│   ├── setup-inference.sh        # runs on vm-inference at boot
│   └── setup-caller.sh           # runs on vm-caller at boot
├── systemd/
│   ├── iii-engine.service        # keeps engine running
│   ├── inference-worker.service  # keeps inference worker running
│   └── caller-worker.service     # keeps caller worker running
└── README.md
```

---

## Production Hardening

If this were going to production, here is what I would change:

**TLS everywhere.** Right now the API is plain HTTP on port 3111. I would put an nginx or Caddy reverse proxy on the engine VM, terminate TLS there with a certificate from Let's Encrypt, and expose only port 443. The WebSocket connections between workers and engine would also move to `wss://`.

**Authentication on the API.** The `/v1/chat/completions` endpoint is completely open. I would add an API key check at the proxy layer (or in the caller-worker) so only authorized clients can trigger inference.

**Secret management.** Any credentials (API keys, model registry tokens) should live in GCP Secret Manager rather than environment variables or scripts. The VMs would have IAM service accounts with minimal permissions to fetch only the secrets they need.

**Tighten firewall rules.** Right now SSH is open from `0.0.0.0/0`. In production, SSH access would be restricted to a bastion host or a corporate IP range, or removed entirely in favor of GCP's OS Login + IAP.

**Monitoring and alerting.** I would expose the iii engine's Prometheus metrics (port 9464) to a Cloud Monitoring workspace and set up alerts for worker disconnections, error rate spikes, and high latency.

**Health checks and auto-healing.** The VMs are standalone right now. I would put them in a managed instance group with a health check so GCP automatically replaces a crashed VM.

**Model weights in Cloud Storage.** The current setup re-downloads the Gemma weights on every fresh VM boot, which is slow (~1 GB). In production, I would download the weights once, store them in a GCS bucket, and have the VM pull from there — much faster boot times and no dependency on external model registries.

---

## Scaling for a 100x Larger Model

A model 100x larger (~27B parameters) would not fit on a single `e2-medium` VM and would require a fundamentally different setup:

**GPU instances.** The inference worker would move to an `n1-standard-8` + `nvidia-tesla-t4` (or A100 for the largest models). This pushes cost significantly and exits the free tier.

**Multiple inference replicas behind a load balancer.** A single GPU VM would be a bottleneck. I would run several `vm-inference` instances and put a GCP Internal Load Balancer in front of them. The iii engine's RPC naturally supports multiple workers registered for the same function — it would round-robin across them.

**Inference optimization.** Instead of raw `transformers`, I would switch to a dedicated inference server like vLLM or HuggingFace TGI. These handle continuous batching, KV-cache management, and GPU memory paging, which dramatically increases throughput.

**Model sharding.** At 100x the size, a single GPU may not have enough VRAM. Tensor parallelism (splitting the model across multiple GPUs on one machine) or pipeline parallelism (splitting layers across multiple machines) would be required.

**Separate the model download from the VM lifecycle.** Weights would be stored in GCS, and the VM startup script would mount the bucket via `gcsfuse` or pre-download to a persistent disk attached to the instance group. This avoids re-downloading multi-gigabyte checkpoints on every scale-out event.
