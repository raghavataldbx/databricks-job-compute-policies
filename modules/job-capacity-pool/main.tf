# Terraform Documentation: https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/instance_pool
resource "databricks_instance_pool" "this" {
  instance_pool_name                    = var.name
  node_type_id                          = var.node_type_id
  min_idle_instances                    = var.min_idle_instances
  max_capacity                          = var.max_capacity
  idle_instance_autotermination_minutes = var.idle_instance_autotermination_minutes
  preloaded_spark_versions              = var.preloaded_spark_versions
  custom_tags                           = var.custom_tags

  aws_attributes {
    availability           = var.availability
    zone_id                = var.zone_id
    spot_bid_price_percent = var.availability == "SPOT" ? var.spot_bid_price_percent : null
  }
}

# Terraform Documentation: https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/permissions
resource "databricks_permissions" "attach" {
  count            = length(var.can_attach_groups) + length(var.can_attach_service_principals) > 0 ? 1 : 0
  instance_pool_id = databricks_instance_pool.this.id

  dynamic "access_control" {
    for_each = toset(var.can_attach_groups)
    content {
      group_name       = access_control.value
      permission_level = "CAN_ATTACH_TO"
    }
  }
  dynamic "access_control" {
    for_each = toset(var.can_attach_service_principals)
    content {
      service_principal_name = access_control.value
      permission_level       = "CAN_ATTACH_TO"
    }
  }
}
