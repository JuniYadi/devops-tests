variable "cloudflare_api_token" {
  description = "Cloudflare API token (DNS Write, Zone Rulesets/Cache Settings Write). Supply via TF_VAR_cloudflare_api_token."
  type        = string
  sensitive   = true
}

variable "zone_id" {
  description = "Cloudflare zone ID of example.com."
  type        = string
}

variable "existing_record_id" {
  description = "ID of the manually created quote-api DNS record to adopt (see the import block in main.tf)."
  type        = string
}

variable "record_name" {
  description = "Fully qualified record name."
  type        = string
  default     = "quote-api.example.com"
}

variable "origin_address" {
  description = "Origin IPv4 address (documentation range by default; replace with the real origin)."
  type        = string
  default     = "203.0.113.10"
}
