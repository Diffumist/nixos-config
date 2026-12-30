locals {
  # Managed Cloudflare zones (excludes sla.qzz.io and nixos.bond).
  cloudflare_zones = toset([
    "diffumist.me",
    "diffumist.io",
    "diffumist.moe",
    "diffumist.dev",
    "503418.xyz",
    "mux.im",
    "418.cat",
  ])

  # .im TLD does not support DNSSEC at the registry.
  dnssec_zones = setsubtract(local.cloudflare_zones, ["mux.im"])

  # Own GCP subnets excluded from GCP scanner challenge.
  own_gcp_cidrs = [
    "35.212.132.0/24",
    "35.211.15.0/24",
  ]

  base_zone_settings = {
    # SSL/TLS
    ssl                      = "strict"
    min_tls_version          = "1.2"
    always_use_https         = "on"
    tls_1_3                  = "zrt"
    automatic_https_rewrites = "on"
    ech                      = "on"
    pq_keyex                 = "on"

    # Speed & Network
    http3         = "on"
    "0rtt"        = "on"
    early_hints   = "on"
    brotli        = "on"
    rocket_loader = "off"
    websockets    = "on"
    ipv6          = "on"

    # Security, Scrape Shield & Caching
    security_level     = "low"
    browser_check      = "on"
    email_obfuscation  = "off"
    hotlink_protection = "off"
    always_online      = "off"
  }

  zone_setting_pairs = {
    for pair in setproduct(local.cloudflare_zones, keys(local.base_zone_settings)) :
    "${pair[0]}/${pair[1]}" => {
      zone       = pair[0]
      setting_id = pair[1]
      value      = local.base_zone_settings[pair[1]]
    }
  }

  base_waf_rules = [
    {
      ref         = "block_scanner_paths"
      description = "Block common scanner and secret probe paths"
      action      = "block"
      enabled     = true
      expression = join(" ", [
        "lower(http.request.uri.path) in {",
        "\"/.env\" \"/config.json\" \"/env.json\" \"/firebase-config.json\"",
        "\"/asset-manifest.json\" \"/wp-login.php\" \"/xmlrpc.php\" \"/internal/telemetry/traces\"",
        "}",
        "or starts_with(lower(http.request.uri.path), \"/wp-\")",
        "or starts_with(lower(http.request.uri.path), \"/.git\")",
        "or ends_with(lower(http.request.uri.path), \".map\")",
        "or ends_with(lower(http.request.uri.path), \".php\")",
      ])
    },
    {
      ref         = "skip_verified_bots_and_apis"
      description = "Skip verified bots, non-HTML clients, and API endpoints"
      action      = "skip"
      action_parameters = {
        ruleset = "current"
      }
      logging = {
        enabled = true
      }
      enabled = true
      expression = join(" ", [
        "(cf.verified_bot_category in {",
        "\"Search Engine Crawler\" \"Page Preview\" \"Accessibility\" \"Webhooks\" \"Archiver\" \"Aggregator\"",
        "})",
        "or not any(http.request.headers[\"accept\"][*] contains \"text/html\")",
        "or starts_with(http.request.uri.path, \"/api/\")",
        "or starts_with(http.request.uri.path, \"/_matrix/\")",
        "or starts_with(http.request.uri.path, \"/.well-known/\")",
        "or http.request.uri.path eq \"/healthz\"",
        "or starts_with(http.request.uri.path, \"/identity/\")",
        "or starts_with(http.request.uri.path, \"/notifications/\")",
        "or starts_with(http.request.uri.path, \"/webhook\")",
        "or starts_with(http.request.uri.path, \"/v1/\")",
        "or starts_with(http.request.uri.path, \"/v2/\")",
      ])
    },
    {
      ref         = "challenge_suspicious_browser_requests"
      description = "Managed Challenge for suspicious HTML browser UAs and headers"
      action      = "managed_challenge"
      enabled     = true
      expression = join(" ", [
        "http.request.method eq \"GET\"",
        "and any(http.request.headers[\"accept\"][*] contains \"text/html\")",
        "and (",
        "not starts_with(http.user_agent, \"Mozilla/5.0 (\")",
        "or http.user_agent eq \"Mozilla/5.0\"",
        "or http.user_agent eq \"Mozilla/5.0 (compatible)\"",
        "or lower(http.user_agent) contains \"http\"",
        "or lower(http.user_agent) contains \"bot\"",
        "or not len(http.request.headers[\"accept-encoding\"]) > 0",
        "or not len(http.request.headers[\"accept-language\"]) > 0",
        "or any(http.request.headers[\"accept-encoding\"][*] eq \"identity\")",
        "or len(http.request.headers[\"x-cache\"]) > 0",
        "or len(http.request.headers[\"cdn-loopcount\"]) > 0",
        "or (len(http.request.headers[\"trailer\"]) > 0 and not http.user_agent contains \"Firefox\")",
        "or len(http.request.headers[\"x-frame-options\"]) > 0",
        "or len(http.request.headers[\"accept-charset\"]) > 0",
        "or (http.user_agent contains \"Firefox\" and len(http.request.headers[\"sec-ch-ua\"]) > 0)",
        ")",
      ])
    },
    {
      ref         = "challenge_gcp_scanners"
      description = "Managed Challenge for unverified GCP HTML scanners"
      action      = "managed_challenge"
      enabled     = true
      expression = join(" ", [
        "ip.src.asnum in {396982 15169}",
        "and not ip.src in {${join(" ", local.own_gcp_cidrs)}}",
      ])
    },
  ]
}

data "cloudflare_zones" "all" {
  for_each = local.cloudflare_zones
  name     = each.key
}

