# How an app team consumes a policy. Jobs live in the app's bundle/IaC, NOT in the policy stack.
terraform {
  required_providers {
    databricks = { source = "databricks/databricks", version = ">= 1.121, < 2.0" }
  }
}

provider "databricks" {
  host = var.workspace_host
}

variable "workspace_host" { type = string }
variable "policy_id" {
  description = "From live/job-policies output policy_ids[\"orders_ingest_large\"]."
  type        = string
}
variable "run_as_sp_application_id" { type = string }

resource "databricks_job" "orders_ingest" {
  name = "orders-ingest-daily"

  run_as {
    service_principal_name = var.run_as_sp_application_id # PROD jobs run as a service principal
  }

  job_cluster {
    job_cluster_key = "main"
    new_cluster {
      policy_id                   = var.policy_id
      apply_policy_default_values = true # pull hidden/fixed values (tags, AZ, log path, spot...) from the policy
      spark_version               = "17.3.x-scala2.13"
      node_type_id                = "r6id.2xlarge"
      data_security_mode          = "SINGLE_USER"
      autoscale {
        min_workers = 2
        max_workers = 64 # must be <= policy max_workers and fit dbus_per_hour
      }
      # Fixed tags come from the policy. Only tags the policy marks required + not fixed go here.
    }
  }

  task {
    task_key        = "ingest"
    job_cluster_key = "main"
    spark_python_task {
      python_file = "/Workspace/Shared/orders_ingest/ingest.py"
    }
  }
}
