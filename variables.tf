locals {
  # Shared by the UUID validations below (validations may reference locals since Terraform/OpenTofu 1.9).
  uuid_regex = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
}

variable "aks_name" {
  description = "Name of the existing AKS cluster to use as the Humanitec management cluster. Can be an AKS Standard or AKS Automatic cluster. Must be in the subscription configured for the `azurerm` provider."
  type        = string
}

variable "aks_resource_group" {
  description = "Name of the resource group containing the AKS cluster."
  type        = string
}

variable "cloud_account_principal_object_id" {
  description = "Object ID of the Entra ID principal (the service principal or managed identity behind the Humanitec Orchestrator cloud account) that gets deploy access to the cluster. The module adds it to the Entra ID security group for accessing the cluster, see the deploy_access_group_object_id variable. When not using a Cloud Account (not recommended), it can also be the service principal from `cluster_secrets`."
  type        = string

  validation {
    condition     = can(regex(local.uuid_regex, var.cloud_account_principal_object_id))
    error_message = "cloud_account_principal_object_id must be a UUID."
  }
}

variable "deploy_access_group_object_id" {
  description = "Object ID of an existing Entra ID security group to use for deploy access to the cluster. If null, the module creates a new group. The cloud account principal must not already be a member of an existing group, because the module adds it as a member."
  type        = string
  default     = null

  validation {
    condition     = var.deploy_access_group_object_id == null || can(regex(local.uuid_regex, var.deploy_access_group_object_id))
    error_message = "deploy_access_group_object_id must be a UUID or null."
  }
}

variable "deploy_access_group_display_name" {
  description = "Display name of the Entra ID group the module creates. At most 256 characters. If null, a name is derived from the cluster name and resource group, truncated to 256 characters. Ignored if deploy_access_group_object_id is set."
  type        = string
  default     = null

  validation {
    condition     = var.deploy_access_group_display_name == null || try(length(trimspace(var.deploy_access_group_display_name)) > 0, false)
    error_message = "deploy_access_group_display_name must not be empty."
  }

  validation {
    condition     = var.deploy_access_group_display_name == null || try(length(var.deploy_access_group_display_name) <= 256, false)
    error_message = "deploy_access_group_display_name must not exceed 256 characters."
  }
}

variable "deploy_access_group_owners" {
  description = "Object IDs of additional owners of the Entra ID group the module creates. The principal running Terraform is always added as an owner so that it can manage the group membership. Ignored if deploy_access_group_object_id is set."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for o in var.deploy_access_group_owners : can(regex(local.uuid_regex, o))])
    error_message = "All deploy_access_group_owners entries must be UUIDs."
  }
}

variable "loadbalancer" {
  description = "The IP or DNS name representing the cluster load balancer."
  type        = string
  default     = null
}

variable "use_workload_identity" {
  description = "Configure the Operator to use Azure Workload Identity. Adds the Helm chart values for the service account annotation `azure.workload.identity/client-id` and the Pod label `azure.workload.identity/use` before any values passed in via `helm_release_values`. Requires `workload_identity_client_id`. See https://learn.microsoft.com/en-us/azure/aks/workload-identity-overview"
  type        = bool
  nullable    = false
  default     = true
}

variable "workload_identity_client_id" {
  description = "Client ID of the Entra ID application or user-assigned managed identity the Operator uses through Azure Workload Identity. Required if `use_workload_identity` is `true`, which is the default. Ignored otherwise."
  type        = string
  default     = null

  validation {
    condition     = !var.use_workload_identity || can(regex(local.uuid_regex, var.workload_identity_client_id))
    error_message = "workload_identity_client_id must be set to a UUID if use_workload_identity is true."
  }
}