# --- WAF Custom Rules (http_request_firewall_custom) ---

resource "cloudflare_ruleset" "waf_custom" {
  for_each = local.cloudflare_zones

  zone_id = data.cloudflare_zones.all[each.key].result[0].id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_firewall_custom"
  rules   = local.base_waf_rules
}

# --- Bot Management ---

resource "cloudflare_bot_management" "all" {
  for_each = local.cloudflare_zones

  zone_id            = data.cloudflare_zones.all[each.key].result[0].id
  ai_bots_protection = "block"
  crawler_protection = "enabled"
  enable_js          = true
  fight_mode         = false
}

# --- Zone Settings (SSL/TLS, Speed, Security) ---

resource "cloudflare_zone_setting" "all" {
  for_each = local.zone_setting_pairs

  zone_id    = data.cloudflare_zones.all[each.value.zone].result[0].id
  setting_id = each.value.setting_id
  value      = each.value.value
}

# --- Managed Transforms ---

resource "cloudflare_managed_transforms" "all" {
  for_each = local.cloudflare_zones

  zone_id                 = data.cloudflare_zones.all[each.key].result[0].id
  managed_request_headers = []
  managed_response_headers = [
    {
      id      = "remove_x-powered-by_header"
      enabled = true
    },
  ]
}

# --- Security.txt (RFC 9116) ---

resource "cloudflare_security_txt" "all" {
  for_each = local.cloudflare_zones

  zone_id             = data.cloudflare_zones.all[each.key].result[0].id
  enabled             = true
  contact             = ["mailto:i@mux.im"]
  canonical           = ["https://${each.key}/.well-known/security.txt"]
  preferred_languages = "zh, en"
  expires             = "2027-12-22T00:00:00Z"
}

# --- DNSSEC ---

resource "cloudflare_zone_dnssec" "all" {
  for_each = local.dnssec_zones

  zone_id = data.cloudflare_zones.all[each.key].result[0].id
  status  = "active"
}

output "dnssec_ds" {
  value = {
    for z, r in cloudflare_zone_dnssec.all : z => {
      status      = r.status
      ds          = r.ds
      key_tag     = r.key_tag
      algorithm   = r.algorithm
      digest_type = r.digest_type
      digest      = r.digest
    }
  }
}

# --- WAF Rate Limiting Rules (http_ratelimit) ---

resource "cloudflare_ruleset" "waf_ratelimit_diffumist_me" {
  zone_id = data.cloudflare_zones.all["diffumist.me"].result[0].id
  name    = "default"
  kind    = "zone"
  phase   = "http_ratelimit"

  rules = [
    {
      ref         = "dfa0c239de134db3b648301c8ae052ea"
      description = "Leaked credential check"
      action      = "block"
      enabled     = true
      expression  = "(cf.waf.credential_check.password_leaked)"
      ratelimit = {
        characteristics = [
          "ip.src",
          "cf.colo.id",
        ]
        mitigation_timeout  = 10
        period              = 10
        requests_per_period = 5
      }
    },
  ]
}

resource "cloudflare_ruleset" "waf_ratelimit_diffumist_dev" {
  zone_id = data.cloudflare_zones.all["diffumist.dev"].result[0].id
  name    = "default"
  kind    = "zone"
  phase   = "http_ratelimit"

  rules = [
    {
      ref         = "44f3d14dee8f4a28bd64fda9f58820a6"
      description = "Grafana query API per IP"
      action      = "block"
      enabled     = true
      expression  = "(http.host eq \"grafana.diffumist.dev\" and (starts_with(http.request.uri.path, \"/api/ds/query\") or starts_with(http.request.uri.path, \"/api/datasources/\")))"
      ratelimit = {
        characteristics = [
          "ip.src",
          "cf.colo.id",
        ]
        mitigation_timeout  = 10
        period              = 10
        requests_per_period = 100
      }
    },
  ]
}

# --- Redirect Rules (http_request_dynamic_redirect) ---

resource "cloudflare_ruleset" "redirect" {
  for_each = local.cloudflare_zones

  zone_id = data.cloudflare_zones.all[each.key].result[0].id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_dynamic_redirect"

  rules = [
    {
      ref         = "redirect_www_to_apex"
      description = "Redirect www to apex domain"
      action      = "redirect"
      enabled     = true
      expression  = "(http.host eq \"www.${each.key}\")"
      action_parameters = {
        from_value = {
          preserve_query_string = true
          status_code           = 301
          target_url = {
            expression = "concat(\"https://${each.key}\", http.request.uri.path)"
          }
        }
      }
    },
  ]
}

# --- Cloudflare Pages ---

locals {
  blog_account_id = data.cloudflare_zones.all["diffumist.me"].result[0].account.id
  blog_env_vars = {
    ZOLA_VERSION = { type = "plain_text", value = "0.23.6" }
  }
}

import {
  to = cloudflare_pages_project.blog
  id = "${local.blog_account_id}/diffumist-github-io"
}

resource "cloudflare_pages_project" "blog" {
  account_id        = local.blog_account_id
  name              = "diffumist-github-io"
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner     = "Diffumist"
      repo_name = "diffumist.github.io"
    }
  }

  build_config = {
    build_command   = "zola build"
    destination_dir = "dist"
  }

  deployment_configs = {
    preview = { env_vars = local.blog_env_vars }
    production = {
      env_vars  = local.blog_env_vars
      placement = { mode = "smart" }
    }
  }
}

resource "cloudflare_pages_domain" "blog" {
  account_id   = local.blog_account_id
  project_name = cloudflare_pages_project.blog.name
  name         = "blog.diffumist.me"
}
