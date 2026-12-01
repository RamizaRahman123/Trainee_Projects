# Terraform Assignment: Flat, Multi-Environment AWS Stack

**Author:** Ramiza (ID 30254)
**Company / project:** `bjit` / `tfassign`

## 1. Project purpose

One reusable Terraform codebase that builds a small AWS application stack for
**dev**, **staging** and **prod**. The same root code is used for every
environment; only the selected `envs/<env>.tfvars` file (and the backend state
key) changes. No Terraform modules are used: code is organized in flat files by
responsibility. Only dev is applied (then destroyed); staging and prod are
plan-only.

## 2. Architecture overview

Each environment gets:

- an S3 application bucket (ownership controls, public access block, SSE-S3
  encryption, versioning, optional lifecycle rule)
- a DynamoDB config table (PAY_PER_REQUEST)
- a least-privilege IAM role and policy (policy statements generated dynamically)
- SSM Parameter Store String parameters
- CloudWatch log groups with short retention
- a security group (no compute)
- an optional free-tier EC2 test instance, disabled by default

Terraform state is kept in an S3 bucket with native S3 locking, one state key
per environment. Full diagram: [docs/architecture.md](docs/architecture.md).

### Naming convention

All names are computed in `locals.tf`:

```
<company>-<project>-<name>-<id>-<env-short>-<resource>-<region-short>
```

| Resource | dev name |
|---|---|
| S3 bucket | `bjit-tfassign-ramiza-30254-dev-app-bucket-use1` |
| DynamoDB table | `bjit-tfassign-ramiza-30254-dev-config-table-use1` |
| IAM role | `bjit-tfassign-ramiza-30254-dev-app-role-use1` |
| IAM policy | `bjit-tfassign-ramiza-30254-dev-app-policy-use1` |
| Log groups | `bjit-tfassign-ramiza-30254-dev-app-logs-use1`, `...-dev-worker-logs-use1` |
| SSM params | `/bjit-tfassign-ramiza-30254-dev-use1/app_name` (and `log_level`, `feature_flag`) |
| Security group | `bjit-tfassign-ramiza-30254-dev-app-sg-use1` |

Staging uses `stg`, prod uses `prd` in the same position.

## 3. Folder structure

```
terraform-assignment/
├── versions.tf           # Terraform + AWS provider version pins
├── providers.tf          # AWS provider, default_tags
├── variables.tf          # All inputs + validation rules
├── locals.tf             # Naming, tags, derived settings, IAM statements
├── data.tf               # Account, partition, default VPC, AMI lookup
├── s3.tf                 # App bucket + controls + dynamic lifecycle rule
├── dynamodb.tf           # Conditional PAY_PER_REQUEST table
├── iam.tf                # Role, trust policy, dynamic policy document
├── ssm.tf                # for_each String parameters
├── cloudwatch.tf         # for_each log groups
├── security-group.tf     # SG with dynamic, condition-driven ingress
├── ec2-optional.tf       # Guarded EC2 test instance (off by default)
├── outputs.tf            # Null-safe outputs
├── backend-example.tf    # S3 remote state (partial configuration)
├── .gitignore
├── .terraform.lock.hcl   # created by terraform init, committed
├── README.md
├── envs/
│   ├── dev.tfvars
│   ├── staging.tfvars
│   ├── prod.tfvars
│   ├── dev.s3.tfbackend      # backend settings per environment
│   ├── staging.s3.tfbackend
│   └── prod.s3.tfbackend
├── docs/
│   ├── architecture.md
│   └── cost-notes.md
└── evidence/
    ├── fmt.txt
    ├── validate.txt
    ├── plan-dev.txt
    ├── plan-staging.txt
    ├── plan-prod.txt
    ├── apply-dev.txt
    ├── output-dev.txt
    └── destroy-dev.txt
```

## 4. AWS services used

| Service | File | Notes |
|---|---|---|
| S3 | `s3.tf` | App bucket; plus the manually created state bucket |
| DynamoDB | `dynamodb.tf` | PAY_PER_REQUEST only |
| IAM | `iam.tf` | Role, policy, attachment, optional instance profile |
| SSM Parameter Store | `ssm.tf` | String, Standard tier only |
| CloudWatch Logs | `cloudwatch.tf` | 7 / 14 / 30 day retention |
| EC2 Security Group | `security-group.tf` | Create only |
| EC2 instance | `ec2-optional.tf` | Disabled in every tfvars file |