# Variables passed through to the k8s-management-cluster module
# Note: no validation blocks on purpose because the child module already runs them
variable "resource_definition_id" {
  description = "ID of the Resource Definition of type `k8s-cluster` representing the cluster. Must be unique within the Humanitec Organization. Defaults to `<resource_definition_id_prefix>-<suffix>` with a random suffix of four lowercase alphanumeric characters."
  type        = string
  nullable    = true
  default     = null
}
variable "resource_definition_id_prefix" {
  description = "Prefix of the generated `resource_definition_id`. Ignored if `resource_definition_id` is set."
  type        = string
  nullable    = false
  default     = "management-cluster-aks"
}
variable "resource_definition_name" {
  description = "Display name of the Resource Definition. Defaults to `resource_definition_id`."
  type        = string
  nullable    = true
  default     = null
}
variable "resource_definition_criteria" {
  description = "Matching Criteria for the Resource Definition, directing Deployments to the cluster. Each entry creates one Matching Criteria. Unset attributes match any value. See https://developer.humanitec.com/platform-orchestrator/docs/platform-orchestrator/resources/resource-definitions/#matching-criteria"
  type = list(object({
    app_id   = optional(string)
    env_id   = optional(string)
    env_type = optional(string)
    res_id   = optional(string)
    class    = optional(string)
  }))
  nullable = false
  default  = []
}
variable "cloud_account_id" {
  description = "ID of the Azure Cloud Account the Orchestrator uses to access the cluster. Leave unset to not set a driver account on the Resource Definition, e.g. when using static credentials in `cluster_secrets`. Doing so is not recommended. Use a Cloud Account with temporary credentials for superior security."
  type        = string
  nullable    = true
  default     = null
}
variable "enable_agent" {
  description = "Access the cluster through the Humanitec Agent. Adds the secret `agent_url`, referencing the output `url` of the Resource `agent#agent`, to the Resource Definition. Requires a Resource Definition of type `agent` matching the same Deployments as the cluster. See https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/humanitec-agent/overview/"
  type        = bool
  nullable    = false
  default     = true
}
variable "cluster_role_name" {
  description = "Name of the Kubernetes ClusterRole and ClusterRoleBinding granting the Orchestrator access to the cluster."
  type        = string
  nullable    = false
  default     = "humanitec-deploy-access"
}
variable "cluster_secrets" {
  description = "Driver input secrets of the Resource Definition for the Driver `humanitec/k8s-cluster-aks`. See the Driver documentation at https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/drivers/k8-drivers/aks-cluster/. If `enable_agent` is `true`, the module adds the key `agent_url`."
  type        = any
  sensitive   = true
  nullable    = false
  default     = {}
}
variable "humanitec_org_id" {
  description = "Humanitec Organization ID. Required if `enable_driver_authentication` is `true`, ignored otherwise."
  type        = string
  nullable    = true
  default     = null
}
variable "enable_driver_authentication" {
  description = "Enable authentication of the Operator against Humanitec-hosted Drivers. Requires `humanitec_org_id`. Registers the public key in the Humanitec Organization and stores the private key in the Kubernetes Secret `humanitec-operator-private-key` in the namespace `helm_release_namespace`. Pass in a key pair via `operator_private_key` and `operator_public_key`, or leave both unset to generate a convenience key pair. Only required if you use Humanitec-hosted Drivers. See https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/humanitec-operator/installation/#configure-authentication-for-drivers"
  type        = bool
  nullable    = false
  default     = false
}
variable "operator_private_key" {
  description = "Private key for the Humanitec Operator authentication against Humanitec-hosted Drivers. Must be a multiline string starting with -----BEGIN PRIVATE KEY----- and having a final line break. Both or neither of `operator_public_key` and `operator_private_key` must be set, and only if `enable_driver_authentication` is `true`. The variable is ephemeral and the module writes the key to the Kubernetes Secret via a write-only attribute, so the key is not stored in the Terraform state or plan. If not set while `enable_driver_authentication` is `true`, a convenience key pair will be generated using a `tls_private_key` resource and stored in the Terraform state, but this is not recommended for production use."
  type        = string
  sensitive   = true
  ephemeral   = true
  nullable    = true
  default     = null
}
variable "operator_public_key" {
  description = "Public key for the Humanitec Operator authentication against Humanitec-hosted Drivers. Must be a multiline string starting with -----BEGIN PUBLIC KEY----- and having a final line break. Both or neither of `operator_public_key` and `operator_private_key` must be set, and only if `enable_driver_authentication` is `true`. If not set while `enable_driver_authentication` is `true`, a convenience key pair will be generated using a `tls_private_key` resource and stored in the Terraform state, but this is not recommended for production use."
  type        = string
  nullable    = true
  default     = null
}
variable "helm_release_namespace" {
  description = "Kubernetes namespace where to install the Operator"
  type        = string
  nullable    = false
  default     = "humanitec-operator-system"
}
variable "helm_release_create_namespace" {
  description = "Choose whether to create the Kubernetes namespace"
  type        = bool
  nullable    = false
  default     = true
}
variable "helm_release_name" {
  type        = string
  description = "Name of the Helm release for the Operator"
  nullable    = false
  default     = "humanitec-operator"
}
variable "helm_release_version" {
  type        = string
  description = "Chart version to use for the Operator installation in the format `X.Y.Z`. If this is not specified, the latest version is installed."
  nullable    = true
  default     = null
}
variable "helm_release_repository" {
  description = "Repository where to locate the requested chart. If is a URL the chart is installed without installing the repository. Set it to `null` for a local chart."
  type        = string
  nullable    = true
  default     = "oci://ghcr.io/humanitec/charts"
}
variable "helm_release_chart" {
  description = "Chart name to be installed. A path may be used."
  type        = string
  nullable    = false
  default     = "humanitec-operator"
}
variable "helm_release_atomic" {
  description = "If set, installation process purges chart on fail. The wait flag will be set automatically if atomic is used. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_cleanup_on_fail" {
  description = "Allow deletion of new resources created in this upgrade when upgrade fails. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_dependency_update" {
  description = "Run helm dependency update before installing the chart. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_description" {
  description = "Add a custom description"
  type        = string
  default     = null
}
variable "helm_release_devel" {
  description = "Use chart development versions, too. Equivalent to version '>0.0.0-0'. If `helm_release_version` is set, this is ignored"
  type        = bool
  default     = null
}
variable "helm_release_disable_crd_hooks" {
  description = "Prevent CRD hooks from running, but run other hooks. See helm install --no-crd-hook"
  type        = bool
  default     = null
}
variable "helm_release_disable_openapi_validation" {
  description = "If set, the installation process will not validate rendered templates against the Kubernetes OpenAPI Schema. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_disable_webhooks" {
  description = "Prevent hooks from running. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_force_update" {
  description = "Force resource update through delete/recreate if needed. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_keyring" {
  description = "Location of public keys used for verification. Used only if `helm_release_verify` is true. Defaults to `/.gnupg/pubring.gpg` in the location set by `home`."
  type        = string
  default     = null
}
variable "helm_release_lint" {
  description = "Run helm lint when planning. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_max_history" {
  description = "Limit the maximum number of revisions saved per release. Use 0 for no limit. Defaults to 0 (no limit)."
  type        = number
  default     = null
}
variable "helm_release_pass_credentials" {
  description = "Pass credentials to all domains. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_postrender" {
  description = "Postrender command configuration."
  type = object({
    binary_path = string
    args        = optional(list(string))
  })
  default = null
}
variable "helm_release_recreate_pods" {
  description = "Perform pods restart during upgrade/rollback. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_render_subchart_notes" {
  description = "If set, render subchart notes along with the parent. Defaults to `true`."
  type        = bool
  default     = null
}
variable "helm_release_replace" {
  description = "Re-use the given name, even if that name is already used. This is unsafe in production. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_repository_ca_file" {
  description = "The repositories CA File"
  type        = string
  default     = null
}
variable "helm_release_repository_cert_file" {
  description = "The repositories cert file"
  type        = string
  default     = null
}
variable "helm_release_repository_key_file" {
  description = "The repositories cert key file"
  type        = string
  default     = null
}
variable "helm_release_repository_password" {
  description = "Password for HTTP basic authentication"
  type        = string
  sensitive   = true
  default     = null
}
variable "helm_release_repository_username" {
  description = "Username for HTTP basic authentication"
  type        = string
  default     = null
}
variable "helm_release_reset_values" {
  description = "When upgrading, reset the values to the ones built into the chart. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_reuse_values" {
  description = "When upgrading, reuse the last release's values and merge in any overrides. If 'helm_release_reset_values' is specified, this is ignored. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_set" {
  description = "Custom values to be merged with the values."
  type = list(object({
    name  = string
    value = optional(string)
    type  = optional(string)
  }))
  nullable = false
  default  = []
}
variable "helm_release_set_wo" {
  description = "Custom values to be merged with the values. This is the same as \"helm_release_set\" but write-only."
  type = list(object({
    name  = string
    value = string
    type  = optional(string)
  }))
  ephemeral = true
  nullable  = false
  default   = []
}
variable "helm_release_set_wo_revision" {
  description = "The current revision of the write-only \"helm_release_set_wo\" attribute. Incrementing this integer value will cause Terraform to update the write-only value."
  type        = number
  default     = null
}
variable "helm_release_set_list" {
  description = "Custom list values to be merged with the values."
  type = list(object({
    name  = string
    value = list(string)
  }))
  nullable = false
  default  = []
}
variable "helm_release_set_sensitive" {
  description = "Custom sensitive values to be merged with the values."
  type = list(object({
    name  = string
    value = string
    type  = optional(string)
  }))
  sensitive = true
  nullable  = false
  default   = []
}
variable "helm_release_skip_crds" {
  description = "If set, no CRDs will be installed. By default, CRDs are installed if not already present. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_take_ownership" {
  description = "If set, allows Helm to adopt existing resources not marked as managed by the release. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_timeout" {
  description = "Time in seconds to wait for any individual Kubernetes operation. Defaults to 300 seconds."
  type        = number
  default     = null
}
variable "helm_release_upgrade_install" {
  description = "If true, the provider will install the release at the specified version even if a release not controlled by the provider is present: this is equivalent to running 'helm upgrade --install' with the Helm CLI. WARNING: this may not be suitable for production use -- see the 'Upgrade Mode' note in the provider documentation. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_values" {
  description = "List of values in raw yaml format to pass to Helm. If `use_workload_identity` is `true`, the module prepends the Workload Identity values, so values passed in here are merged with them and take precedence."
  type        = list(string)
  default     = null
}
variable "helm_release_verify" {
  description = "Verify the package before installing it. Defaults to `false`."
  type        = bool
  default     = null
}
variable "helm_release_wait" {
  description = "Will wait until all resources are in a ready state before marking the release as successful. Defaults to `true`."
  type        = bool
  default     = null
}
variable "helm_release_wait_for_jobs" {
  description = "If wait is enabled, will wait until all Jobs have been completed before marking the release as successful. Defaults to `false`."
  type        = bool
  default     = null
}
