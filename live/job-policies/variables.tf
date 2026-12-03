variable "workspace_host" {
  description = "Workspace URL, e.g. output of the workspace module (https://<deployment>.cloud.databricks.com)."
  type        = string
}

variable "environment" {
  type = string
  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "environment must be dev, qa or prod."
  }
}

variable "name_prefix" {
  description = "Prefix for policy/pool names, e.g. the workspace name (\"data-platform-prod-use1\")."
  type        = string
}

variable "runtimes" {
  description = "Approved runtime keys per runtime family. First entry = default. Keep QA and PROD lists identical so QA tests what PROD runs."
  type = object({
    standard = list(string)
    ml_cpu   = list(string)
    ml_gpu   = list(string)
  })
  validation {
    condition     = var.environment != "prod" || alltrue([for v in flatten(values(var.runtimes)) : !startswith(v, "auto:")])
    error_message = "PROD must pin exact runtime versions (no auto:latest*)."
  }
}

variable "instance_families" {
  description = "Approved instance types per Capability Profile (subject to security/FinOps approval and regional availability)."
  type = object({
    data_engineering = list(string)
    ml_cpu           = list(string)
    ml_gpu           = list(string)
    agentic_gpu      = list(string)
  })
}

variable "mandatory_tags_regex" {
  description = "Tags every job must carry unless the policy fixes them (cost attribution)."
  type        = map(string)
  default     = {}
}

variable "mandatory_tags_allowlist" {
  type    = map(list(string))
  default = {}
}

variable "common_fixed_tags" {
  description = "Tags fixed on every policy in this workspace (e.g. BusinessUnit)."
  type        = map(string)
  default     = {}
}

variable "cluster_log_destination" {
  type = object({
    type = string
    path = string
  })
  default = null
}

variable "enable_compliance_security_profile" {
  description = "Set true when the workspace has the compliance security profile enabled (same name as in the Databricks SRA Terraform templates, so the value can be passed straight through)."
  type        = bool
  default     = false
}

variable "gov_cloud" {
  description = "AWS GovCloud workspace (stricter compliance-profile instance list)."
  type        = bool
  default     = false
}

variable "pools" {
  description = "Optional aggregate-capacity pools, keyed by short name."
  type = map(object({
    node_type_id                  = string
    max_capacity                  = number
    availability                  = optional(string, "ON_DEMAND")
    min_idle_instances            = optional(number, 0)
    preload_runtime               = optional(string)
    custom_tags                   = optional(map(string), {}) # extra pool tags; must not reuse policy tag keys
    can_attach_groups             = optional(list(string), [])
    can_attach_service_principals = optional(list(string), [])
  }))
  default = {}
}

variable "policies" {
  description = "Policies to create, keyed by short name. Name becomes <name_prefix>-<env>-job-<key>."
  type = map(object({
    profile                    = string # data_engineering | ml_cpu | ml_gpu | agentic_gpu
    size                       = string # small | medium | large | xlarge (see catalog.tf)
    description                = optional(string)
    can_use_groups             = optional(list(string), [])
    can_use_service_principals = optional(list(string), [])
    fixed_tags                 = optional(map(string), {}) # e.g. AppId/CostCenter for per-app PROD policies
    availability               = optional(string)          # override env default
    photon                     = optional(string)          # override profile default
    pool                       = optional(string)          # key into var.pools
    max_clusters_per_user      = optional(number)
    extra_rules                = optional(any, {})
    policy_family_id           = optional(string) # e.g. "job-cluster" to inherit Databricks family defaults
  }))

  validation {
    # Mirrors local.allowed_sizes in catalog.tf (validation can't read locals in all TF versions).
    condition = alltrue([for k, p in var.policies : contains(
      { dev = ["small", "medium"], qa = ["small", "medium", "large"], prod = ["small", "medium", "large", "xlarge"] }[var.environment],
      p.size
    )])
    error_message = "A policy uses a size that is not allowed in this environment (dev: small/medium; qa: up to large; prod: up to xlarge)."
  }
  validation {
    condition     = alltrue([for k, p in var.policies : contains(["data_engineering", "ml_cpu", "ml_gpu", "agentic_gpu"], p.profile)])
    error_message = "profile must be data_engineering, ml_cpu, ml_gpu or agentic_gpu."
  }
}
