variable "cluster_name" {
  type    = string
  default = "migration-lab"
}

variable "worker_count" {
  type    = number
  default = 2
}

variable "git_repo_url" {
  description = "Your fork of this repo - Argo CD syncs from it."
  type        = string
  default     = "https://github.com/chavanakash/migration_project.git"
}

variable "traefik_chart_version" {
  type    = string
  default = "43.0.0"
}

variable "argocd_chart_version" {
  type    = string
  default = "10.20.2"
}

variable "argocd_apps_chart_version" {
  type    = string
  default = "2.0.10"
}
