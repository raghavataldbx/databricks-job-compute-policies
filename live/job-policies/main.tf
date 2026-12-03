locals {
  base_fixed_tags = merge({ Workspace = var.name_prefix }, var.common_fixed_tags)

  # Pool tags must not overlap the tag keys of policies that use the pool (Databricks rejects
  # the cluster otherwise). The pool carries only its own identity; Environment/Workspace/AppId
  # etc. come from the policy on every cluster.
  pool_tags = { for k, p in var.pools : k => merge({ Pool = k }, p.custom_tags) }
}

module "pool" {
  source   = "../../modules/job-capacity-pool"
  for_each = var.pools

  name                          = "${var.name_prefix}-${var.environment}-pool-${each.key}"
  node_type_id                  = each.value.node_type_id
  max_capacity                  = each.value.max_capacity
  availability                  = each.value.availability
  min_idle_instances            = each.value.min_idle_instances
  preloaded_spark_versions      = each.value.preload_runtime == null ? [] : [each.value.preload_runtime]
  custom_tags                   = local.pool_tags[each.key]
  can_attach_groups             = each.value.can_attach_groups
  can_attach_service_principals = each.value.can_attach_service_principals
}

module "policy" {
  source   = "../../modules/job-compute-policy"
  for_each = var.policies

  name               = "${var.name_prefix}-${var.environment}-job-${replace(each.key, "_", "-")}"
  description        = each.value.description
  environment        = var.environment
  capability_profile = each.value.profile

  spark_versions = local.profiles[each.value.profile].runtimes
  access_modes   = local.profiles[each.value.profile].access_modes
  photon         = coalesce(each.value.photon, local.profiles[each.value.profile].photon)
  node_types     = local.profiles[each.value.profile].node_types

  max_workers       = local.sizes[each.value.size].max_workers
  max_dbus_per_hour = local.sizes[each.value.size].max_dbus_per_hour

  availability          = coalesce(each.value.availability, local.env_baseline[var.environment].availability)
  max_clusters_per_user = try(coalesce(each.value.max_clusters_per_user, local.env_baseline[var.environment].max_clusters_per_user), null)

  instance_pool_id = each.value.pool == null ? null : module.pool[each.value.pool].pool_id
  pool_tag_keys    = each.value.pool == null ? [] : keys(local.pool_tags[each.value.pool])

  fixed_tags              = merge(local.base_fixed_tags, each.value.fixed_tags)
  required_tags_regex     = var.mandatory_tags_regex
  required_tags_allowlist = var.mandatory_tags_allowlist
  cluster_log_destination = var.cluster_log_destination
  extra_rules             = each.value.extra_rules
  policy_family_id        = each.value.policy_family_id

  enable_compliance_security_profile = var.enable_compliance_security_profile
  gov_cloud                          = var.gov_cloud

  can_use_groups             = each.value.can_use_groups
  can_use_service_principals = each.value.can_use_service_principals
}
