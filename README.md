# Agent Runtime Infrastructure — Multi-Cloud Container Orchestration

> Unified deployment and lifecycle management for AI agent containers across AWS ECS Fargate, Google Cloud Run, Fly.io edge sandboxes, and Daytona development workspaces — from OCI image push to running, monitored, and healthy.

## Problem Statement

AI teams shipping agents as containers hit a consistent operational wall: three different cloud runtimes each with their own deployment APIs, secrets injection models, and observability stacks. A new agent image triggers manual coordination across AWS, GCP, and sandbox environments — slowing iteration, introducing drift between environments, and creating invisible failure modes when cold-start behavior differs across providers.

Per-tenant configuration amplifies the problem. Environment variables, credentials, and runtime parameters that differ between tenants have no consistent injection pattern when you span clouds, leading to hard-to-reproduce bugs that are runtime-specific.

## Solution Overview

This repo owns the layer that begins the moment an agent image is published to a container registry. A single GitHub Actions pipeline fans out to all target runtimes. Terraform manages the cluster, service, and secrets infrastructure. Per-tenant config flows through AWS Secrets Manager and GCP Secret Manager with a unified naming schema. Observability is unified into a single Grafana workspace with CloudWatch and Cloud Monitoring data sources.

## Architecture

```mermaid
flowchart LR
    subgraph Registry["🗂️ OCI Registry"]
        ECR["AWS ECR"]
        GHCR["GHCR / DockerHub"]
    end

    CI["⚙️ GitHub Actions\ndeploy pipeline"]

    subgraph AWS["☁️ AWS"]
        ECS["📦 ECS Fargate\nProduction Agents"]
        SM["🔒 Secrets Manager\nper-tenant config"]
        CW["📊 CloudWatch\nContainer Insights"]
        VPC["🔒 VPC / Private Subnets"]
    end

    subgraph GCP["☁️ GCP"]
        CR["📦 Cloud Run v2\nServerless Dispatch"]
        GSM["🔒 Secret Manager\nper-tenant config"]
        CM["📊 Cloud Monitoring\n+ Cloud Logging"]
    end

    subgraph Sandboxes["🧪 Ephemeral Runtimes"]
        FLY["🌐 Fly.io\nPer-PR edge sandboxes"]
        DAY["🛠️ Daytona\nDev workspaces"]
    end

    Registry -->|"push event\n(OIDC webhook)"| CI
    CI -->|"deploy-ecs.yml\nupdate task def + service"| ECS
    CI -->|"deploy-cloud-run.yml\ngcloud run deploy"| CR
    CI -->|"deploy-ephemeral.yml\nfly deploy"| FLY
    CI -->|"workspace create"| DAY
    SM -->|"injected at task launch\n(execution role)"| ECS
    GSM -->|"secret_environment_variables\n(service account)"| CR
    ECS -->|"awslogs driver"| CW
    CR -->|"structured logs"| CM
    ECS --- VPC
```

## Tech Stack

| Layer | Technology |
|---|---|
| Cloud (Production) | AWS ECS Fargate + GCP Cloud Run v2 |
| Cloud (Sandbox) | Fly.io (per-PR), Daytona (dev workspaces) |
| IaC | Terraform >= 1.7 |
| CI/CD | GitHub Actions (OIDC — no long-lived keys) |
| Secrets | AWS Secrets Manager + GCP Secret Manager |
| Observability (AWS) | CloudWatch Container Insights + Logs Insights |
| Observability (GCP) | Cloud Monitoring + Cloud Logging + Trace |
| Registry | AWS ECR (production), GHCR (sandbox) |
| Containers | OCI-compliant images (any base) |

## Prerequisites

- [ ] AWS CLI v2 configured (`aws configure`)
- [ ] `gcloud` CLI installed and authenticated (`gcloud auth application-default login`)
- [ ] Fly.io CLI installed (`brew install flyctl` or `curl -L https://fly.io/install.sh | sh`)
- [ ] Daytona CLI installed (`curl -sfL https://download.daytona.io/daytona/install.sh | sh`)
- [ ] Terraform >= 1.7 (`brew install terraform`)
- [ ] An OCI-compatible container registry accessible from your AWS account and GCP project

## Quick Start

```bash
# Clone and navigate
git clone https://github.com/NaumanMunir9/devops-agent-runtime-multi-cloud
cd devops-agent-runtime-multi-cloud

# Validate prerequisites
./scripts/prerequisites.sh

# Configure environment
cp terraform/environments/staging.tfvars.example terraform/environments/staging.tfvars
# Edit staging.tfvars with your values

# Deploy infrastructure
./scripts/deploy-agent.sh \
  --agent-name my-agent \
  --image-uri 123456789.dkr.ecr.us-east-1.amazonaws.com/my-agent:latest \
  --target all \
  --env staging
```

## Detailed Deployment Steps

### Step 1 — Bootstrap Terraform State Backend

```bash
# Create S3 bucket for Terraform state (one-time setup)
aws s3api create-bucket \
  --bucket agent-runtime-tfstate-$(aws sts get-caller-identity --query Account --output text) \
  --region us-east-1

aws s3api put-bucket-versioning \
  --bucket agent-runtime-tfstate-$(aws sts get-caller-identity --query Account --output text) \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption \
  --bucket agent-runtime-tfstate-$(aws sts get-caller-identity --query Account --output text) \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"}}]}'
```

