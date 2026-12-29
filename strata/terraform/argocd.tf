provider "kubectl" {
  host                   = talos_cluster_kubeconfig.reed.kubernetes_client_configuration.host
  cluster_ca_certificate = base64decode(talos_cluster_kubeconfig.reed.kubernetes_client_configuration.ca_certificate)
  client_certificate     = base64decode(talos_cluster_kubeconfig.reed.kubernetes_client_configuration.client_certificate)
  client_key             = base64decode(talos_cluster_kubeconfig.reed.kubernetes_client_configuration.client_key)
  load_config_file       = false
  apply_retry_count      = 5
}

data "kubectl_kustomize_documents" "argocd" {
  target = "${path.module}/../manifest/argocd"
}

locals {
  argocd_documents = {
    for document in data.kubectl_kustomize_documents.argocd.documents :
    "${yamldecode(document).kind}/${yamldecode(document).metadata.name}" => document
  }
  argocd_foundation = ["Namespace", "CustomResourceDefinition"]
}

# Installs ArgoCD once. It manages the same folder itself from then on, so
# terraform neither updates nor deletes what it put there
resource "kubectl_manifest" "argocd_foundation" {
  for_each = {
    for name, document in local.argocd_documents :
    name => document if contains(local.argocd_foundation, split("/", name)[0])
  }
  depends_on        = [talos_machine_bootstrap.reed]
  yaml_body         = each.value
  server_side_apply = true
  force_conflicts   = true
  apply_only        = true

  lifecycle {
    ignore_changes = all
  }
}

resource "kubectl_manifest" "argocd" {
  for_each = {
    for name, document in local.argocd_documents :
    name => document if !contains(local.argocd_foundation, split("/", name)[0])
  }
  depends_on        = [kubectl_manifest.argocd_foundation]
  yaml_body         = each.value
  server_side_apply = true
  force_conflicts   = true
  apply_only        = true

  lifecycle {
    ignore_changes = all
  }
}
