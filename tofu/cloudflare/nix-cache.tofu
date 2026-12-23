locals {
  # hosts serving the niks3 bucket; cloudflare spreads requests between them and tries another when one doesn't answer
  nix_cache_hosts = toset([
    # keep-sorted start
    "de0",
    "se0",
    # keep-sorted end
  ])
}

resource "cloudflare_dns_record" "nix_cache_ipv4" {
  for_each = local.nix_cache_hosts

  zone_id = local.zone_id

  name = "nix-cache.hilorioze.com"
  type = "A"

  content = local.servers[each.key].ipv4

  ttl     = local.automatic_ttl
  proxied = true
}

resource "cloudflare_dns_record" "nix_cache_ipv6" {
  for_each = local.nix_cache_hosts

  zone_id = local.zone_id

  name = "nix-cache.hilorioze.com"
  type = "AAAA"

  content = local.servers[each.key].ipv6

  ttl     = local.automatic_ttl
  proxied = true
}
