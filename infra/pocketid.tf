# --- User Groups ---

resource "pocketid_group" "diffumist" {
  name          = "diffumist"
  friendly_name = "Diffumist"
}

# --- Users ---

resource "pocketid_user" "diffumist" {
  username       = "diffumist"
  email          = "me@diffumist.me"
  email_verified = true
  first_name     = "Diffumist"
  last_name      = ""
  display_name   = "Diffumist"
  is_admin       = true
  disabled       = false
  groups         = [pocketid_group.diffumist.id]
}

# --- OIDC Clients ---

resource "pocketid_client" "komari" {
  name                = "Komari"
  callback_urls       = ["https://sla.qzz.io/api/oauth_callback"]
  launch_url          = "https://sla.qzz.io/"
  is_public           = false
  pkce_enabled        = false
  allowed_user_groups = [pocketid_group.diffumist.id]
}

resource "pocketid_client" "garage_ui" {
  name                = "Garage UI"
  callback_urls       = ["https://s3-ui.418.cat/auth/oidc/callback"]
  launch_url          = "https://s3-ui.418.cat"
  is_public           = false
  pkce_enabled        = false
  allowed_user_groups = [pocketid_group.diffumist.id]
}

resource "pocketid_client" "oauth2" {
  name = "OAuth2"
  callback_urls = [
    "https://oauth.diffumist.me/oauth2/callback",
    "https://oauth.diffumist.dev/oauth2/callback",
    "https://oauth.503418.xyz/oauth2/callback",
    "https://oauth.diffumist.io/oauth2/callback",
    "https://oauth.diffumist.moe/oauth2/callback",
    "https://oauth.418.cat/oauth2/callback",
    "https://oauth.mux.im/oauth2/callback",
  ]
  is_public           = false
  pkce_enabled        = true
  allowed_user_groups = [pocketid_group.diffumist.id]
}

resource "pocketid_client" "tuwunel" {
  name = "Tuwunel"
  callback_urls = [
    "https://mux.im/_matrix/client/unstable/login/sso/callback/0f44bde0-a99b-4e16-b1a9-876f8c55196c",
  ]
  is_public           = false
  pkce_enabled        = false
  allowed_user_groups = [pocketid_group.diffumist.id]
}

resource "pocketid_client" "grafana" {
  name                = "Grafana"
  callback_urls       = ["https://grafana.diffumist.dev/login/generic_oauth"]
  launch_url          = "https://grafana.diffumist.dev"
  is_public           = false
  pkce_enabled        = false
  allowed_user_groups = [pocketid_group.diffumist.id]
}

resource "pocketid_client" "headscale" {
  client_id           = "headscale"
  name                = "Headscale"
  callback_urls       = ["https://scale.503418.xyz/oidc/callback"]
  is_public           = false
  pkce_enabled        = true
  allowed_user_groups = [pocketid_group.diffumist.id]
}
