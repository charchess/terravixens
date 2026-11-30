variable "dns_upstreams" {
  description = "Ordered recursive DNS servers used by K3s pods for non-cluster names."
  type        = list(string)
  default     = ["192.168.200.69", "1.1.1.1"]

  validation {
    condition     = length(var.dns_upstreams) > 0 && alltrue([for upstream in var.dns_upstreams : can(cidrhost("${upstream}/32", 0))])
    error_message = "dns_upstreams must contain at least one IPv4 address."
  }
}
