###############################################################################
# Policy catalog: the environment-specific choices live HERE, not in the module
# and not in the workspace module. Tune the numbers with FinOps and your
# workload inventory (peak concurrency, current queue sizes).
###############################################################################

locals {
  # T-shirt sizes ~ YARN queue tiers. Caps are PER CLUSTER (3 jobs x large = 3x).
  # DBU ceilings are illustrative: ~ (max_workers + 1) x DBU/h of the largest
  # allowed instance. Recompute against your instance list + pricing.
  sizes = {
    small  = { max_workers = 8, max_dbus_per_hour = 40 }
    medium = { max_workers = 32, max_dbus_per_hour = 150 }
    large  = { max_workers = 128, max_dbus_per_hour = 600 }
    xlarge = { max_workers = 400, max_dbus_per_hour = 2000 }
  }

  # Which sizes each environment may offer is enforced by the
  # validation on var.policies in variables.tf: dev small/medium, qa up to large, prod up to xlarge.

  env_baseline = {
    dev  = { availability = "SPOT_WITH_FALLBACK", max_clusters_per_user = 5 }
    qa   = { availability = "SPOT_WITH_FALLBACK", max_clusters_per_user = 10 }
    prod = { availability = "ON_DEMAND", max_clusters_per_user = null } # SLA jobs; opt into spot per policy
  }

  profiles = {
    data_engineering = {
      runtimes     = var.runtimes.standard
      node_types   = var.instance_families.data_engineering
      access_modes = ["SINGLE_USER", "USER_ISOLATION"] # Dedicated default: RDD/JAR/Scala-UDF Hadoop ports
      photon       = "allowed"
    }
    ml_cpu = {
      runtimes     = var.runtimes.ml_cpu
      node_types   = var.instance_families.ml_cpu
      access_modes = ["SINGLE_USER"]
      photon       = "forbidden"
    }
    ml_gpu = { # separate policy + separate approval group; ML access != GPU access
      runtimes     = var.runtimes.ml_gpu
      node_types   = var.instance_families.ml_gpu
      access_modes = ["SINGLE_USER"]
      photon       = "forbidden"
    }
    agentic_gpu = {
      runtimes     = var.runtimes.ml_gpu
      node_types   = var.instance_families.agentic_gpu
      access_modes = ["SINGLE_USER"]
      photon       = "forbidden"
    }
  }
}
