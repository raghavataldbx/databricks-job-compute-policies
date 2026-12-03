# QA / Staging: same runtimes + instance families as PROD, smaller caps, deployed by CI SPs only.
workspace_host = "https://<qa-workspace>.cloud.databricks.com"
environment    = "qa"
name_prefix    = "platform"

runtimes = {
  standard = ["17.3.x-scala2.13"]
  ml_cpu   = ["17.3.x-cpu-ml-scala2.13"]
  ml_gpu   = ["17.3.x-gpu-ml-scala2.13"]
}

instance_families = {
  data_engineering = ["m6id.2xlarge", "m6id.4xlarge", "r6id.2xlarge", "r6id.4xlarge", "i4i.2xlarge"]
  ml_cpu           = ["r6id.2xlarge", "r6id.4xlarge"]
  ml_gpu           = ["g5.2xlarge", "g5.12xlarge"]
  agentic_gpu      = ["g5.2xlarge"]
}

# TODO(FinOps): real tag keys + formats (same as dev/prod).
mandatory_tags_regex = {
  CostCenter = "^[0-9]{4,10}$"
  AppId      = "^[A-Za-z0-9-]{3,32}$"
}

cluster_log_destination = { type = "VOLUMES", path = "/Volumes/platform_ops/logs/cluster_logs/qa" }

policies = {
  de_medium = {
    profile                    = "data_engineering"
    size                       = "medium"
    can_use_groups             = ["grp-dbx-qa-testers"]
    can_use_service_principals = ["00000000-0000-0000-0000-00000000qa01"] # CI deploy / run_as SP
  }
  de_large = {
    profile                    = "data_engineering"
    size                       = "large"
    can_use_service_principals = ["00000000-0000-0000-0000-00000000qa01"]
  }
  ml_gpu_medium = {
    profile                    = "ml_gpu"
    size                       = "medium"
    availability               = "ON_DEMAND"
    can_use_service_principals = ["00000000-0000-0000-0000-00000000qa02"]
  }
}
