# Architecture

One root Terraform configuration (no modules) is deployed to three environments
by switching only the `.tfvars` file and the backend state key.

## Resource diagram

```mermaid
flowchart TB
    subgraph CODE["Terraform root (flat files)"]
        TF["*.tf files"]
        DEV["envs/dev.tfvars"]
        STG["envs/staging.tfvars"]
        PRD["envs/prod.tfvars"]
    end

    subgraph STATE["Remote state (created once with AWS CLI)"]
        SB[("S3: bjit-tfassign-ramiza-30254-tfstate-use1<br/>tfassign/dev/terraform.tfstate<br/>tfassign/staging/terraform.tfstate<br/>tfassign/prod/terraform.tfstate<br/>+ .tflock lock objects")]
    end

    subgraph AWS["AWS account / us-east-1 (env = dev | stg | prd)"]
        S3[("S3 app bucket<br/>...-app-bucket-use1<br/>ownership controls, public access block,<br/>SSE-S3, versioning, lifecycle rule")]
        DDB[("DynamoDB table<br/>...-config-table-use1<br/>PAY_PER_REQUEST")]
        ROLE["IAM role<br/>...-app-role-use1"]
        POL["IAM policy<br/>...-app-policy-use1<br/>(dynamic statements)"]
        SSM["SSM String parameters<br/>/...-use1/app_name<br/>/...-use1/log_level<br/>/...-use1/feature_flag"]
        CW["CloudWatch log groups<br/>...-app-logs-use1<br/>...-worker-logs-use1"]
        SG["Security group<br/>...-app-sg-use1<br/>(default VPC)"]
        EC2["Optional EC2 t3.micro<br/>DISABLED by default<br/>(dev only)"]
    end

    DEV -->|apply + destroy| AWS
    STG -.->|plan only| AWS
    PRD -.->|plan only| AWS
    TF --> STATE

    ROLE --- POL
    POL -->|List/Get/Put/Delete| S3
    POL -->|Get/Put/Update/Delete/Query| DDB
    POL -->|GetParameter*| SSM
    POL -->|CreateLogStream/PutLogEvents| CW
    EC2 -.->|instance profile| ROLE
    EC2 -.-> SG
```

`...` = `bjit-tfassign-ramiza-30254-<env-short>`

## Plain-text view (for viewers without Mermaid)

```
                     +------------------------------+
envs/dev.tfvars  --> |                              | --> apply/destroy (dev)
envs/staging.tfvars->|   Terraform root (flat .tf)  | --> plan only (staging)
envs/prod.tfvars --> |                              | --> plan only (prod)
                     +--------------+---------------+
                                    | state (per-env key)
                                    v
                 S3 state bucket ...-tfstate-use1 (+ .tflock)

 AWS us-east-1 (one stack per environment)
 +--------------------------------------------------------------------+
 |  S3 app bucket ---------+                                          |
 |   (ownership, PAB,      |                                          |
 |    SSE, versioning,     |       IAM role <--- trust: ec2 service    |
 |    lifecycle)           +<----- IAM policy (dynamic statements)    |
 |  DynamoDB config table -+                 |                        |
 |  SSM String params  ----+-----------------+                        |
 |  CloudWatch log groups -+                                          |
 |  Security group (default VPC)  <--- [optional EC2, off by default] |
 +--------------------------------------------------------------------+
```

## Environment behavior

| Setting                 | dev            | staging         | prod                     |
|-------------------------|----------------|-----------------|--------------------------|
| Applied?                | yes, then destroyed | plan only  | plan only                |
| S3 versioning           | Disabled       | Enabled         | Enabled                  |
| Lifecycle expiration    | 7 days         | 30 days         | 90 days                  |
| Non-current versions    | n/a            | 30 days         | 90 days                  |
| Log retention           | 7 days         | 14 days         | 30 days                  |
| SG ingress              | 443 from 10.0.0.0/16 | 443 from 10.20.0.0/16 | none          |
| EC2 test instance       | off (allowed)  | off (blocked)   | off (blocked)            |
| prevent_destroy         | false          | false           | true                     |
| DynamoDB PITR / deletion protection | off | off           | on                       |
| Required tags           | Owner, CostCenter, ManagedBy | same | + Environment, DataClass |
