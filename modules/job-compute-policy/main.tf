locals {
  # Instance families supported with the compliance security profile on AWS
  # (docs.databricks.com/aws/en/security/privacy/enhanced-security-compliance, checked 2026-12-02).
  # Re-check this list when the docs change. mgd-fleet and cgd-fleet are explicitly NOT supported.
  csp_families_commercial = [
    "m-fleet", "md-fleet", "m5dn", "m5n", "m5zn", "m6i", "m6id", "m6idn", "m6in", "m7a", "m7g", "m7gd", "m7i", "m8a", "m8g", "m8gb", "m8gd", "m8gn", "m8i", "m8id", "m9g", "m9gd",
    "c-fleet", "c5a", "c5ad", "c5n", "c6gn", "c6i", "c6id", "c6in", "c7a", "c7g", "c7gd", "c7i", "c8g", "c8gd", "c8gn", "c9g", "c9gd",
    "r-fleet", "rd-fleet", "r5dn", "r5n", "r6i", "r6id", "r6idn", "r6in", "r7a", "r7g", "r7gd", "r7i", "r7iz", "r8a", "r8g", "r8gb", "r8gd", "r8gn", "r8i", "r8id", "r9g", "r9gd",
    "d3", "d3en", "i3en", "i4g", "i4i", "i7i", "i8g",
    "g4dn", "g5", "g6", "g6e", "g7", "g7e", "p3dn", "p4d", "p4de", "p5",
  ]
  csp_families_govcloud = [
    "m5dn", "m5n", "m6i", "m6id", "m6idn", "m6in", "m7g", "m7i", "m8a", "m8g", "m8gd", "m8i",
    "c5a", "c5n", "c6gn", "c6i", "c6id", "c6in", "c7g", "c7gd", "c7i", "c8g", "c8gn",
    "r5dn", "r5n", "r6i", "r6id", "r6idn", "r6in", "r7g", "r7gd", "r7i", "r8g", "r8gd", "r8i",
    "d3", "i3en", "i4i", "i7i", "i8g",
    "g4dn", "g6", "p3dn", "p4d", "p5",
  ]
  csp_families    = var.gov_cloud ? local.csp_families_govcloud : local.csp_families_commercial
  all_node_types  = distinct(concat(var.node_types, coalesce(var.driver_node_types, [])))
  csp_unsupported = [for t in local.all_node_types : t if !contains(local.csp_families, lower(split(".", t)[0]))]
}

locals {
  is_gpu       = contains(["ml_gpu", "agentic_gpu"], var.capability_profile)
  use_pool     = var.instance_pool_id != null
  driver_nodes = coalesce(var.driver_node_types, var.node_types)
  driver_pool  = coalesce(var.driver_instance_pool_id, var.instance_pool_id, "none")

  # --- always-on guardrails ---------------------------------------------------
  core_rules = {
    # Job compute only. The policy is hidden from the all-purpose and pipeline create UIs.
    cluster_type = { type = "fixed", value = "job", hidden = true }

    # Approved runtimes
    spark_version = { type = "allowlist", values = var.spark_versions, defaultValue = var.spark_versions[0] }

    # UC-only access modes (NONE / legacy modes are not allowed)
    data_security_mode = { type = "allowlist", values = var.access_modes, defaultValue = var.access_modes[0] }

    # Per-cluster size + spend ceiling. Both shapes are optional so jobs can use fixed or autoscaling size.
    num_workers             = { type = "range", minValue = 0, maxValue = var.max_workers, isOptional = true }
    "autoscale.min_workers" = { type = "range", minValue = 1, maxValue = var.max_workers, defaultValue = 1, isOptional = true }
    "autoscale.max_workers" = { type = "range", maxValue = var.max_workers, defaultValue = coalesce(var.default_max_workers, min(4, var.max_workers)), isOptional = true }
    dbus_per_hour           = { type = "range", maxValue = var.max_dbus_per_hour }
  }

  photon_rules = {
    allowed   = { runtime_engine = { type = "allowlist", values = ["STANDARD", "PHOTON"], defaultValue = "STANDARD" } }
    required  = { runtime_engine = { type = "fixed", value = "PHOTON" } }
    forbidden = { runtime_engine = { type = "fixed", value = "STANDARD", hidden = true } }
  }[local.is_gpu ? "forbidden" : var.photon]

  # --- instance selection: explicit node types OR a pool ------------------------
  node_rules = {
    for k, v in {
      node_type_id                  = { type = "allowlist", values = var.node_types, defaultValue = try(var.node_types[0], null) }
      driver_node_type_id           = { type = "allowlist", values = local.driver_nodes, isOptional = true }
      "aws_attributes.availability" = { type = "fixed", value = var.availability, hidden = true }
      "aws_attributes.zone_id"      = { type = "fixed", value = var.zone_id, hidden = true }
    } : k => v if !local.use_pool
  }

  first_on_demand_rules = {
    for k, v in {
      "aws_attributes.first_on_demand" = { type = "fixed", value = var.first_on_demand, hidden = true }
    } : k => v if !local.use_pool && var.availability != "ON_DEMAND"
  }

  pool_rules = {
    for k, v in {
      instance_pool_id        = { type = "fixed", value = coalesce(var.instance_pool_id, "none"), hidden = true }
      driver_instance_pool_id = { type = "fixed", value = local.driver_pool, hidden = true }
      # No node_type_id rules here: Databricks fills node_type_id from the pool BEFORE policy
      # validation, so "forbidden" would reject every pool-backed cluster (verified live).
      # Pinning the pool already pins the instance type.
    } : k => v if local.use_pool
  }

  # Without a pool, explicitly forbid pools so users can't escape the node allowlist.
  no_pool_rules = {
    for k, v in {
      instance_pool_id = { type = "forbidden", hidden = true }
    } : k => v if !local.use_pool
  }

  # --- security ------------------------------------------------------------------
  # Instance profiles are always forbidden: all data access goes through Unity Catalog
  # (external locations / storage credentials), never an IAM role attached to the cluster.
  instance_profile_rules = {
    "aws_attributes.instance_profile_arn" = { type = "forbidden", hidden = true }
  }

  encryption_rules = {
    for k, v in {
      enable_local_disk_encryption = { type = "fixed", value = true, hidden = true }
    } : k => v if var.enable_local_disk_encryption
  }

  # --- logging (central cluster log delivery) ---------------------------------------
  log_rules = var.cluster_log_destination == null ? {} : {
    "cluster_log_conf.type" = { type = "fixed", value = var.cluster_log_destination.type, hidden = true }
    "cluster_log_conf.path" = { type = "fixed", value = var.cluster_log_destination.path, hidden = true }
  }

  # --- tags (cost attribution) -------------------------------------------------
  stamped_tags = merge(
    {
      Environment       = var.environment
      CapabilityProfile = var.capability_profile
      ComputePolicy     = var.name
    },
    var.fixed_tags,
  )

  fixed_tag_rules = {
    for k, v in local.stamped_tags : "custom_tags.${k}" => { type = "fixed", value = v }
  }
  # Required tags: a limiting rule without isOptional=true makes the tag mandatory.
  allowlist_tag_rules = {
    for k, v in var.required_tags_allowlist : "custom_tags.${k}" => { type = "allowlist", values = v }
    if !contains(keys(local.stamped_tags), k)
  }
  regex_tag_rules = {
    for k, v in var.required_tags_regex : "custom_tags.${k}" => { type = "regex", pattern = v }
    if !contains(keys(local.stamped_tags), k)
  }

  policy_tag_keys    = distinct(concat(keys(local.stamped_tags), keys(var.required_tags_allowlist), keys(var.required_tags_regex)))
  pool_tag_conflicts = local.use_pool ? setintersection(toset(var.pool_tag_keys), toset(local.policy_tag_keys)) : toset([])

  definition = merge(
    local.core_rules,
    local.photon_rules,
    local.node_rules,
    local.first_on_demand_rules,
    local.pool_rules,
    local.no_pool_rules,
    local.instance_profile_rules,
    local.encryption_rules,
    local.log_rules,
    local.fixed_tag_rules,
    local.allowlist_tag_rules,
    local.regex_tag_rules,
    var.extra_rules,
  )

  # Drop null "value" keys (forbidden rules) so the JSON stays clean.
  definition_json = jsonencode({
    for k, rule in local.definition : k => { for rk, rv in rule : rk => rv if rv != null }
  })
}

