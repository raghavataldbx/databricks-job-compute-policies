### **Classic Job-Compute Policies**

Creates governed, job-only classic compute policies (and optional capacity pools) in a workspace, with CAN_USE grants for groups and service principals. It uses the workspace-level `databricks` provider only, the same as the SRA `customizations/workspace` modules.

The SRA templates don't include a compute-policy component. The AWS templates have none, and the GCP template has a single example policy (`gcp/modules/unity_catalog/cluster.tf`). This package fills that gap. It follows the SRA conventions:
- a workspace-provider-only module
- `>= 1.121, < 2.0` provider and `>= 1.9, < 2.0` Terraform constraints
- `mock_provider` plan tests
- registry links on each resource
- the SRA variable name `enable_compliance_security_profile`

It can be used in two ways.

#### Option A — Standalone stack (recommended; keeps policies out of the workspace build)

Run `live/job-policies` after SRA has created the workspace, with its own state per workspace:

1. Set `workspace_host` to the SRA output `workspace_url` (or the workspace URL).
2. Set `enable_compliance_security_profile` to the same value used for SRA. Set `gov_cloud = true` when `databricks_gov_shard` is `civilian` or `dod`.
3. `terraform init`
4. `terraform test -var-file=envs/<env>.tfvars`
5. `terraform plan -var-file=envs/<env>.tfvars`
6. `terraform apply -var-file=envs/<env>.tfvars`

#### Option B — Add to an SRA deployment

1. Copy `modules/job-compute-policy`, and optionally `modules/job-capacity-pool`, into `aws/tf/modules/databricks_workspace/`.
2. Add a block like this to `aws/tf/main.tf` for each policy, or use `for_each` over a map:

```
module "job_policy_de_small" {
  count  = local.is_serverless ? 0 : 1 # classic compute only, like SRA's cluster_configuration
  source = "./modules/databricks_workspace/job-compute-policy"
  providers = {
    databricks = databricks.created_workspace
  }

  name               = "${var.resource_prefix}-dev-job-de-small"
  environment        = "dev"
  capability_profile = "data_engineering"
  spark_versions     = ["17.3.x-scala2.13"]
  node_types         = ["m6id.xlarge", "r6id.xlarge"]
  max_workers        = 8
  max_dbus_per_hour  = 40
  fixed_tags         = { SRA = var.resource_prefix }
  can_use_groups     = ["grp-dbx-dev-profile-data-engineering"]

  enable_compliance_security_profile = var.enable_compliance_security_profile
  gov_cloud                          = contains(["civilian", "dod"], var.databricks_gov_shard)

  depends_on = [time_sleep.wait_for_workspace]
}
```

3. Run `terraform init`.
4. Run `terraform validate`.
5. From the `tf` directory, run `terraform plan -var-file ../example.tfvars`.
6. Run `terraform apply -var-file ../example.tfvars`.

Option B bundles policy changes with the workspace deployment. Use Option A if policies should change on their own cadence.

#### Policy families (optional)

Set `policy_family_id` (for example `"job-cluster"` for the Job Compute family; run `databricks policy-families list` to see them) to inherit the Databricks-maintained family defaults. The module's rules are then sent as `policy_family_definition_overrides`. This is the pattern in `terraform-databricks-examples/modules/cluster-policy-from-policy-family`. By default no family is used and the module's rules are the full definition, so policy behavior can't change when Databricks updates a family.

#### Compliance security profile

With `enable_compliance_security_profile = true`, plans fail if any allowed instance type isn't on the documented compliance-profile list (commercial or GovCloud). The list was checked on 2026-12-02 against [Configure enhanced security and compliance settings](https://docs.databricks.com/aws/en/security/privacy/enhanced-security-compliance); re-check it when that page changes. Graviton `mgd-fleet` / `cgd-fleet` are rejected. Being on that list doesn't mean an instance is supported for GPU compute. See [GPU instance types](https://docs.databricks.com/aws/en/compute/gpu#gpu-list).
