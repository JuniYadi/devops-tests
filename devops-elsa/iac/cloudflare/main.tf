provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

resource "cloudflare_dns_record" "quote_api" {
  zone_id = var.zone_id
  name    = var.record_name
  type    = "A"
  content = var.origin_address
  proxied = true
  ttl     = 1 # automatic; required for proxied records
  comment = "quote-api origin, managed by Terraform"
}

# Adopt the record that was created by hand. Format for v5: <zone_id>/<dns_record_id>.
import {
  to = cloudflare_dns_record.quote_api
  id = "${var.zone_id}/${var.existing_record_id}"
}

resource "cloudflare_ruleset" "cache" {
  zone_id     = var.zone_id
  name        = "quote-api cache rules"
  description = "Bypass cache for the API, cache static assets aggressively"
  kind        = "zone"
  phase       = "http_request_cache_settings"

  rules = [
    {
      description = "Never cache API responses"
      action      = "set_cache_settings"
      enabled     = true
      expression  = "(http.host eq \"${var.record_name}\" and starts_with(http.request.uri.path, \"/api/\"))"
      action_parameters = {
        cache = false
      }
    },
    {
      description = "Cache static assets for a long time"
      action      = "set_cache_settings"
      enabled     = true
      expression  = "(http.host eq \"${var.record_name}\" and (starts_with(http.request.uri.path, \"/static/\") or http.request.uri.path.extension in {\"css\" \"js\" \"png\" \"jpg\" \"jpeg\" \"gif\" \"svg\" \"ico\" \"woff\" \"woff2\" \"webp\"}) and not starts_with(http.request.uri.path, \"/api/\"))"
      action_parameters = {
        cache = true
        edge_ttl = {
          mode    = "override_origin"
          default = 2592000 # 30 days
        }
        browser_ttl = {
          mode    = "override_origin"
          default = 86400 # 1 day
        }
      }
    },
  ]
}
