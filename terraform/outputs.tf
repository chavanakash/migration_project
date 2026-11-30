output "kubeconfig_path" {
  value = kind_cluster.lab.kubeconfig_path
}

output "urls" {
  value = {
    app     = "http://urlshort.localtest.me:8080"
    argocd  = "http://argocd.localtest.me:8080"
    grafana = "http://grafana.localtest.me:8080"
  }
}

output "argocd_password_cmd" {
  value = "kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
}
