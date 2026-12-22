# Classic job-compute policies (Terraform)

Terraform for classic job-compute policies, kept separate from the workspace module. The workspace module creates the workspace. This stack then runs against that workspace with its own state, so policy changes ship without touching workspace infrastructure.

Status: `terraform validate` and the offline mock-provider tests pass for dev, qa and prod. The stack was also applied to a real classic-compute workspace (Dec 2026): policies, pool and grants created with no drift on re-plan, out-of-policy jobs rejected with clear messages, and valid jobs (standard and pool-backed) ran successfully. Runtime keys, instance types, tag keys and values, group names and service principal IDs in `envs/*.tfvars` are placeholders. Replace them before the first apply (see *Before you run: replace the placeholder values*).

```
modules/
  job-compute-policy/   one job-only policy + CAN_USE grants (generic, no environment values)
  job-capacity-pool/    optional instance pool = aggregate node cap + CAN_ATTACH_TO grants
live/job-policies/      root stack: policy catalog (sizes, profiles, environment defaults)
  catalog.tf            the environment-specific choices
  envs/{dev,qa,prod}.tfvars
  tests/                offline tests (mock provider)
examples/job-using-policy/  how an app job / bundle references a policy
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

## Before you run: replace the placeholder values

Everything environment-specific is in `live/job-policies/envs/<env>.tfvars`. The shipped values are examples; search for `TODO` and `<...>` and replace them in **every** environment file.

| What | Where (`envs/<env>.tfvars`) | Example value shipped | Replace with |
|---|---|---|---|
| Workspace URL | `workspace_host` | `https://<qa-workspace>.cloud.databricks.com` | The real workspace URL for that environment |
| Name prefix | `name_prefix` | `builder`, `platform`, `data-platform` | Your naming standard (it starts every policy and pool name) |
| Runtimes | `runtimes` | `17.3.x-scala2.13` | Approved DBR keys (`databricks clusters spark-versions`) |
| Instance types | `instance_families` | `m6id`, `r6id`, `i4i`, `g5`, `p4d` | Approved instance types available in your region |
| Business unit tag | `common_fixed_tags` | `BusinessUnit = "data-platform"` | The owning business unit / team |
| **Tag keys and formats** | `mandatory_tags_regex` (or `mandatory_tags_allowlist`) | `CostCenter = "^[0-9]{4,10}$"`, `AppId = "^[A-Za-z0-9-]{3,32}$"` | Your FinOps tag keys and value formats. To allow only real cost centers, use an allowlist instead, e.g. `mandatory_tags_allowlist = { CostCenter = ["1001", "1002"] }` |
| **Per-app CostCenter / AppId** | `fixed_tags` on each per-app policy in `prod.tfvars` | `{ AppId = "orders-ingest", CostCenter = "1001" }` | The application's real AppId and cost center |
| Groups | `can_use_groups` | `grp-dbx-dev-profile-data-engineering` | Real account group names assigned to the workspace |
| Service principals | `can_use_service_principals`, `can_attach_service_principals` | `00000000-0000-0000-0000-0000000pr001` | Real SP **application IDs** |
| Log location | `cluster_log_destination` | `/Volumes/platform_ops/logs/cluster_logs/<env>` | An existing UC volume (or S3 path) the job identities can write to |
| Pools | `pools` | `billing_batch`: 200 × `r6id.4xlarge` | Your pool sizes, or `pools = {}` if you don't need an aggregate cap |

### How CostCenter and AppId work

There are three places these values can come from. Make sure each one holds real values:

1. **Rules (all environments):** `mandatory_tags_regex` / `mandatory_tags_allowlist` decide which tag keys every job must supply and what format the values must have. A job that leaves them out, or uses the wrong format, is rejected.
2. **Fixed values (per-app PROD policies):** `fixed_tags = { AppId = "...", CostCenter = "..." }` stamps the real values on every cluster from that policy. The job can't change them, and the job doesn't need to supply them.
3. **Job definitions (DEV, QA and shared PROD policies):** where a policy *requires* but doesn't *fix* the tags, each job sets them in `new_cluster.custom_tags`:

