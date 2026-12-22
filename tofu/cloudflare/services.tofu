# github pages; cloudflare flattens the cname on the apex
resource "cloudflare_dns_record" "website" {
  zone_id = local.zone_id

  name = "hilorioze.com"
  type = "CNAME"

  content = "hilorioze.github.io"

  ttl = local.automatic_ttl
}

resource "cloudflare_dns_record" "website_www" {
  zone_id = local.zone_id

  name = "www.hilorioze.com"
  type = "CNAME"

  content = "hilorioze.com"

  ttl = local.automatic_ttl
}

resource "cloudflare_dns_record" "service" {
  for_each = {
    # keep-sorted start
    archisteamfarm               = { host = "se0" }
    carcass                      = { host = "se0" }
    cex                          = { host = "se0" }
    claude-code-gateway          = { host = "se0" }
    cliproxyapi                  = { host = "se0" }
    codex-radar                  = { host = "se0", proxied = true }
    dashboard                    = { host = "se0", proxied = true }
    fakesynology                 = { host = "se0" }
    grafana                      = { host = "se0" }
    idm                          = { host = "se0" }
    lampac                       = { host = "se0" }
    loki                         = { host = "se0" }
    mud                          = { host = "se0" }
    niks3                        = { host = "se0" }
    restic                       = { host = "cex-nixos" }
    status                       = { host = "se0", proxied = true }
    telegram-bot-api             = { host = "se0" }
    twitch-drops-miner-caligula  = { host = "se0" }
    twitch-drops-miner-hilorioze = { host = "se0" }
    twitch-drops-miner-zikkk     = { host = "se0" }
    # keep-sorted end
  }

  zone_id = local.zone_id

  name = "${each.key}.hilorioze.com"
  type = "CNAME"

  content = "${each.value.host}.hilorioze.com"

  ttl     = local.automatic_ttl
  proxied = lookup(each.value, "proxied", false)
}

# headscale; a cname would hand resolvers hel0's name, which tailnet dns answers with hel0's tailnet address, and tailscaled dials control outside the tunnel
resource "cloudflare_dns_record" "control_ipv4" {
  zone_id = local.zone_id

  name = "hs.hilorioze.com"
  type = "A"

  content = local.servers.hel0.ipv4

  ttl = local.automatic_ttl
}

moved {
  from = cloudflare_dns_record.service["hs"]
  to   = cloudflare_dns_record.control_ipv4
}

resource "cloudflare_dns_record" "control_ipv6" {
  zone_id = local.zone_id

  name = "hs.hilorioze.com"
  type = "AAAA"

  content = local.servers.hel0.ipv6

  ttl = local.automatic_ttl

  depends_on = [cloudflare_dns_record.control_ipv4] # cloudflare refuses it while the old cname of the name exists
}
