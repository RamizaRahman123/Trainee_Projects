# Cost notes

Budget: actual AWS cost must stay **under $5**. Expected real cost for this
assignment is **about $0.00 - $0.05**.

## Why it is cheap

| Resource | Pricing model | Expected cost for this test |
|---|---|---|
| S3 app bucket | Pay for stored GB and requests | ~$0 (empty or a few KB) |
| S3 state bucket | Same | ~$0 (state files are a few KB) |
| DynamoDB table | PAY_PER_REQUEST, no provisioned capacity | ~$0 (no traffic) |
| IAM role / policy / instance profile | Free | $0 |
| SSM parameters | Standard tier String parameters are free | $0 |
| CloudWatch log groups | Pay for ingested/stored logs only | ~$0 (no logs written) |
| Security group | Free | $0 |
| EC2 (optional) | Disabled; free tier only if enabled | $0 |

## Cost safety rules enforced in code

- `enable_ec2_test_instance` defaults to `false`; validation blocks it in staging and prod.
- `ec2_instance_type` is validated to `t2.micro` / `t3.micro` only; root volume limited to 8-30 GiB.
- DynamoDB billing mode is fixed to `PAY_PER_REQUEST`.
- SSM parameters are fixed to `type = "String"` and `tier = "Standard"` (Advanced tier costs money).
- Non-prod log retention is validated to 30 days or less; dev uses 7.
- Dev lifecycle expiration is validated to 30 days or less; dev uses 7.
- Dev versioning is validated to be disabled (no hidden old versions).
- `force_destroy = true` in dev, so `terraform destroy` removes the bucket even if it holds objects.
- No NAT Gateway, ALB, NLB, RDS, EKS, OpenSearch, or Elastic IP exists anywhere in the code.
- Only dev is applied. Staging and prod are plan-only (a plan creates nothing).

## Not managed / costs to watch

- DynamoDB point-in-time recovery is enabled in **prod only**; prod is never applied in this assignment.
- The state bucket is created manually and must be deleted manually at the end (README, section 9).
- Recommended: create an AWS Budget of $5 with an email alert before starting (first 2 budgets are free).
