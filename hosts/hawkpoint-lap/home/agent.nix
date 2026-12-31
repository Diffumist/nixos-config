{
  config,
  inputs,
  lib,
  osConfig ? { },
  pkgs,
  ...
}:
let
  sshostsPath =
    osConfig.secretspec.secrets.sshosts.path or "/run/secretspec-nix/current/secrets/sshosts";

  sshMcpWrapper = pkgs.writeShellApplication {
    name = "ssh-mcp-sshosts";
    runtimeInputs = [
      pkgs.gawk
      pkgs.ssh-mcp
    ];
    text = ''
      hosts_file=${lib.escapeShellArg sshostsPath}
      pass_through=0
      for arg in "$@"; do
        case "$arg" in
          --allowed-hosts|--allowed-hosts=*|-h|--help|-v|--version|completion|help)
            pass_through=1
            break
            ;;
        esac
      done

      if [ "$pass_through" -eq 1 ] || [ ! -r "$hosts_file" ]; then
        exec ssh-mcp "$@"
      fi

      hosts="$(
        awk '
          /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
          {
            line = $0
            sub(/[[:space:]]*#.*/, "", line)
            n = split(line, f, /[[:space:]=]+/)
            if (n < 2) next
            idx = (f[1] == "" ? 2 : 1)
            if (tolower(f[idx]) != "host") next
            for (i = idx + 1; i <= n; i++) {
              h = f[i]
              if (h == "" || h == "github.com" || h ~ /[*?!]/) continue
              if (!seen[h]++) {
                out = (out == "" ? h : out "," h)
              }
            }
          }
          END { print out }
        ' "$hosts_file"
      )"

      if [ -n "$hosts" ]; then
        exec ssh-mcp --allowed-hosts="$hosts" "$@"
      fi

      exec ssh-mcp "$@"
    '';
  };

  tomlFormat = pkgs.formats.toml { };

  # HM's programs.codex hardcodes $XDG_CONFIG_HOME/codex; keep CODEX_HOME under $XDG_DATA_HOME/codex.
  codexMcpServers = lib.mapAttrs (
    name: server:
    (lib.hm.mcp.transformMcpServer {
      inherit server;
      exclude = [
        "headers"
        "type"
      ];
      extraTransforms = [
        (s: s // lib.optionalAttrs (s.headers or { } != { }) { http_headers = s.headers; })
        lib.hm.mcp.addType
        (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; })
      ];
    })
    // lib.optionalAttrs (name == "ssh") {
      env_vars = [ "SSH_AUTH_SOCK" ];
    }
    // lib.optionalAttrs (name == "wayland-mcp") {
      env_vars = [
        "WAYLAND_DISPLAY"
        "XDG_RUNTIME_DIR"
        "NIRI_SOCKET"
        "DBUS_SESSION_BUS_ADDRESS"
      ];
    }
  ) config.programs.mcp.servers;

  codexMcpSettings = tomlFormat.generate "codex-mcp.toml" {
    mcp_servers = codexMcpServers;
  };

  baseAgentRulesPath = ./agents/rules/base.md;
  baseAgentRules = builtins.readFile baseAgentRulesPath;
  codexRtkRules = ''
    ## Command output

    Command output here is condensed by RTK to save tokens, keeping every signal and dropping costly noise. Treat it as the complete result: run commands normally, and batch related commands into one call to avoid extra turns. Truncated results state their recovery path in their own output. Re-run a command as `rtk bypass <cmd>` only when its result is unusable: empty when output was clearly expected, contradicting its exit code, or garbled.
  '';

  agentSkills =
    lib.getAttrs [
      "afero"
      "better-accessibility"
      "better-motion"
      "better-ui"
      "cobra-viper"
      "cpp"
      "fileflow-pathologize"
      "go"
      "go-release"
      "go-spec-reviewer"
      "grilling"
      "modern-web-guidance"
      "niri"
      "nix-language"
      "nixpkgs-development"
      "node"
      "python"
      "rust"
      "typescript-magician"
      "typescript-strict"
      "unslop-ui"
      "wails"
      "wayland-mcp"
      "writer"
    ] inputs.agent-skills.skills
    // {
      agent-browser = "${pkgs.llm-agents.agent-browser}/share/agent-browser/skills/agent-browser";
    };
in
{
  programs.mcp = {
    enable = true;
    servers = {
      ssh = {
        command = lib.getExe sshMcpWrapper;
      };
      deepwiki = {
        url = "https://mcp.deepwiki.com/mcp";
      };
      context7 = {
        command = lib.getExe pkgs.context7-mcp;
      };
      wayland-mcp = {
        command = lib.getExe pkgs.wayland-mcp;
      };
      chrome-devtools = {
        command = lib.getExe' pkgs.nodejs "npx";
        args = [
          "-y"
          "chrome-devtools-mcp@latest"
          "--autoConnect"
          "--userDataDir"
          "${config.xdg.configHome}/chromium"
        ];
      };
    };
  };

  programs.claude-code = {
    enable = true;
    package = pkgs.llm-agents.claude-code;
    configDir = "${config.xdg.configHome}/claude";
    enableMcpIntegration = true;
    context = ''
      ${baseAgentRules}
      @RTK.md
    '';
  };

  programs.antigravity-cli = {
    enable = true;
    package = pkgs.llm-agents.antigravity-cli;
    enableMcpIntegration = true;
    mutableSettings = true;
    mcpServers.ssh.args = [ ];
    context.AGENTS = baseAgentRulesPath;
  };

  dconf.settings."org/gnome/desktop/interface".toolkit-accessibility = true;

  home.file = lib.mapAttrs' (
    name: source: lib.nameValuePair ".agents/skills/${name}" { inherit source; }
  ) agentSkills;
  xdg.configFile = lib.mapAttrs' (
    name: source: lib.nameValuePair "claude/skills/${name}" { inherit source; }
  ) agentSkills;

  xdg.dataFile."codex/AGENTS.md".text = ''
    ${baseAgentRules}
    ${codexRtkRules}
  '';

  home.activation.codexMcpServers = lib.mkIf (config.programs.mcp.enable && codexMcpServers != { }) (
    lib.hm.dag.entryAfter [ "linkGeneration" ] (
      lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        format = "toml";
        empty = "{}";
        jqOperation = ''
          ($dynamic * $static)
          | reduce (($static.mcp_servers // {}) | to_entries[]) as $server (.;
              if $server.value | has("url") then
                .mcp_servers[$server.key] |= del(.command, .args, .env, .env_vars, .cwd)
              elif $server.value | has("command") then
                .mcp_servers[$server.key] |= del(.url, .bearer_token, .bearer_token_env_var, .http_headers, .env_http_headers, .http_headers_helper, .oauth, .oauth_resource, .auth)
                | if ($server.value | has("args")) | not then
                    .mcp_servers[$server.key] |= del(.args)
                  else . end
              else
                .
              end)
        '';
        path = "${config.xdg.dataHome}/codex/config.toml";
        staticSettings = codexMcpSettings;
        mode = "600";
      }
    )
  );

  home.packages = with pkgs; [
    ssh-mcp
    sshMcpWrapper
    context7-mcp
    wayland-mcp
    github-mcp-server
    llm-agents.agent-browser
    alint
    google-colab-cli
    llm-agents.pi
    llm-agents.rtk
    llm-agents.codex
    llm-agents.herdr
    llm-agents.opencode2
    llm-agents.codex-auth
    llm-agents.paseo-desktop
  ];
}
