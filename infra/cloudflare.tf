data "cloudflare_zones" "cat_418" {
  name = "418.cat"
}

resource "cloudflare_ruleset" "cat_418_waf_custom" {
  zone_id = data.cloudflare_zones.cat_418.result[0].id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_firewall_custom"

  rules = [
    {
      ref         = "id_418_cat_block_scanner_paths"
      description = "Block id.418.cat scanner paths"
      action      = "block"
      enabled     = true
      expression = join(" ", [
        "(http.host eq \"id.418.cat\") and (",
        "lower(http.request.uri.path) in {",
        "\"/.env\" \"/config.json\" \"/env.json\" \"/firebase-config.json\"",
        "\"/asset-manifest.json\" \"/wp-login.php\" \"/xmlrpc.php\" \"/internal/telemetry/traces\"",
        "}",
        "or starts_with(lower(http.request.uri.path), \"/wp-\")",
        "or starts_with(lower(http.request.uri.path), \"/.git\")",
        "or ends_with(lower(http.request.uri.path), \".map\")",
        "or ends_with(lower(http.request.uri.path), \".php\")",
        ")",
      ])
    },
    {
      ref         = "id_418_cat_challenge_gcp_scanners"
      description = "Managed Challenge for GCP scanners on id.418.cat"
      action      = "managed_challenge"
      enabled     = true
      expression = join(" ", [
        "(http.host eq \"id.418.cat\")",
        "and (ip.src.asnum in {396982 15169})",
        "and not (http.request.uri.path eq \"/healthz\")",
        "and not starts_with(http.request.uri.path, \"/api/oidc/\")",
        "and not starts_with(http.request.uri.path, \"/.well-known/\")",
      ])
    },
  ]
}
