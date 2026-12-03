###############################################################################
# job-capacity-pool — optional instance pool used as an AGGREGATE capacity cap.
#
# Compute policies only limit each cluster. An instance pool's max_capacity is
# the only way to cap the total classic nodes a group of jobs can hold at once
# (the closest thing to a YARN queue). Caveat: pools do NOT queue — a launch or
# upscale past max_capacity fails with INSTANCE_POOL_MAX_CAPACITY_REACHED, so
# pair it with job retries / staggered schedules.
###############################################################################

variable "name" {
  type = string
}

variable "node_type_id" {
  description = "Single instance type for the pool (pools are homogeneous)."
  type        = string
}

variable "max_capacity" {
  description = "Hard ceiling on instances (idle + in use) across every cluster attached to the pool."
  type        = number
}

variable "min_idle_instances" {
  description = "Warm instances kept running (billed by AWS, no DBUs while idle). 0 for most batch pools."
  type        = number
  default     = 0
}

variable "idle_instance_autotermination_minutes" {
  type    = number
  default = 10
}

variable "availability" {
  description = "SPOT | ON_DEMAND. Pools don't support SPOT_WITH_FALLBACK; use an ON_DEMAND driver pool + SPOT worker pool if you need both."
  type        = string
  default     = "ON_DEMAND"
  validation {
    condition     = contains(["SPOT", "ON_DEMAND"], var.availability)
    error_message = "availability must be SPOT or ON_DEMAND."
  }
}

variable "zone_id" {
  type    = string
  default = "auto"
}

variable "spot_bid_price_percent" {
  type    = number
  default = 100
}

variable "preloaded_spark_versions" {
  description = "Runtimes to pre-load on idle instances (speeds start-up). Max 1 is typical."
  type        = list(string)
  default     = []
}

variable "custom_tags" {
  description = "Tags on the pool's EC2 instances. Must NOT reuse any tag key that a policy attached to this pool sets (Environment, Workspace, AppId, ...): Databricks rejects pool-backed clusters with overlapping tag keys."
  type        = map(string)
  default     = {}
}

variable "can_attach_groups" {
  description = "Groups allowed to attach clusters (CAN_ATTACH_TO). Job authors also need the policy that fixes this pool."
  type        = list(string)
  default     = []
}

variable "can_attach_service_principals" {
  description = "SP application IDs allowed to attach (job run_as identities)."
  type        = list(string)
  default     = []
}