```yaml
new_cluster:
  policy_id: ${var.job_policy_id}
  custom_tags:
    AppId: <real-app-id>
    CostCenter: "<real-cost-center>"   # quote it so YAML keeps it as a string
```

A tag key that a policy fixes overrides the required rule for that key, so the same key is never both fixed and required.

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

- **Change:** edit the entry, for example its `size`, then repeat the plan and apply for DEV, then QA, then PROD. Existing jobs keep the values saved in them, so redeploy each job to pick up the change (see *Use a policy in a job*).
- **Remove:** delete the entry and apply. Terraform deletes the policy and its grants. Jobs that still reference it will fail to start, so move them to another policy first.

## Use a policy in a job

Each policy works as a job-compute template: a job names the policy and gets the policy's runtime, instance type, access mode, autoscale range, tags, AZ, spot settings and log path. Jobs don't create the policy and don't copy cluster settings; they only reference it.

### Find the policy ID

Policy IDs are different in every workspace, so look them up per environment instead of copying them:

```bash
terraform output policy_ids                     # from live/job-policies, current environment
databricks cluster-policies list -o json \
  | jq -r '.[] | select(.name == "builder-dev-job-de-small") | .policy_id'
```

### Jobs UI

1. In the job's task, under **Compute**, add a new job cluster (or edit the existing one).
2. In **Policy**, choose the policy, for example `builder-dev-job-de-small`. Only policies the job's identity has `CAN_USE` on are listed.
3. The form fills in the policy's defaults. Fields the policy fixes are hidden or read-only. Add the required tags (`CostCenter`, `AppId`) if the policy asks for them, then save.

### Jobs JSON (Jobs API, `databricks jobs create --json`, or the UI's JSON view)

Reference the policy in `new_cluster` and set `apply_policy_default_values` to `true`. Leave out the fields the policy supplies:

```json
{
  "name": "orders-etl-daily",
  "job_clusters": [
    {
      "job_cluster_key": "main",
      "new_cluster": {
        "policy_id": "<policy ID for this workspace>",
        "apply_policy_default_values": true,
        "custom_tags": { "AppId": "orders-etl", "CostCenter": "3001" }
      }
    }
  ],
  "tasks": [
    {
      "task_key": "etl",
      "job_cluster_key": "main",
      "spark_python_task": { "python_file": "/Workspace/Shared/orders_etl/etl.py" }
    }
  ]
}
```

```bash
databricks jobs create --json @job.json
```

- `apply_policy_default_values: true` is required. Without it, the API applies only the policy's fixed values, not its defaults. With it, a `new_cluster` with only `policy_id` and the required tags is enough (tested Dec 2026: runtime, instance type, access mode, autoscale, spot, AZ and all fixed tags came from the policy).
- To change a default, add just that field, within the policy's limits. For example, `"autoscale": { "min_workers": 2, "max_workers": 8 }` on a small policy.
- `custom_tags` is needed only for tags the policy requires but doesn't fix (DEV, QA and shared PROD policies). Per-app PROD policies fix `AppId` and `CostCenter`, so leave them out there.
- PROD policies are granted to the app's service principal only, so PROD jobs must run as it: add `"run_as": { "service_principal_name": "<app SP application ID>" }`.

### Bundles and Terraform

- Bundles: see *Step 5 — Point the team's job at the policy*. Look the policy up by name in each target with `lookup: { cluster_policy: "<policy name>" }`.
- Terraform: see `examples/job-using-policy/main.tf` (`job_cluster { new_cluster { policy_id = ... } }`).

In both, the `new_cluster` block can be as small as the JSON above: `policy_id`, `apply_policy_default_values` and any required tags.

### Things to know