# Terraform Documentation: https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/cluster_policy
resource "databricks_cluster_policy" "this" {
  name                  = var.name
  description           = coalesce(var.description, "${upper(var.environment)} job compute for the ${var.capability_profile} profile. Managed by Terraform; do not edit in the UI.")
  max_clusters_per_user = var.max_clusters_per_user

  # Either a complete definition (default) or overrides on top of a Databricks policy family.
  definition                         = var.policy_family_id == null ? local.definition_json : null
  policy_family_id                   = var.policy_family_id
  policy_family_definition_overrides = var.policy_family_id == null ? null : local.definition_json

  lifecycle {
    precondition {
      condition     = var.environment != "prod" || alltrue([for v in var.spark_versions : !startswith(v, "auto:")])
      error_message = "PROD policies must pin exact runtime versions (no auto:latest*)."
    }
    precondition {
      condition     = var.environment != "prod" || length(var.can_use_users) == 0
      error_message = "PROD policies must be granted to service principals / groups only, not individual users."
    }
    precondition {
      condition     = local.use_pool || length(var.node_types) > 0
      error_message = "Set node_types, or set instance_pool_id."
    }
    precondition {
      condition     = length(local.pool_tag_conflicts) == 0
      error_message = "Tag keys set on both the pool and the policy (Databricks rejects these clusters): ${join(", ", local.pool_tag_conflicts)}. Remove them from the pool's custom_tags."
    }
    precondition {
      condition     = !var.enable_compliance_security_profile || length(local.csp_unsupported) == 0
      error_message = "Instance types not supported with the compliance security profile: ${join(", ", local.csp_unsupported)}."
    }
    precondition {
      condition     = !local.is_gpu || var.photon != "required"
      error_message = "Photon is not supported on GPU instances."
    }
  }
}

# Terraform Documentation: https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/permissions
resource "databricks_permissions" "can_use" {
  count             = length(var.can_use_groups) + length(var.can_use_service_principals) + length(var.can_use_users) > 0 ? 1 : 0
  cluster_policy_id = databricks_cluster_policy.this.id

  dynamic "access_control" {
    for_each = toset(var.can_use_groups)
    content {
      group_name       = access_control.value
      permission_level = "CAN_USE"
    }
  }
  dynamic "access_control" {
    for_each = toset(var.can_use_service_principals)
    content {
      service_principal_name = access_control.value
      permission_level       = "CAN_USE"
    }
  }
  dynamic "access_control" {
    for_each = toset(var.can_use_users)
    content {
      user_name        = access_control.value
      permission_level = "CAN_USE"
    }
  }
}
