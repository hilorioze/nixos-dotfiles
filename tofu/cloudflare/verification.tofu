# proves the domain to the lsposed modules repo for `com.hilorioze.*` module ids; the value is the github account
resource "cloudflare_dns_record" "lsposed_modules_repo_verification" {
  zone_id = local.zone_id

  name = "hilorioze.com"
  type = "TXT"

  content = "\"lsposed-modules-repo-verification=hilorioze\""

  ttl = local.automatic_ttl
}
