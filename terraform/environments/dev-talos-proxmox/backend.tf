terraform {
  # Dev Talos/Proxmox state is intentionally isolated from every shared or
  # production backend and remains on the approved dev operator runner.
  backend "local" {
    path = "state/terraform.tfstate"
  }
}
