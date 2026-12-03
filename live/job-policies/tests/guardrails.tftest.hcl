# Negative tests: the guardrails must reject bad catalogs. Run with any env file:
#   terraform test -var-file=envs/dev.tfvars
mock_provider "databricks" {}

run "dev_rejects_large_size" {
  command = plan
  variables {
    environment = "dev"
    policies    = { too_big = { profile = "data_engineering", size = "large" } }
  }
  expect_failures = [var.policies]
}

run "prod_rejects_auto_runtime" {
  command = plan
  variables {
    environment = "prod"
    runtimes = {
      standard = ["auto:latest-lts"]
      ml_cpu   = ["17.3.x-cpu-ml-scala2.13"]
      ml_gpu   = ["17.3.x-gpu-ml-scala2.13"]
    }
    policies = { p = { profile = "data_engineering", size = "small" } }
  }
  expect_failures = [var.runtimes]
}

run "gpu_policy_forces_dedicated_and_no_photon" {
  command = plan
  variables {
    policies = { gpu = { profile = "ml_gpu", size = "small", photon = "allowed" } }
  }
  assert {
    condition     = join(",", jsondecode(module.policy["gpu"].definition).data_security_mode.values) == "SINGLE_USER"
    error_message = "GPU must be Dedicated only."
  }
  assert {
    condition     = jsondecode(module.policy["gpu"].definition).runtime_engine.value == "STANDARD"
    error_message = "GPU must not allow Photon."
  }
}

run "csp_passes_with_example_instance_lists" {
  command = plan
  variables {
    enable_compliance_security_profile = true
  }
}

run "pool_tags_do_not_overlap_policy_tags" {
  command = plan
  variables {
    environment = "dev"
    pools       = { p = { node_type_id = "m6id.xlarge", max_capacity = 2 } }
    policies    = { pooled = { profile = "data_engineering", size = "small", pool = "p" } }
  }
}
