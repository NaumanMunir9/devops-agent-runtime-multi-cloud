# Architecture Diagrams — Agent Runtime Multi-Cloud

## 1. Full System Architecture

```mermaid
flowchart LR
    subgraph Sources["🗂️ Image Sources"]
        ECR["AWS ECR\n(production images)"]
        GHCR["GHCR\n(PR builds)"]
    end

    subgraph Pipeline["⚙️ CI/CD — GitHub Actions"]
        CI_ECS["deploy-ecs.yml"]
        CI_CR["deploy-cloud-run.yml"]
        CI_EPH["deploy-ephemeral.yml"]
    end

    subgraph AWS["☁️ AWS"]
        subgraph VPC["VPC — Private Subnets"]
            ECS_CLU["ECS Cluster\n(Container Insights)"]
            ECS_SVC["ECS Service\n(REPLICA, Fargate)"]
            ECS_TASK["ECS Task\n(agent container)"]
        end
        SM["🔒 Secrets Manager\n/env/agent/tenant"]
        CW_LOGS["📊 CloudWatch Logs\n/ecs/agent-name"]
        CW_METRICS["📊 CloudWatch\nContainer Insights"]
        ASG["📈 App Auto Scaling\nCPU target 70%"]
    end

    subgraph GCP["☁️ GCP"]
        CR_SVC["Cloud Run v2\nService"]
        CR_REV["Revision\n(per deploy)"]
        GSM["🔒 Secret Manager\nenv/agent/tenant"]
        SA["Service Account\n(per agent)"]
        CM_LOG["📊 Cloud Logging\nstructured JSON"]
        CM_MON["📊 Cloud Monitoring\nrequest latency + errors"]
    end

    subgraph Sandboxes["🧪 Ephemeral Environments"]
        FLY_APP["🌐 Fly.io App\nper-PR ephemeral"]
        FLY_VM["Fly Machine\nauto stop/start"]
        DAY_WS["🛠️ Daytona Workspace\ndev / debug"]
    end

    ECR -->|"OIDC webhook\non image push"| CI_ECS
    GHCR -->|"PR build\ntrigger"| CI_EPH

    CI_ECS -->|"render task def\n+ service update"| ECS_SVC
    CI_CR  -->|"gcloud run deploy\n--image"| CR_SVC
    CI_EPH -->|"fly deploy\n--image"| FLY_APP

    ECS_CLU --> ECS_SVC --> ECS_TASK
    SM -->|"injected via\nexecution role"| ECS_TASK
    ECS_TASK -->|"awslogs"| CW_LOGS
    ECS_TASK -->|"Container Insights"| CW_METRICS
    ASG -->|"scale in/out\ndesired_count"| ECS_SVC

    CR_SVC --> CR_REV
    GSM -->|"secret_env_vars\nvia SA binding"| CR_REV
    SA -->|"secretmanager.accessor"| GSM
    CR_REV -->|"stdout → JSON"| CM_LOG
    CM_LOG --> CM_MON

    FLY_APP --> FLY_VM
    DAY_WS -.->|"connect to\nrunning agent"| ECS_TASK
```

---

## 2. OCI Image → Runtime Deployment Sequence

```mermaid
sequenceDiagram
    participant Dev as 👨‍💻 Developer
    participant Reg as 🗂️ OCI Registry (ECR)
    participant GHA as ⚙️ GitHub Actions
    participant ECS as 📦 AWS ECS
    participant CR  as 📦 GCP Cloud Run
    participant FLY as 🌐 Fly.io

    Dev->>Reg: docker push agent:sha-abc123
    Reg-->>GHA: push event (OIDC webhook)

    GHA->>GHA: OIDC → AWS session credentials
    GHA->>ECS: aws ecs register-task-definition (new image)
    GHA->>ECS: aws ecs update-service --task-def new-rev
    ECS-->>ECS: rolling deploy (100% min healthy)
    ECS-->>ECS: health check passes → stable
    ECS-->>GHA: service stable ✅

    GHA->>GHA: OIDC → GCP Workload Identity
    GHA->>CR:  gcloud run deploy --image agent:sha-abc123
    CR-->>CR:  new revision created
    CR-->>CR:  traffic migrated (100% → new rev)
    CR-->>GHA: revision ready ✅

    GHA->>FLY: fly deploy --image agent:sha-abc123 (sandbox only)
    FLY-->>FLY: machine replace
    FLY-->>GHA: machine healthy ✅

    GHA->>Dev: deployment summary (step summary)
```

