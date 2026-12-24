locals {
  # every name leads to each of the hosts; cloudflare, and clients of the names without it, try another when one doesn't answer
  garage_records = {
    for pair in setproduct(
      [
        # keep-sorted start
        { name = "hisonix", proxied = true },
        { name = "nix-cache", proxied = true },
        { name = "s3", proxied = false }, # cloudflare limits the size of an upload
        # keep-sorted end
      ],
      [
        # keep-sorted start
        "de0",
        "se0",
        # keep-sorted end
      ]
    ) : "${pair[0].name}/${pair[1]}" => merge(pair[0], { host = pair[1] })
  }
}

resource "cloudflare_dns_record" "garage_ipv4" {
  for_each = local.garage_records

  zone_id = local.zone_id

  name = "${each.value.name}.hilorioze.com"
  type = "A"

  content = local.servers[each.value.host].ipv4

  ttl     = local.automatic_ttl
  proxied = each.value.proxied
}

resource "cloudflare_dns_record" "garage_ipv6" {
  for_each = local.garage_records

  zone_id = local.zone_id

  name = "${each.value.name}.hilorioze.com"
  type = "AAAA"

  content = local.servers[each.value.host].ipv6

  ttl     = local.automatic_ttl
  proxied = each.value.proxied
}

moved {
  from = cloudflare_dns_record.nix_cache_ipv4["de0"]
  to   = cloudflare_dns_record.garage_ipv4["nix-cache/de0"]
}

moved {
  from = cloudflare_dns_record.nix_cache_ipv4["se0"]
  to   = cloudflare_dns_record.garage_ipv4["nix-cache/se0"]
}

moved {
  from = cloudflare_dns_record.nix_cache_ipv6["de0"]
  to   = cloudflare_dns_record.garage_ipv6["nix-cache/de0"]
}

moved {
  from = cloudflare_dns_record.nix_cache_ipv6["se0"]
  to   = cloudflare_dns_record.garage_ipv6["nix-cache/se0"]
}
