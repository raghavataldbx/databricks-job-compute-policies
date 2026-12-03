###############################################################################
# job-compute-policy — one classic JOB-compute policy + its CAN_USE grants.
#
# Deliberately independent of the workspace module: it only needs a
# workspace-level `databricks` provider. What every policy enforces:
#   - cluster_type fixed to "job" (no all-purpose / interactive use)
#   - approved runtimes, instance families, UC access modes, worker + DBU/hour caps
#   - GPU only via a separate, separately granted policy
#   - PROD: pinned runtimes, SP/group-only grants, central log delivery
#   - fixed + mandatory cost/ownership tags
###############################################################################

variable "name" {
  description = "Policy name, e.g. data-platform-prod-job-de-large. Must be unique in the workspace."
  type        = string
}

variable "description" {
  description = "Shown in the policy picker."
  type        = string
  default     = null
}

variable "environment" {
  description = "dev | qa | prod. Stamped as a fixed tag and drives PROD guardrails."
  type        = string
  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "environment must be one of dev, qa, prod."
  }
}

variable "capability_profile" {
  description = "Workload (capability) profile this policy serves: data_engineering | ml_cpu | ml_gpu | agentic_gpu."
  type        = string
  validation {
    condition     = contains(["data_engineering", "ml_cpu", "ml_gpu", "agentic_gpu"], var.capability_profile)
    error_message = "capability_profile must be data_engineering, ml_cpu, ml_gpu or agentic_gpu."
  }
}

# ---------------------------------------------------------------- runtime -----

variable "spark_versions" {
  description = <<-EOT
    Allowed DBR versions. The first entry is the default. Use exact keys (e.g. "17.3.x-scala2.13")
    rather than "auto:latest-lts" in QA/PROD — auto: values resolve at create time and are blocked for PROD.
    List valid keys with `databricks clusters spark-versions --profile <p>`.
  EOT
  type        = list(string)
  validation {
    condition     = length(var.spark_versions) > 0
    error_message = "Provide at least one spark_version."
  }
}

variable "photon" {
  description = "allowed (user chooses), required (PHOTON fixed) or forbidden (STANDARD fixed). Photon is not supported on GPU."
  type        = string
  default     = "allowed"
  validation {
    condition     = contains(["allowed", "required", "forbidden"], var.photon)
    error_message = "photon must be allowed, required or forbidden."
  }
}

variable "access_modes" {
  description = "Allowed data_security_mode values. SINGLE_USER = Dedicated (job runs as its run_as identity); USER_ISOLATION = Standard. First entry is the default."
  type        = list(string)
  default     = ["SINGLE_USER"]
  validation {
    condition     = length(var.access_modes) > 0 && alltrue([for m in var.access_modes : contains(["SINGLE_USER", "USER_ISOLATION"], m)])
    error_message = "access_modes may only contain SINGLE_USER and/or USER_ISOLATION (UC-enabled modes)."
  }
  validation {
    condition     = !contains(["ml_gpu", "agentic_gpu"], var.capability_profile) || (length(var.access_modes) == 1 && var.access_modes[0] == "SINGLE_USER")
    error_message = "GPU profiles must use Dedicated access mode only: access_modes = [\"SINGLE_USER\"]."
  }
}

# ----------------------------------------------------------------- sizing -----

variable "node_types" {
  description = "Allowed worker instance types (ignored when instance_pool_id is set). First entry is the default."
  type        = list(string)
  default     = []
}

variable "driver_node_types" {
  description = "Allowed driver instance types. Defaults to node_types."
  type        = list(string)
  default     = null
}

variable "max_workers" {
  description = "Per-cluster ceiling for num_workers and autoscale.max_workers. NOTE: per cluster, not shared across jobs."
  type        = number
}

variable "default_max_workers" {
  description = "UI/apply_policy_default_values default for autoscale.max_workers. Defaults to min(4, max_workers)."
  type        = number
  default     = null
}

variable "max_dbus_per_hour" {
  description = "Upper bound for the dbus_per_hour virtual attribute (driver + max workers). Per cluster."
  type        = number
}

# ------------------------------------------------------------------- AWS ------

