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

