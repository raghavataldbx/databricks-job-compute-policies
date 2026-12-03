terraform {
  required_version = ">= 1.9, < 2.0" # same range as the Databricks SRA Terraform templates
  required_providers {
    databricks = {
      source  = "databricks/databricks"
      version = ">= 1.121, < 2.0" # same range as the Databricks SRA Terraform templates
    }
  }
}