variable "availability" {
  description = "aws_attributes.availability: SPOT_WITH_FALLBACK | ON_DEMAND | SPOT. Ignored when a pool is used (the pool decides)."
  type        = string
  default     = "SPOT_WITH_FALLBACK"
  validation {
    condition     = contains(["SPOT_WITH_FALLBACK", "ON_DEMAND", "SPOT"], var.availability)
    error_message = "availability must be SPOT_WITH_FALLBACK, ON_DEMAND or SPOT."
  }
}

variable "first_on_demand" {
  description = "Number of on-demand nodes, starting with the driver. 1 = on-demand driver, spot workers."
  type        = number
  default     = 1
}

variable "zone_id" {
  description = "aws_attributes.zone_id. \"auto\" = Databricks picks the AZ with most free IPs and retries other AZs on capacity errors."
  type        = string
  default     = "auto"
}

variable "enable_local_disk_encryption" {
  description = "Fix enable_local_disk_encryption = true (encrypts local/EBS scratch disks; small perf cost)."
  type        = bool
  default     = true
}

variable "instance_pool_id" {
  description = "Optional pool for ALL nodes. When set, the pool is pinned (so its instance type is the only one possible) and capacity comes from the pool (aggregate cap)."
  type        = string
  default     = null
}

variable "pool_tag_keys" {
  description = "Tag keys already set on the instance pool(s) this policy uses. Databricks rejects pool-backed clusters whose custom tag keys overlap the pool's, so these keys must not be fixed or required by the policy."
  type        = list(string)
  default     = []
}

variable "driver_instance_pool_id" {
  description = "Optional separate driver pool (e.g. on-demand driver pool + spot worker pool). Defaults to instance_pool_id."
  type        = string
  default     = null
}

# ---------------------------------------------------------- tags / logs -------

variable "fixed_tags" {
  description = "Tags stamped on every cluster; users cannot change them (e.g. Environment, CapabilityProfile, AppId for per-app PROD policies)."
  type        = map(string)
  default     = {}
}

variable "required_tags_allowlist" {
  description = "Tags the job author MUST set, restricted to a list of values. e.g. { CostCenter = [\"1001\",\"1002\"] }"
  type        = map(list(string))
  default     = {}
}

variable "required_tags_regex" {
  description = "Tags the job author MUST set, validated by regex. e.g. { AppId = \"^APP[0-9]{5}$\" }"
  type        = map(string)
  default     = {}
}

variable "cluster_log_destination" {
  description = "Optional fixed log delivery: { type = \"VOLUMES\" | \"S3\", path = \"/Volumes/ops/logs/cluster_logs\" or \"s3://...\" }."
  type = object({
    type = string
    path = string
  })
  default = null
}

variable "extra_rules" {
  description = "Escape hatch: additional/overriding policy rules (same JSON shape as a policy definition). Merged last."
  type        = any
  default     = {}
}

variable "max_clusters_per_user" {
  description = "Optional cap on concurrently running clusters per identity using this policy. Launch FAILS (does not queue) when exceeded."
  type        = number
  default     = null
}

# ------------------------------------------------------------ grants ----------

variable "can_use_groups" {
  description = "Account groups (assigned to the workspace) granted CAN_USE."
  type        = list(string)
  default     = []
}

variable "can_use_service_principals" {
  description = "Service principal application IDs granted CAN_USE (PROD job run_as identities)."
  type        = list(string)
  default     = []
}

variable "can_use_users" {
  description = "Individual users granted CAN_USE. Discouraged; must be empty for PROD."
  type        = list(string)
  default     = []
}

# ------------------------------------------- policy family / compliance options ---

variable "policy_family_id" {
  description = <<-EOT
    Optional Databricks policy family to inherit from (e.g. "job-cluster" = Job Compute; list with
    `databricks policy-families list`). When set, this module's rules are sent as
    policy_family_definition_overrides on top of the family's Databricks-maintained defaults
    (the same approach as cluster-policy-from-policy-family in the databricks/terraform-databricks-examples repo).
    When null (default), the module's rules are the complete definition, so behavior can't change
    when Databricks updates a family.
  EOT
  type        = string
  default     = null
}

variable "enable_compliance_security_profile" {
  description = "Set true when the workspace has the compliance security profile enabled (same name as in the Databricks SRA Terraform templates). Rejects instance families the profile doesn't support."
  type        = bool
  default     = false
}

variable "gov_cloud" {
  description = "Use the AWS GovCloud compliance-profile instance list (no fleet types)."
  type        = bool
  default     = false
}
