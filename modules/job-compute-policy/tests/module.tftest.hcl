# terraform -chdir=modules/job-compute-policy init && terraform -chdir=modules/job-compute-policy test
mock_provider "databricks" {
  mock_resource "databricks_cluster_policy" {
    defaults = { id = "MOCKPOLICY0001" }
  }
}

variables {
  name               = "t-dev-job-de-small"
  environment        = "dev"
  capability_profile = "data_engineering"
  spark_versions     = ["17.3.x-scala2.13"]
  node_types         = ["m6id.xlarge"]
  max_workers        = 8
  max_dbus_per_hour  = 40
}

run "job_only_and_tagged" {
  command = apply
  assert {
    condition     = jsondecode(output.definition).cluster_type.value == "job"
    error_message = "cluster_type must be fixed to job"
  }
  assert {
    condition     = jsondecode(output.definition)["custom_tags.Environment"].value == "dev"
    error_message = "Environment tag missing"
  }
  assert {
    condition     = jsondecode(output.definition)["aws_attributes.instance_profile_arn"].type == "forbidden"
    error_message = "Instance profiles must be forbidden by default"
  }
}

run "required_tag_is_limiting_rule" {
  command = plan
  variables {
    required_tags_regex = { CostCenter = "^[0-9]{4}$" }
  }
  assert {
    condition     = jsondecode(local.definition_json)["custom_tags.CostCenter"].type == "regex" && !can(jsondecode(local.definition_json)["custom_tags.CostCenter"].isOptional)
    error_message = "Required tag must be a non-optional limiting rule"
  }
}

run "fixed_tag_wins_over_required" {
  command = plan
  variables {
    fixed_tags          = { CostCenter = "1001" }
    required_tags_regex = { CostCenter = "^[0-9]{4}$" }
  }
  assert {
    condition     = jsondecode(local.definition_json)["custom_tags.CostCenter"].type == "fixed"
    error_message = "Fixed tag should override the required rule"
  }
}

run "pool_pins_pool_without_node_type_rules" {
  command = plan
  variables {
    instance_pool_id = "0101-000000-pool"
  }
  assert {
    condition     = !can(jsondecode(local.definition_json).node_type_id) && jsondecode(local.definition_json).instance_pool_id.value == "0101-000000-pool"
    error_message = "Pool policy must fix the pool and leave node_type_id to the pool"
  }
}

run "prod_rejects_auto_runtime" {
  command = plan
  variables {
    environment    = "prod"
    spark_versions = ["auto:latest-lts"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "prod_rejects_user_grants" {
  command = plan
  variables {
    environment   = "prod"
    can_use_users = ["someone@example.com"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "gpu_rejects_standard_access_mode" {
  command = plan
  variables {
    capability_profile = "ml_gpu"
    access_modes       = ["USER_ISOLATION"]
  }
  expect_failures = [var.access_modes]
}

run "policy_family_mode_sends_overrides" {
  command = plan
  variables {
    policy_family_id = "job-cluster"
  }
  assert {
    condition     = databricks_cluster_policy.this.policy_family_id == "job-cluster" && jsondecode(databricks_cluster_policy.this.policy_family_definition_overrides).cluster_type.value == "job"
    error_message = "Family mode must send the rules as overrides on the family" # definition is provider-computed in this mode
  }
}

run "default_mode_sends_full_definition" {
  command = plan
  assert {
    condition     = databricks_cluster_policy.this.policy_family_id == null && jsondecode(databricks_cluster_policy.this.definition).cluster_type.value == "job"
    error_message = "Default mode must send a complete definition"
  }
}

run "csp_accepts_supported_instances" {
  command = plan
  variables {
    enable_compliance_security_profile = true
    node_types                         = ["m6id.xlarge", "r6id.2xlarge", "i4i.2xlarge", "g5.xlarge", "p4d.24xlarge", "m7gd.xlarge"]
  }
}

run "csp_rejects_unsupported_instances" {
  command = plan
  variables {
    enable_compliance_security_profile = true
    node_types                         = ["i3.xlarge", "m6id.xlarge"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "csp_rejects_graviton_fleet" {
  command = plan
  variables {
    enable_compliance_security_profile = true
    node_types                         = ["mgd-fleet.xlarge"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "govcloud_csp_rejects_g5" {
  command = plan
  variables {
    enable_compliance_security_profile = true
    gov_cloud                          = true
    node_types                         = ["g5.xlarge"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "pool_tag_overlap_rejected" {
  command = plan
  variables {
    instance_pool_id = "0101-000000-pool"
    pool_tag_keys    = ["Pool", "Environment"]
  }
  expect_failures = [databricks_cluster_policy.this]
}

run "pool_tag_no_overlap_ok" {
  command = plan
  variables {
    instance_pool_id = "0101-000000-pool"
    pool_tag_keys    = ["Pool"]
  }
}

run "instance_profile_always_forbidden_even_in_prod_and_gpu" {
  command = plan
  variables {
    environment        = "prod"
    capability_profile = "ml_gpu"
    spark_versions     = ["17.3.x-gpu-ml-scala2.13"]
    node_types         = ["g5.xlarge"]
  }
  assert {
    condition     = jsondecode(local.definition_json)["aws_attributes.instance_profile_arn"].type == "forbidden"
    error_message = "Instance profiles must be forbidden in every policy"
  }
}
