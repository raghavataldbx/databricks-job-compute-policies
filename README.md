# Classic job-compute policies (Terraform)

Terraform for classic job-compute policies, kept separate from the workspace module. The workspace module creates the workspace. This stack then runs against that workspace with its own state, so policy changes ship without touching workspace infrastructure.

Status: `terraform validate` and the offline mock-provider tests pass for dev, qa and prod. Runtime keys, instance types, tag keys, group names and service principal IDs in `envs/*.tfvars` are placeholders. Replace them with your approved values before the first apply.

```
modules/
  job-compute-policy/   one job-only policy + CAN_USE grants (generic, no environment values)
  job-capacity-pool/    optional instance pool = aggregate node cap + CAN_ATTACH_TO grants
live/job-policies/      root stack: policy catalog (sizes, profiles, environment defaults)
  catalog.tf            the environment-specific choices
  envs/{dev,qa,prod}.tfvars
  tests/                offline tests (mock provider)
examples/job-using-policy/  how an app job / bundle references a policy
job_compute_policies.md     usage guide (standalone stack, or added to an existing workspace deployment)
```

## What the policies enforce

| Control | How it's implemented |
|---|---|
| Automated work runs on job compute only | `cluster_type` is fixed to `job`, so these policies never appear for all-purpose or pipeline compute |
| Approved runtimes, instance families and access modes | Allowlists for `spark_version`, `node_type_id` and `data_security_mode` (Unity Catalog modes only) |
| Per-cluster size and spend ceilings | Ranges on `num_workers` / `autoscale.*` and a `dbus_per_hour` cap, by size tier |
| GPU only where approved | Separate `ml_gpu` / `agentic_gpu` policies granted to a separate approval group. Dedicated access mode is enforced and Photon is off |
| Different capabilities for different teams in one workspace | One policy per workload profile × size, granted per IdP group |
| DEV is cheap and bounded | DEV allows small/medium only, spot with fallback, and `max_clusters_per_user` |
| QA representative of PROD | QA uses the same runtime and instance lists as PROD, with smaller size tiers |
| PROD is workload-specific and runs as service principals | Per-app policies are granted to the app SP only. Runtimes are pinned (`auto:` is rejected). User grants are rejected. Log delivery is fixed |
| Cost attribution by app, team and cost center | Every cluster gets fixed `Environment`, `CapabilityProfile`, `ComputePolicy`, `Workspace` and `BusinessUnit` tags. `CostCenter`/`AppId` are fixed on per-app PROD policies and required (regex) elsewhere |
| High-cost GPU usage separately identifiable | The `CapabilityProfile=ml_gpu` tag plus a dedicated policy ID in `system.billing.usage` |

Policy names follow `<name_prefix>-<env>-job-<key>`, for example `data-platform-prod-job-orders-ingest-large`.

## Run

```bash
cd live/job-policies
terraform init
terraform test -var-file=envs/prod.tfvars        # offline, no workspace needed
export DATABRICKS_CLIENT_ID=... DATABRICKS_CLIENT_SECRET=...   # deploy SP (workspace admin), OAuth M2M
terraform plan  -var-file=envs/prod.tfvars
terraform apply -var-file=envs/prod.tfvars
terraform output policy_ids                      # feed into bundle variables

cd ../../modules/job-compute-policy && terraform init && terraform test   # module unit tests
```

To see the exact JSON of any policy without deploying (run from `live/job-policies`):

```bash
echo 'jsondecode(module.policy["de_small"].definition)' | terraform console -var-file=envs/dev.tfvars
```

## Example: apply one policy to DEV, QA and PROD

This walkthrough adds one policy, `orders_etl`, for a data-engineering team and promotes it through the three environments. The same key goes in each environment's tfvars with environment-appropriate settings.

### Before you start

- **One state per environment.** DEV, QA and PROD are separate workspaces, so each needs its own Terraform state. Never apply two environments from the same state, or Terraform will try to delete one environment's policies when you apply the other. The commands below use Terraform workspaces (`terraform workspace`), which work with local state and with the S3 backend example in `versions.tf`. A separate backend key per environment (`-backend-config`) works as well.
- **One deployment service principal per environment.** It must be a workspace admin in that workspace, authenticating with OAuth M2M (`DATABRICKS_CLIENT_ID` / `DATABRICKS_CLIENT_SECRET`).
- The groups and service principals you grant must already exist and be assigned to the workspace.

### Step 1 — DEV: add the policy for the engineering group

Add this to `policies` in `envs/dev.tfvars`:

```hcl
policies = {
  # ...existing entries...
  orders_etl = {
    profile        = "data_engineering"
    size           = "small"
    can_use_groups = ["grp-dbx-dev-orders-engineers"]
  }
}
```

Test, plan and apply against the DEV workspace:

```bash
cd live/job-policies
terraform init
terraform workspace select -or-create dev

terraform test -var-file=envs/dev.tfvars        # offline guardrail tests

export DATABRICKS_CLIENT_ID=<dev-deploy-sp-app-id>
export DATABRICKS_CLIENT_SECRET=<dev-deploy-sp-secret>
terraform plan  -var-file=envs/dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan
```

The plan shows two new resources for this entry: `module.policy["orders_etl"].databricks_cluster_policy.this` and `module.policy["orders_etl"].databricks_permissions.can_use[0]`. Existing policies show no changes.

Result: the policy `builder-dev-job-orders-etl` exists in the DEV workspace.
- Up to 8 workers and 40 DBU/hour per cluster.
- Spot instances with an on-demand driver.
- `CostCenter` and `AppId` tags are required from the job.
- Usable by the DEV engineering group only.