Not used anywhere: NAT Gateway, ALB, NLB, RDS, EKS, OpenSearch, Elastic IP.

## 5. Cost estimate and cost safety rules

Expected cost: **about $0.00 - $0.05** (well under the $5 limit). Everything is
either free (IAM, SG, Standard SSM) or pay-per-use with no traffic (S3,
DynamoDB on-demand, CloudWatch Logs).

Safety rules enforced by validation: EC2 blocked outside dev and off by
default, free-tier instance types only, DynamoDB on-demand only, Standard SSM
tier only, short non-prod log retention, short dev object expiration,
`force_destroy` in dev so destroy always succeeds, and only dev is applied.
Details: [docs/cost-notes.md](docs/cost-notes.md).

## 6. Setup (one time, Windows + VS Code)

All commands run in the VS Code integrated terminal (PowerShell).
Prerequisites: AWS account, VS Code, Terraform **>= 1.10**, AWS CLI v2, Git.

```powershell
winget install --id Hashicorp.Terraform -e
winget install --id Amazon.AWSCLI -e
winget install --id Git.Git -e
# close and reopen VS Code, then:
terraform version
aws --version
git --version
aws configure                     # access key, secret, region us-east-1, output json
aws sts get-caller-identity       # confirm the right account
```

AWS credentials are stored in `%USERPROFILE%\.aws`, outside the repository.

Create the remote state bucket once (not managed by Terraform):

```powershell
$StateBucket = "bjit-tfassign-ramiza-30254-tfstate-use1"
aws s3api create-bucket --bucket $StateBucket --region us-east-1
aws s3api put-bucket-versioning --bucket $StateBucket --versioning-configuration "Status=Enabled"
aws s3api put-public-access-block --bucket $StateBucket --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
```

**How evidence is captured:** before each evidence command, run `cls`. After
the command finishes, press `Ctrl+Shift+P` and run **Terminal: Select All**,
then `Ctrl+C`. Paste into the matching `evidence\*.txt` file and save.

Terraform flags are wrapped in double quotes (`"-var-file=envs/dev.tfvars"`)
because PowerShell can otherwise split `-flag=value` arguments that contain a
dot before Terraform sees them.

## 7. How to run dev

```powershell
terraform init -reconfigure "-backend-config=envs/dev.s3.tfbackend"
terraform fmt -recursive; "exit code: $LASTEXITCODE"                     # -> evidence\fmt.txt
terraform validate -no-color                                             # -> evidence\validate.txt
terraform plan -no-color "-var-file=envs/dev.tfvars" "-out=dev.tfplan"   # -> evidence\plan-dev.txt
terraform apply -no-color dev.tfplan                                     # -> evidence\apply-dev.txt
terraform output -no-color                                               # -> evidence\output-dev.txt
```

`terraform fmt -recursive` prints nothing when every file is already
formatted, so the evidence shows the command and `exit code: 0`.

Verify in the AWS console (us-east-1): S3, DynamoDB, IAM roles/policies, Systems
Manager > Parameter Store, CloudWatch > Log groups, EC2 > Security Groups.

## 8. How to plan staging and prod

Each environment has its own state key, so re-initialize before planning:

```powershell
terraform init -reconfigure "-backend-config=envs/staging.s3.tfbackend"
terraform plan -no-color "-var-file=envs/staging.tfvars"                 # -> evidence\plan-staging.txt

terraform init -reconfigure "-backend-config=envs/prod.s3.tfbackend"
terraform plan -no-color "-var-file=envs/prod.tfvars"                    # -> evidence\plan-prod.txt
```

Never run `apply` for staging or prod.

## 9. How to destroy dev resources

```powershell
terraform init -reconfigure "-backend-config=envs/dev.s3.tfbackend"
terraform destroy -no-color "-var-file=envs/dev.tfvars"                  # type yes -> evidence\destroy-dev.txt
```

It must end with `Destroy complete! Resources: N destroyed.` with the same N as
the apply.

Final cleanup after all evidence is collected: delete the state bucket in the
S3 console (select the bucket, **Empty**, type `permanently delete`, then
**Delete** and type the bucket name). Emptying in the console removes every
object version and lock file.

## 10. Terraform features demonstrated

