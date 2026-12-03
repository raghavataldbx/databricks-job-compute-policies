# DEV builder workspace: shared-development scheduled jobs.
# Interactive / personal sandbox compute needs a separate all-purpose policy set, not here.
workspace_host = "https://<dev-builder-workspace>.cloud.databricks.com"
environment    = "dev"
name_prefix    = "builder"

# TODO: confirm runtime keys with `databricks clusters spark-versions`. DEV may also allow the next LTS for testing.
runtimes = {
  standard = ["17.3.x-scala2.13"]
  ml_cpu   = ["17.3.x-cpu-ml-scala2.13"]
  ml_gpu   = ["17.3.x-gpu-ml-scala2.13"]
}

# TODO(security/FinOps): approved instance families + regional availability.
instance_families = {
  data_engineering = ["m6id.xlarge", "m6id.2xlarge", "r6id.xlarge", "r6id.2xlarge"]
  ml_cpu           = ["m6id.2xlarge", "r6id.2xlarge"]
  ml_gpu           = ["g5.xlarge", "g5.2xlarge"]
  agentic_gpu      = ["g5.xlarge"]
}

common_fixed_tags = { BusinessUnit = "shared-dev" }

# TODO(FinOps): real tag keys + formats.
mandatory_tags_regex = {
  CostCenter = "^[0-9]{4,10}$"
  AppId      = "^[A-Za-z0-9-]{3,32}$"
}

cluster_log_destination = { type = "VOLUMES", path = "/Volumes/platform_ops/logs/cluster_logs/dev" }

policies = {
  de_small = {
    profile        = "data_engineering"
    size           = "small"
    can_use_groups = ["grp-dbx-dev-profile-data-engineering"]
  }
  de_medium = {
    profile        = "data_engineering"
    size           = "medium"
    can_use_groups = ["grp-dbx-dev-profile-data-engineering-senior"]
  }
  ml_cpu_small = {
    profile        = "ml_cpu"
    size           = "small"
    can_use_groups = ["grp-dbx-dev-profile-ml"]
  }
  # GPU is a separate grant. Access to the ML policies does NOT give GPU.
  ml_gpu_small = {
    profile               = "ml_gpu"
    size                  = "small"
    availability          = "ON_DEMAND" # GPU spot capacity is unreliable
    max_clusters_per_user = 2
    can_use_groups        = ["grp-dbx-dev-gpu-approved"]
  }
}
