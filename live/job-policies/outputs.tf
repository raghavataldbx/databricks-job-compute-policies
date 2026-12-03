output "policy_ids" {
  description = "Map of policy key -> policy_id. Feed into bundle variables (e.g. var.job_policy_id)."
  value       = { for k, m in module.policy : k => m.policy_id }
}

output "policy_definitions" {
  value = { for k, m in module.policy : k => jsondecode(m.definition) }
}

output "pool_ids" {
  value = { for k, m in module.pool : k => m.pool_id }
}