| Requirement | Where |
|---|---|
| Multiple tfvars | `envs/dev.tfvars`, `envs/staging.tfvars`, `envs/prod.tfvars` |
| Ternary conditionals | `locals.tf` (`s3_versioning_status`, `Criticality` tag, `sg_ingress_rules`, `vpc_id`, `s3_lifecycle_rules`, IAM statements); every `count = var.x ? 1 : 0` |
| `count` | `dynamodb.tf`, `iam.tf`, `s3.tf`, `ec2-optional.tf`, `data.tf` |
| `for_each` | `ssm.tf`, `cloudwatch.tf`, plus `for` expressions in locals/outputs |
| Dynamic blocks | `s3.tf` (`rule` and nested `noncurrent_version_expiration`), `iam.tf` (`statement`), `security-group.tf` (`ingress`) |
| Locals | `locals.tf`: `env_short`, `region_short`, `name_prefix`, `names`, `common_tags` |
| Validation | `variables.tf`: environment, naming (company, project, owner_name, owner_id, region), cost flags (EC2, instance type, versioning, all prod core flags), lifecycle values, log retention, CIDRs, tags, prevent_destroy |
| Preconditions | `s3.tf`: bucket name length <= 63 |
| Safe outputs | `outputs.tf`: `one()` returns `null`, `for` returns `{}` when disabled |
| Remote state + locking | `backend-example.tf` + `envs/*.s3.tfbackend` |
| No modules | Everything is in the root directory |

## 11. Design explanation

**Conditional naming.** `locals.tf` maps `environment` to a short code
(`dev`/`stg`/`prd`) and `aws_region` to a short code (`use1`/`use2`/`usw2`),
then builds `name_prefix = company-project-name-id-env` and a `names` map with
one entry per resource. No `.tf` file contains an environment-specific string;
switching tfvars changes every name automatically. Tags are also conditional,
for example `Criticality = high / medium / low` by environment.

**count vs for_each.** `count` is used for on/off resources that exist zero or
one time (`count = var.enable_dynamodb ? 1 : 0`, the IAM role, the optional
EC2 instance). `for_each` is used for collections of named items (SSM
parameters, log groups) so each instance is addressed by key, e.g.
`aws_ssm_parameter.app["log_level"]`. Removing one key only removes that item;
with `count`, removing a middle element would shift indexes and force other
items to be replaced.

**Dynamic blocks.** The S3 lifecycle `rule` is generated from
`local.s3_lifecycle_rules`, and its `noncurrent_version_expiration` block is a
nested dynamic block that only appears when versioning is on. The IAM policy
document builds one `statement` per entry in `local.iam_statements`; a
statement is only included when its resource is enabled, which keeps the policy
least-privilege. Security group `ingress` rules are generated from
`var.ingress_rules` and disappear entirely when `allowed_cidr_blocks` is empty
(prod).

**tfvars strategy.** All `.tf` files are environment-agnostic. Each
`envs/<env>.tfvars` holds that environment's values; each
`envs/<env>.s3.tfbackend` holds its state key. Validations make illegal
combinations fail at plan time (for example EC2 in prod, versioning off in
staging, missing prod tags, `prevent_destroy = false` in prod).

**prevent_destroy.** Terraform only accepts a literal for
`lifecycle { prevent_destroy }`. To drive it from tfvars, the S3 bucket and the
DynamoDB table are each declared twice (protected and unprotected) and `count`
selects exactly one. Other resources reference them through locals that use
`one(concat(...))`, so they work with either variant.

**Cost control.** Only free or pay-per-use services; on-demand DynamoDB;
Standard SSM; short log retention and object expiration in dev; EC2 off and
validated; `force_destroy` in dev; apply only dev and destroy it right after;
delete the state bucket at the end.

## 12. Known limitations

- `prevent_destroy` needs the two-resource pattern because Terraform does not
  allow a variable there. Changing `prevent_destroy` for an existing
  environment would need a `moved` block or `terraform state mv`.
- The backend block cannot use variables, so backend values live in
  `envs/*.s3.tfbackend` and you must run `terraform init -reconfigure` when
  switching environment.
- The state bucket is created with the AWS CLI, outside Terraform.
- The security group uses the account's default VPC unless `vpc_id` is set; if
  the default VPC was deleted, set `vpc_id` in the tfvars file.
- If enabled, the EC2 test instance is launched in the default subnet of the
  default VPC.
- The S3 bucket name is global; if it is taken by someone else, change
  `project` or `company` in the tfvars files.
- No application runs on this infrastructure; it is a framework demo.