- **Each `job_cluster_key` is a separate cluster.** Tasks that share a key share that cluster during a run. Give a task its own key if it needs a different policy or size.
- **The policy is applied when the job is saved, not when it runs.** On create or update, the Jobs API fills in the policy's defaults and fixed values and stores them in the job. You can see them in the saved job's JSON. Runs use that stored spec.
- **Policy changes don't reach existing jobs until they are saved again.** After a policy change (new runtime allowlist, new default, new fixed tag), existing jobs keep running with their stored values, even ones the policy no longer allows. To roll a change out, redeploy each job with the minimal `new_cluster` (bundle deploy, Terraform apply or `databricks jobs reset`), and it picks up the new defaults and fixed values. Re-saving a job whose stored values the policy no longer allows fails with a validation error. This is another reason to keep job specs minimal.
- **Permissions.** The job's run-as identity needs `CAN_USE` on the policy. Group membership changes can take a few minutes to apply.
- **Spec doesn't fit the policy.** The job can't be saved, and the error names the field and the allowed values, for example `Validation failed for spark_version, needs to be one of (...)`. Change the field or ask for a larger policy.

## Optional settings

### Build on a Databricks policy family

By default each policy is a complete definition written by this module, so its behavior can't change when Databricks updates a built-in family. To start from a Databricks-maintained family instead, set `policy_family_id` on the policy entry. The module's rules are then applied as overrides on top of the family's defaults:

```hcl
policies = {
  de_small = {
    profile          = "data_engineering"
    size             = "small"
    policy_family_id = "job-cluster" # Job Compute family; list families with: databricks policy-families list
    can_use_groups   = ["grp-dbx-dev-profile-data-engineering"]
  }
}
```

In a live test, the Job Compute family added 4 rules of its own on top of the module's rules. Every module rule stayed in effect unchanged.

### Compliance security profile

If the workspace has the compliance security profile enabled, only certain instance types are supported. Set this in the environment's tfvars so the plan fails on any unsupported instance type, before anything is created:

```hcl
enable_compliance_security_profile = true
gov_cloud                          = false # true for AWS GovCloud workspaces (shorter list, no fleet types)
```

The allowed families are listed in `modules/job-compute-policy/main.tf`, taken from [Configure enhanced security and compliance settings](https://docs.databricks.com/aws/en/security/privacy/enhanced-security-compliance) (checked 2026-12-02). Re-check them when that page changes. The Graviton fleet types `mgd-fleet` and `cgd-fleet` are rejected. Being on the list doesn't mean an instance is supported for GPU compute; see [GPU instance types](https://docs.databricks.com/aws/en/compute/gpu#gpu-list).

### Use the module from your own Terraform

`live/job-policies` is the recommended way to run this, because policies then have their own state and change on their own schedule. You can also call the module directly from an existing configuration, for example the one that creates the workspace. Pass it the workspace-level provider:

```hcl
module "job_policy_de_small" {
  source = "./modules/job-compute-policy" # or git::https://github.com/<org>/<repo>.git//modules/job-compute-policy?ref=<tag>
  count  = var.serverless_only ? 0 : 1    # skip on serverless-only workspaces (pools need classic compute)
  providers = {
    databricks = databricks.workspace
  }

  name               = "platform-dev-job-de-small"
  environment        = "dev"
  capability_profile = "data_engineering"
  spark_versions     = ["17.3.x-scala2.13"]
  node_types         = ["m6id.xlarge", "r6id.xlarge"]
  max_workers        = 8
  max_dbus_per_hour  = 40
  fixed_tags         = { BusinessUnit = "data-platform" }
  required_tags_regex = {
    CostCenter = "^[0-9]{4,10}$"
    AppId      = "^[A-Za-z0-9-]{3,32}$"
  }
  can_use_groups = ["grp-dbx-dev-profile-data-engineering"]

  enable_compliance_security_profile = var.enable_compliance_security_profile
}
```

If the workspace is created in the same configuration, add `depends_on` on the workspace resource so the policies are created after it. Calling the module this way ties policy changes to that configuration's deployments.