### Step 2 — QA: same policy, larger tier, CI service principal only

Add this to `envs/qa.tfvars`:

```hcl
  orders_etl = {
    profile                    = "data_engineering"
    size                       = "medium"
    can_use_service_principals = ["<qa-ci-sp-application-id>"]
  }
```

```bash
terraform workspace select -or-create qa
terraform test -var-file=envs/qa.tfvars
export DATABRICKS_CLIENT_ID=<qa-deploy-sp-app-id>
export DATABRICKS_CLIENT_SECRET=<qa-deploy-sp-secret>
terraform plan  -var-file=envs/qa.tfvars -out=qa.tfplan
terraform apply qa.tfplan
```

Result: the policy `platform-qa-job-orders-etl` exists in the QA workspace.
- Up to 32 workers and 150 DBU/hour per cluster.
- Same runtimes and instance families as PROD.
- Usable only by the QA CI service principal that runs the tests.

### Step 3 — PROD: per-app policy with fixed ownership tags

Add this to `envs/prod.tfvars`:

```hcl
  orders_etl = {
    profile                    = "data_engineering"
    size                       = "large"
    availability               = "SPOT_WITH_FALLBACK"   # optional: on-demand driver, spot workers
    fixed_tags                 = { AppId = "orders-etl", CostCenter = "3001" }
    can_use_service_principals = ["<prod-orders-etl-sp-application-id>"]
  }
```

```bash
terraform workspace select -or-create prod
terraform test -var-file=envs/prod.tfvars
export DATABRICKS_CLIENT_ID=<prod-deploy-sp-app-id>
export DATABRICKS_CLIENT_SECRET=<prod-deploy-sp-secret>
terraform plan  -var-file=envs/prod.tfvars -out=prod.tfplan    # review before apply
terraform apply prod.tfplan
```

Result: the policy `data-platform-prod-job-orders-etl` exists in the PROD workspace.
- Up to 128 workers and 600 DBU/hour per cluster.
- Pinned runtimes.
- `AppId=orders-etl` and `CostCenter=3001` are stamped on every cluster; the job can't change them.
- Usable only by the orders-etl run-as service principal.

### Step 4 — Check the result

```bash
terraform output policy_ids                                   # policy IDs in the current environment
databricks cluster-policies list --profile <workspace-profile>
databricks cluster-policies get <policy-id> --profile <workspace-profile>
```

Render the definition offline at any time, without credentials:

```bash
echo 'jsondecode(module.policy["orders_etl"].definition)' | terraform console -var-file=envs/prod.tfvars
```

### Step 5 — Point the team's job at the policy

The team's bundle looks the policy up by name in each target, so nobody copies policy IDs between environments:

```yaml
variables:
  job_policy_id:
    description: classic job-compute policy ID, resolved by name per target

targets:
  dev:
    variables:
      job_policy_id: { lookup: { cluster_policy: "builder-dev-job-orders-etl" } }
  qa:
    variables:
      job_policy_id: { lookup: { cluster_policy: "platform-qa-job-orders-etl" } }
  prod:
    variables:
      job_policy_id: { lookup: { cluster_policy: "data-platform-prod-job-orders-etl" } }

resources:
  jobs:
    orders_etl:
      job_clusters:
        - job_cluster_key: main
          new_cluster:
            policy_id: ${var.job_policy_id}
            apply_policy_default_values: true
            spark_version: 17.3.x-scala2.13
            node_type_id: m6id.2xlarge
            autoscale: { min_workers: 1, max_workers: 8 }
            custom_tags:            # required in DEV/QA; fixed by the policy in PROD
              AppId: orders-etl
              CostCenter: "3001"
```

### Changing or removing the policy later

- **Change:** edit the entry, for example its `size`, then repeat the plan and apply for DEV, then QA, then PROD. Job clusters pick up the change on their next run.
- **Remove:** delete the entry and apply. Terraform deletes the policy and its grants. Jobs that still reference it will fail to start, so move them to another policy first.

## Important things to know before you run

1. **Limits apply per cluster, not per team.** Three jobs on a `large` policy can run 3 × 128 workers. The only aggregate cap on classic compute is an instance pool's `max_capacity` (`job-capacity-pool`). Pools don't queue: a launch or upscale past the cap fails with `INSTANCE_POOL_MAX_CAPACITY_REACHED`, so use job retries or stagger schedules.
2. **`max_clusters_per_user` also fails the launch instead of waiting.** It hasn't been tested which identity it counts when a job runs as a service principal.
3. **Policies only bind if nobody has unrestricted cluster creation.** Builder groups must not have the `allow-cluster-create` entitlement. That belongs to the identity/workspace stack, not this one.
4. **`databricks_permissions` is authoritative.** It replaces every CAN_USE grant on the policy, so manage grants only here.
5. **Edits apply to job compute right away.** Job compute picks up a changed policy on its next run. Roll out through QA first.
6. **Serverless jobs are a separate track.** Serverless is governed by serverless compute access control, Serverless Compute Rate Limits (Beta; executors only, per workload) and usage policies (tags only, not caps).
7. **Out of scope:** interactive compute and personal sandbox policies need a sibling all-purpose module with auto-termination.
8. **Verify before production:**
   - how pool tags and cluster tags land in `system.billing.usage` and in the AWS CUR for pool-backed clusters
   - whether your security team requires `enable_local_disk_encryption` (it's on by default here)
   - exact DBR keys (`databricks clusters spark-versions`)
   - GPU instance availability in your region
