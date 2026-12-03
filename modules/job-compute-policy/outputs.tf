output "policy_id" {
  description = "Use as new_cluster.policy_id in jobs / bundles."
  value       = databricks_cluster_policy.this.id
}

output "policy_name" {
  value = databricks_cluster_policy.this.name
}

output "definition" {
  description = "Rendered policy JSON (useful for review / diffing)."
  value       = local.definition_json
}
