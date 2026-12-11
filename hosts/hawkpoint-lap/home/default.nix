{
  pkgs,
  config,
  ...
}:
{
  imports = [
    ./agent.nix
    ./dev.nix
    ./shell.nix
    ./xdgdir.nix
    ./desktop.nix
  ];
  # services
  services.mpris-proxy.enable = true;
  systemd.user.services.aria2 = {
    Unit = {
      Description = "Aria2 daemon";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${pkgs.aria2}/bin/aria2c --conf-path=%h/.config/aria2/aria2.conf";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
  # programs
  programs = {
    home-manager.enable = true;
    aria2 = {
      enable = true;
      settings = {
        dir = "/home/diffumist/Downloads";
        continue = true;
        always-resume = false;
        remote-time = true;
        disk-cache = "64M";
        file-allocation = "none";
        max-concurrent-downloads = 5;
        max-connection-per-server = 16;
        split = 64;
        min-split-size = "4M";
        allow-piece-length-change = true;
        http-accept-gzip = true;
        content-disposition-default-utf8 = true;
        enable-rpc = true;
        rpc-listen-all = false;
        rpc-allow-origin-all = false;
        rpc-listen-port = 6800;
      };
    };
    chromium = {
      enable = true;
      commandLineArgs = [
        "--ozone-platform-hint=auto"
        "--enable-features=VaapiVideoDecodeLinuxGL"
        "--ignore-gpu-blocklist"
        "--enable-gpu-rasterization"
        "--enable-wayland-ime"
        "--wayland-text-input-version=3"
        "--webrtc-ip-handling-policy=disable_non_proxied_udp"
      ];
    };
  };
  home.packages = with pkgs; [
    # CLI
    fff
    mosh
    weavon
    sing-box
    nix-alien
    steam-run
    mitmproxy
    microfetch
    bubblewrap
    attic-client
    android-tools
    (pkgs.writeShellApplication {
      name = "niri-single-monitor";
      runtimeInputs = [ config.wayland.windowManager.niri.package ];
      text = ''
        output="eDP-1"
        # shellcheck disable=SC2329
        restore_output() {
          env -u LD_LIBRARY_PATH -u LD_PRELOAD niri msg output "$output" on >/dev/null 2>&1 || true
        }
        trap restore_output EXIT HUP INT TERM
        env -u LD_LIBRARY_PATH -u LD_PRELOAD niri msg output "$output" off
        if "$@"; then
          status=0
        else
          status=$?
        fi
        exit "$status"
      '';
    })
    (pkgs.writeShellApplication {
      name = "game-force-1440p";
      runtimeInputs = [
        pkgs.coreutils
        config.wayland.windowManager.niri.package
      ];
      text = ''
        output="HDMI-A-1"

        set_output() {
          env -u LD_LIBRARY_PATH -u LD_PRELOAD niri msg output "$output" "$@"
        }

        # shellcheck disable=SC2329
        restore_output() {
          set_output mode "3840x2160@59.997" >/dev/null 2>&1 || true
          set_output scale 1.5 >/dev/null 2>&1 || true
        }

        trap restore_output EXIT HUP INT TERM
        set_output mode "2560x1440@59.951"
        set_output scale 1

        if "$@"; then
          status=0
        else
          status=$?
        fi
        exit "$status"
      '';
    })
    # GUI
    # qq
    pail
    alma
    winc
    pods
    tuba
    rufin
    gitte
    mayoi
    papers
    magpie
    wemeet
    sshyard
    vesktop
    gapless
    clapper
    fractal
    rimsort
    # nixpkgs#562933 把 wrapper 的 LD_LIBRARY_PATH 写坏了（带字面引号、$out 未展开），上游修复后删掉
    (localsend.overrideAttrs (old: {
      preFixup = old.preFixup + ''
        extraWrapProgramArgs+=(--prefix LD_LIBRARY_PATH : "${lib.getLib zlib}/lib:$out/app/localsend/lib")
      '';
    }))
    fragments
    mygo-music
    apostrophe
    typesetter
    adwsteamgtk
    field-monitor
    ayugram-desktop
    teamspeak6-client
  ];
  home.shell.enableFishIntegration = true;
  home.shell.enableBashIntegration = false;
  home.preferXdgDirectories = true;
  home.stateVersion = "26.05";
}
