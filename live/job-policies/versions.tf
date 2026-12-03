terraform {
  required_version = ">= 1.9, < 2.0" # same range as the Databricks SRA Terraform templates
  required_providers {
    databricks = {
      source  = "databricks/databricks"
      version = ">= 1.121, < 2.0" # same range as the Databricks SRA Terraform templates
    }
  }
  # One state per workspace/environment. Example:
  # backend "s3" {
  #   bucket = "dbx-tfstate-<env>"
  #   key    = "workspaces/<workspace-name>/job-policies.tfstate"
  #   region = "us-east-1"
  #   dynamodb_table = "dbx-tf-locks"
  # }
}

# Workspace-level provider. Authenticate as the platform deployment SP with OAuth M2M
# (DATABRICKS_CLIENT_ID / DATABRICKS_CLIENT_SECRET in CI), no PATs.
# The SP must be a workspace admin to create policies and pools.
provider "databricks" {
  host = var.workspace_host
}
