# Offline test: renders every policy against a mock provider (no workspace needed).
#   terraform init && terraform test -var-file=envs/prod.tfvars
mock_provider "databricks" {
  mock_resource "databricks_instance_pool" {
    defaults = { id = "0101-000000-pool-mock" }
  }
  mock_resource "databricks_cluster_policy" {
    defaults = { id = "MOCKPOLICY0001" }
  }
}

run "render" {
  command = apply

  assert {
    condition     = alltrue([for k, d in output.policy_definitions : d.cluster_type.value == "job"])
    error_message = "Every policy must be job-only."
  }
  assert {
    condition     = alltrue([for k, d in output.policy_definitions : can(d["custom_tags.Environment"])])
    error_message = "Every policy must stamp the Environment tag."
  }
  assert {
    condition     = alltrue([for k, d in output.policy_definitions : d["aws_attributes.instance_profile_arn"].type == "forbidden"])
    error_message = "Every policy must forbid instance profiles."
  }
}