---

## 3. Secrets Injection Pattern — Per-Tenant Config

```mermaid
flowchart TB
    subgraph Source["🔒 Secrets Source"]
        INF["Infisical\n(optional — unified UI)"]
        EXT["External Secret\n(manual / API)"]
    end

    subgraph AWS_SM["AWS Secrets Manager"]
        SM_PROD["/production/agent-name/default\n{DB_URL, API_KEY, ...}"]
        SM_T1["/production/agent-name/tenant-001\n(tenant overrides)"]
        SM_T2["/production/agent-name/tenant-002"]
    end

    subgraph GCP_SM["GCP Secret Manager"]
        GSM_PROD["production-agent-name-default"]
        GSM_T1["production-agent-name-tenant-001"]
    end

    subgraph Runtimes["Container Runtimes"]
        ECS_T["ECS Task\n(secrets[] in container def\nvia execution role)"]
        CR_T["Cloud Run Revision\n(secret_environment_variables\nvia service account)"]
    end

    INF -->|"sync via CLI / API"| AWS_SM
    INF -->|"sync via CLI / API"| GCP_SM
    EXT --> AWS_SM
    EXT --> GCP_SM

    SM_PROD -->|"base config"| ECS_T
    SM_T1   -->|"tenant overlay\n(TENANT_ID env var selects)"| ECS_T
    GSM_PROD -->|"base config"| CR_T
    GSM_T1   -->|"tenant overlay"| CR_T
```

---

## 4. ECS Fargate Internal Architecture

```mermaid
flowchart TB
    subgraph VPC["🔒 VPC"]
        subgraph PrivSubnets["Private Subnets (multi-AZ)"]
            subgraph Cluster["ECS Cluster (Container Insights ON)"]
                subgraph Svc["ECS Service — REPLICA"]
                    T1["📦 Task (AZ-a)\nagent container\nawsvpc mode"]
                    T2["📦 Task (AZ-b)\nagent container\nawsvpc mode"]
                end
                CB["⚡ Circuit Breaker\nauto-rollback on\nhealth check failure"]
                ASC["📈 App Auto Scaling\nECSServiceAverageCPUUtilization\ntarget = 70%"]
            end
        end
        SG["Security Group\ningress: none\negress: 443 HTTPS only"]
    end

    IAM_EXEC["IAM: Task Execution Role\nECR pull\nSecrets Manager read\nKMS decrypt"]
    IAM_TASK["IAM: Task Role\nagent's own AWS permissions\nCondition: aws:SourceArn"]
    SM["🔒 Secrets Manager\n/env/agent/tenant"]
    CW["📊 CloudWatch\nawslogs driver\nContainer Insights"]
    ECR["🗂️ ECR\ncontainer image"]

    ECR -->|"pull at task launch"| T1
    SM  -->|"injected as env vars\nat task launch"| T1
    IAM_EXEC -->|"grants"| T1
    IAM_TASK -->|"grants"| T1
    T1 -->|"awslogs"| CW
    T2 -->|"awslogs"| CW
    CB -.->|"monitors rollout"| Svc
    ASC -.->|"adjusts desired_count"| Svc
    T1 --- SG
    T2 --- SG
```

---

## 5. Terraform Module Dependency Graph

```mermaid
flowchart LR
    VERS["terraform/versions.tf\nAWS ~5.40 + Google ~6.10\nS3 backend"]
    VARS["terraform/variables.tf\ncross-cloud input vars"]
    MAIN["terraform/main.tf\nmodule orchestrator"]

    subgraph Modules["Terraform Modules"]
        SEC["modules/secrets\nAWS Secrets Manager\nGCP Secret Manager"]
        ECS["modules/ecs-agent\nCluster + Task Def\nService + Auto Scaling\nCloudWatch"]
        CR["modules/cloud-run-agent\nCloud Run v2\nService Account\nIAM bindings"]
    end

    VERS --> MAIN
    VARS --> MAIN
    MAIN --> SEC
    MAIN --> ECS
    MAIN --> CR
    SEC -->|"secret_arns\n(passed to ECS exec role)"| ECS
    SEC -->|"secret_ids\n(passed to CR env vars)"| CR
```
