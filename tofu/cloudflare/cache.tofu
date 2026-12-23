# the zone's only ruleset of this phase, so rules of every name go here
resource "cloudflare_ruleset" "cache" {
  zone_id = local.zone_id

  kind  = "zone"
  phase = "http_request_cache_settings"

  name = "default"

  rules = [
    {
      ref         = "3b832d7174dd444f97d75724c9462eab"
      description = "redl"

      expression = "(http.host eq \"redl.hilorioze.com\")"

      action = "set_cache_settings"
      action_parameters = {
        cache = true

        cache_key = { custom_key = { query_string = { exclude = { all = true } } } }

        edge_ttl = {
          mode    = "override_origin"
          default = 31536000

          status_code_ttl = [
            {
              status_code_range = { from = 200, to = 299 }

              value = 31536000
            },
            {
              status_code_range = { from = 300, to = 303 }

              value = -1
            },
            {
              status_code_range = { from = 305, to = 599 }

              value = -1
            },
          ]
        }

        browser_ttl = {
          mode    = "override_origin"
          default = 31536000
        }

        serve_stale = { disable_stale_while_updating = true }

        respect_strong_etags       = true
        origin_error_page_passthru = false
      }
    },

    {
      ref         = "nix-cache-metadata"
      description = "nix-cache-metadata"

      expression = "(http.host eq \"nix-cache.hilorioze.com\" and not starts_with(http.request.uri.path, \"/nar/\"))"

      action = "set_cache_settings"
      action_parameters = {
        cache = true

        cache_key = { custom_key = { query_string = { exclude = { all = true } } } }

        edge_ttl = {
          mode    = "override_origin"
          default = 86400 # 1 day; far below niks3's garbage collection age, so it doesn't outlive the nar

          status_code_ttl = [
            {
              status_code_range = { from = 300, to = 599 }

              value = -1 # a missing path may be pushed any moment
            },
          ]
        }
      }
    },

    {
      ref         = "nix-cache-nar"
      description = "nix-cache-nar"

      expression = "(http.host eq \"nix-cache.hilorioze.com\" and starts_with(http.request.uri.path, \"/nar/\"))"

      action = "set_cache_settings"
      action_parameters = {
        cache = true

        cache_key = { custom_key = { query_string = { exclude = { all = true } } } }

        edge_ttl = {
          mode    = "override_origin"
          default = 2592000 # 30 days; a nar never changes under its name

          status_code_ttl = [
            {
              status_code_range = { from = 300, to = 599 }

              value = -1 # a missing path may be pushed any moment
            },
          ]
        }
      }
    },
  ]
}