### Step 2 — Configure Variables

```bash
# Copy the example tfvars and fill in your values
cp terraform/environments/staging.tfvars.example terraform/environments/staging.tfvars

# Required values:
# - aws_region, gcp_project_id, gcp_region
# - vpc_id, private_subnet_ids (existing VPC)
# - agent_name, image_uri
```

### Step 3 — Deploy Core Infrastructure

```bash
cd terraform
terraform init
terraform plan -var-file=environments/staging.tfvars -out=tfplan
terraform apply tfplan
```

### Step 4 — Deploy an Agent via GitHub Actions

```bash
# Trigger a deployment manually (or push a new image to trigger automatically)
gh workflow run deploy-ecs.yml \
  -f agent_name=my-agent \
  -f image_uri=123456789.dkr.ecr.us-east-1.amazonaws.com/my-agent:sha-abc123 \
  -f environment=staging
```

### Step 5 — Deploy to Ephemeral Sandbox (Fly.io)

```bash
# Fly.io sandbox — per-agent app
fly launch --no-deploy --copy-config --name agent-my-agent-sandbox
fly deploy --image 123456789.dkr.ecr.us-east-1.amazonaws.com/my-agent:latest \
  --app agent-my-agent-sandbox
```

### Step 6 — Launch Development Workspace (Daytona)

```bash
# Provision a Daytona workspace from the included config
daytona create --config daytona.yaml
```

## Configuration Reference

| Variable | Description | Default | Required |
|---|---|---|---|
| `aws_region` | AWS region for ECS deployment | `us-east-1` | Yes |
| `gcp_project_id` | GCP project ID | — | Yes |
| `gcp_region` | GCP region for Cloud Run | `us-central1` | Yes |
| `agent_name` | Short name for the agent (used in resource names) | — | Yes |
| `image_uri` | Full OCI image URI with digest or tag | — | Yes |
| `environment` | Deployment environment | `staging` | Yes |
| `ecs_desired_count` | ECS service desired task count | `1` | No |
| `cloud_run_min_instances` | Cloud Run minimum instances (0 = scale to zero) | `1` | No |
| `cloud_run_max_instances` | Cloud Run maximum instances | `10` | No |
| `cpu` | Task CPU units (ECS) or millicores (Cloud Run) | `512` | No |
| `memory_mb` | Task memory in MB | `1024` | No |
| `tenant_ids` | List of tenant IDs for per-tenant secret namespacing | `[]` | No |

## Architecture Decisions

- **ECS Fargate over EKS:** Agents are single-container workloads with independent scaling needs. EKS adds 3+ nodes of overhead for a single container service per agent type. Fargate is per-task billing with no cluster to manage.
- **Cloud Run v2 over Cloud Run v1:** v2 provides startup and liveness probes as first-class config blocks. Required for agents with slow initialization (model loading, connection warmup).
- **`min_instances = 1` in production:** Eliminates cold start latency for agents serving user-facing requests. `min_instances = 0` only for sandbox and CI environments.
- **Deployment circuit breaker on ECS:** Agents that fail health checks during rollout automatically roll back to the previous task definition revision. Prevents bad pushes from taking down production.
- **OIDC for GitHub Actions → AWS and GCP:** No long-lived AWS access keys or GCP service account key files stored in GitHub Secrets. Session credentials valid for deployment duration only.
- **Fly.io for ephemeral sandboxes:** `auto_stop_machines = true` means per-PR sandboxes scale to zero when idle. Zero cost when not being tested. `fly destroy` on PR close removes the app entirely.

## Cost Estimate (Approximate)

| Resource | Monthly Cost |
|---|---|
| ECS Fargate (1 task, 0.5 vCPU, 1GB, 24/7) | ~$14 |
| Cloud Run (1M requests, 1 vCPU, 512MB) | ~$8 |
| CloudWatch Container Insights | ~$3 |
| Secrets Manager (2 secrets, 10K API calls) | ~$1 |
| NAT Gateway (1 AZ, light traffic) | ~$35 |
| **Total (per agent)** | **~$61/month** |

*Fly.io sandboxes: ~$0 when idle (scale to zero). Cost only during active PR testing.*

## Cleanup

```bash
# Destroy all infrastructure (requires environment confirmation)
./scripts/teardown.sh staging

# Remove Fly.io apps
fly apps list | grep agent- | awk '{print $1}' | xargs -I{} fly destroy {} --yes

# Remove Daytona workspaces
daytona delete --all
```

## Author

**Nauman Munir** — Senior DevOps & Cloud Engineer
- 🔗 [LinkedIn](https://www.linkedin.com/in/nauman-munir/)
- 💼 [Upwork](https://www.upwork.com/freelancers/~01bcb291153fc784dd?mp_source=share)
- 🐙 [GitHub](https://github.com/NaumanMunir9)

---
*Available for DevOps and Cloud Engineering engagements. Open to discussing your infrastructure challenges.*
