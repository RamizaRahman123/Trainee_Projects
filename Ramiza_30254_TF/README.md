# Terraform Project: Create Ramiza_30254.txt with Variables

This project uses Terraform and the `local` provider to create a text file (`Ramiza_30254.txt`) whose content comes from variables.

## Project Structure

```
Terraform/
├── .terraform/              # Downloaded providers (created by init)
├── .gitignore               # Ignores state and provider files
├── .terraform.lock.hcl      # Locked provider version
├── Ramiza_30254.tf          # Provider and resource
├── variables.tf             # Variable declarations (name and ID)
├── Ramiza_30254.txt         # Output file (created by apply)
└── terraform.tfstate        # State file (created by apply)
```

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) installed (check with `terraform -version`)
- A terminal (Git Bash, PowerShell, or CMD) opened in the project folder

---

## Step 1: Prepare the Folder

Keep only the `.tf` files you want Terraform to read. If an old file with another `terraform` block exists, delete it or rename it to `old.tf.bak`, otherwise Terraform fails with a duplicate `required_providers` error.

## Step 2: Create `variables.tf`

```terraform
variable "student_name" {
  description = "Full name of the student"
  type        = string
  default     = "Ramiza Rahman Parsha"
}

variable "student_id" {
  description = "Student ID"
  type        = string
  default     = "30254"
}
```

## Step 3: Create `Ramiza_30254.tf`

```terraform
terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.1.0"
    }
  }
}

resource "local_file" "ramiza" {
  content  = "My name is ${var.student_name} and my ID is ${var.student_id}"
  filename = "${path.module}/Ramiza_30254.txt"
}
```

- `var.student_name` and `var.student_id` read the values from `variables.tf`.
- `${...}` inserts them into the text.
- `path.module` is the current folder, so the file is created next to the `.tf` files.

## Step 4: Initialize

```bash
terraform init
```

Downloads the `local` provider and creates the `.terraform/` folder and `.terraform.lock.hcl`. Terraform reads all `.tf` files in the folder automatically.

## Step 5: Check the Plan

```bash
terraform plan
```

Output:

```
Terraform used the selected providers to generate the following execution plan. Resource actions
are indicated with the following symbols:
  + create

Terraform will perform the following actions:

  # local_file.ramiza will be created
  + resource "local_file" "ramiza" {
      + content              = "My name is Ramiza Rahman Parsha and my ID is 30254"
      + directory_permission = "0777"
      + file_permission      = "0777"
      + filename             = "./Ramiza_30254.txt"
      + id                   = (known after apply)
    }

Plan: 1 to add, 0 to change, 0 to destroy.
```

## Step 6: Apply

```bash
terraform apply
```

Type `yes` when prompted.

Output:

```
Do you want to perform these actions?
  Terraform will perform the actions described above.
  Only 'yes' will be accepted to approve.

  Enter a value: yes

local_file.ramiza: Creating...
local_file.ramiza: Creation complete after 0s [id=e8a1f46527f8ffebe7b49698931421b400b55be9]

Apply complete! Resources: 1 added, 0 changed, 0 destroyed.
```

## Step 7: Verify the Output

```bash
cat Ramiza_30254.txt
```

(PowerShell: `Get-Content Ramiza_30254.txt`)

Output:

```
My name is Ramiza Rahman Parsha and my ID is 30254
```

## Step 8: Commit to Git

```bash
git init
git add .
git commit -m "Initial commit"
git status
```

Output:

```
Initialized empty Git repository in C:/Users/BJIT/Desktop/Terraform/.git/
[master (root-commit) e9a3acb] Initial commit
 3 files changed, 78 insertions(+)
 create mode 100644 .gitignore
 create mode 100644 .terraform.lock.hcl
 create mode 100644 Ramiza_30254.tf

On branch master
nothing to commit, working tree clean
```
