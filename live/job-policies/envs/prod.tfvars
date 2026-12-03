# PROD app workspace (e.g. one per business unit). Policies are per application, granted only to that app's
# run_as SP, with ownership tags FIXED (not typed by a human) -> reliable chargeback.
workspace_host = "https://<data-platform-prod>.cloud.databricks.com"
environment    = "prod"
name_prefix    = "data-platform"

# Pinned exact versions; the module rejects auto:latest* in prod.
runtimes = {
  standard = ["17.3.x-scala2.13"]
  ml_cpu   = ["17.3.x-cpu-ml-scala2.13"]
  ml_gpu   = ["17.3.x-gpu-ml-scala2.13"]
}

instance_families = {
  data_engineering = ["m6id.2xlarge", "m6id.4xlarge", "r6id.2xlarge", "r6id.4xlarge", "i4i.2xlarge", "i4i.4xlarge"]
  ml_cpu           = ["r6id.4xlarge"]
  ml_gpu           = ["g5.12xlarge", "p4d.24xlarge"]
  agentic_gpu      = ["g5.12xlarge"]
}

# TODO: real business unit / owning team name.
common_fixed_tags = { BusinessUnit = "data-platform" }

# Anything a policy doesn't fix must still be supplied by the job.
# TODO(FinOps): real tag keys + formats (same as dev/qa).
mandatory_tags_regex = {
  CostCenter = "^[0-9]{4,10}$"
  AppId      = "^[A-Za-z0-9-]{3,32}$"
}

cluster_log_destination = { type = "VOLUMES", path = "/Volumes/platform_ops/logs/cluster_logs/prod" }

# Optional aggregate cap ("queue") for a noisy batch tenant. Launches past 200 nodes FAIL, they don't wait.
pools = {
  billing_batch = {
    node_type_id                  = "r6id.4xlarge"
    max_capacity                  = 200
    availability                  = "ON_DEMAND"
    preload_runtime               = "17.3.x-scala2.13"
    can_attach_service_principals = ["00000000-0000-0000-0000-0000000pr002"]
  }
}

policies = {
  # Per-app policy: tags fixed, granted to the app's SP only.
  orders_ingest_large = {
    profile                    = "data_engineering"
    size                       = "large"
    availability               = "SPOT_WITH_FALLBACK"                             # on-demand driver, spot workers
    fixed_tags                 = { AppId = "orders-ingest", CostCenter = "1001" } # TODO: real AppId + CostCenter
    can_use_service_principals = ["00000000-0000-0000-0000-0000000pr001"]
  }

  # Pool-backed policy: node type comes from the pool; total capacity capped at the pool.
  # One run fits (<=128 workers), two concurrent large runs can hit the 200-node pool cap.
  billing_batch_large = {
    profile                    = "data_engineering"
    size                       = "large"
    pool                       = "billing_batch"
    photon                     = "required"
    fixed_tags                 = { AppId = "billing-batch", CostCenter = "1002" } # TODO: real AppId + CostCenter
    can_use_service_principals = ["00000000-0000-0000-0000-0000000pr002"]
  }

  # Shared fallback for smaller apps: CostCenter/AppId required from the job definition.
  shared_small = {
    profile        = "data_engineering"
    size           = "small"
    can_use_groups = ["grp-dbx-prod-app-runtime-sps"] # group containing app SPs
  }

  ml_scoring_medium = {
    profile                    = "ml_cpu"
    size                       = "medium"
    fixed_tags                 = { AppId = "churn-scoring", CostCenter = "2001" } # TODO: real AppId + CostCenter
    can_use_service_principals = ["00000000-0000-0000-0000-0000000pr003"]
  }
}
