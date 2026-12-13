terraform {
  # >= 1.6 is required: the import block below uses a variable in `id`.
  required_version = ">= 1.6.0"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.30"
    }
  }
}
