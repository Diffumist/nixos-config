{
  config,
  inputs,
  pkgs,
  ...
}:
{
  home.pointerCursor = {
    enable = true;
    dotIcons.enable = false;
    package = pkgs.capitaine-cursors;
    name = "capitaine-cursors";
    size = 24;
    gtk.enable = true;
    x11.enable = true;
  };

  wayland.windowManager.niri = {
    enable = true;
    package = inputs.niri-nix.packages.${pkgs.stdenv.hostPlatform.system}.niri-unstable;
    settings = {
      environment.ELECTRON_OZONE_PLATFORM_HINT = "wayland";
      output = [
        {
          _args = [ "eDP-1" ];
          mode = "2880x1800@120.000";
          position._props = {
            x = 2560;
            y = 0;
          };
          scale = 2.0;
        }
        {
          _args = [ "HDMI-A-1" ];
          mode = "3840x2160@59.997";
          position._props = {
            x = 0;
            y = 0;
          };
          scale = 1.5;
        }
      ];
      layout = {
        gaps = 4;
        preset-column-widths._children = [
          { proportion = 0.33333; }
          { proportion = 0.5; }
          { proportion = 0.66667; }
        ];
        default-column-width.proportion = 0.5;
        focus-ring.off = [ ];
        border.width = 1;
      };
      cursor = {
        xcursor-theme = config.home.pointerCursor.name;
        xcursor-size = config.home.pointerCursor.size;
      };
      layer-rule = [
        {
          match._props.namespace = "^noctalia-backdrop";
          place-within-backdrop = true;
        }
      ];
      input = {
        keyboard = {
          xkb.layout = "us";
          numlock = [ ];
        };
        touchpad = {
          tap = [ ];
          natural-scroll = [ ];
          dwt = [ ];
        };
        mouse.accel-profile = "flat";
      };
      window-rule = [
        {
          geometry-corner-radius = 4;
          clip-to-geometry = true;
        }
        {
          match._props = {
            app-id = "^crychic[.]moe$";
            is-floating = false;
          };
          tiled-state = true;
        }
      ];
      binds = {
        "Mod+Shift+Slash".show-hotkey-overlay = [ ];
        "Mod+Return".spawn = "ghostty";
        "Print" = {
          _props.repeat = false;
          spawn = [
            "noctalia"
            "msg"
            "screenshot-region"
            "--copy-to-clipboard"
          ];
        };
        "Mod+Tab" = {
          _props.repeat = false;
          toggle-overview = [ ];
        };
        "Mod+Q" = {
          _props.repeat = false;
          close-window = [ ];
        };

        "Mod+Left".focus-column-left = [ ];
        "Mod+Down".focus-window-down = [ ];
        "Mod+Up".focus-window-up = [ ];
        "Mod+Right".focus-column-right = [ ];
        "Mod+H".focus-column-left = [ ];
        "Mod+J".focus-window-down = [ ];
        "Mod+K".focus-window-up = [ ];
        "Mod+L".focus-column-right = [ ];

        "Mod+Ctrl+Left".move-column-left = [ ];
        "Mod+Ctrl+Down".move-window-down = [ ];
        "Mod+Ctrl+Up".move-window-up = [ ];
        "Mod+Ctrl+Right".move-column-right = [ ];
        "Mod+Ctrl+H".move-column-left = [ ];
        "Mod+Ctrl+J".move-window-down = [ ];
        "Mod+Ctrl+K".move-window-up = [ ];
        "Mod+Ctrl+L".move-column-right = [ ];

        "Mod+Home".focus-column-first = [ ];
        "Mod+End".focus-column-last = [ ];
        "Mod+Ctrl+Home".move-column-to-first = [ ];
        "Mod+Ctrl+End".move-column-to-last = [ ];

        "Mod+Shift+Left".focus-monitor-left = [ ];
        "Mod+Shift+Down".focus-monitor-down = [ ];
        "Mod+Shift+Up".focus-monitor-up = [ ];
        "Mod+Shift+Right".focus-monitor-right = [ ];
        "Mod+Shift+H".focus-monitor-left = [ ];
        "Mod+Shift+J".focus-monitor-down = [ ];
        "Mod+Shift+K".focus-monitor-up = [ ];
        "Mod+Shift+L".focus-monitor-right = [ ];

        "Mod+Shift+Ctrl+Left".move-column-to-monitor-left = [ ];
        "Mod+Shift+Ctrl+Down".move-column-to-monitor-down = [ ];
        "Mod+Shift+Ctrl+Up".move-column-to-monitor-up = [ ];
        "Mod+Shift+Ctrl+Right".move-column-to-monitor-right = [ ];
        "Mod+Shift+Ctrl+H".move-column-to-monitor-left = [ ];
        "Mod+Shift+Ctrl+J".move-column-to-monitor-down = [ ];
        "Mod+Shift+Ctrl+K".move-column-to-monitor-up = [ ];
        "Mod+Shift+Ctrl+L".move-column-to-monitor-right = [ ];

        "Mod+Page_Down".focus-workspace-down = [ ];
        "Mod+Page_Up".focus-workspace-up = [ ];
        "Mod+U".focus-workspace-down = [ ];
        "Mod+I".focus-workspace-up = [ ];
        "Mod+Ctrl+Page_Down".move-column-to-workspace-down = [ ];
        "Mod+Ctrl+Page_Up".move-column-to-workspace-up = [ ];
        "Mod+Ctrl+U".move-column-to-workspace-down = [ ];
        "Mod+Ctrl+I".move-column-to-workspace-up = [ ];

        "Mod+WheelScrollDown" = {
          _props.cooldown-ms = 150;
          focus-workspace-down = [ ];
        };
        "Mod+WheelScrollUp" = {
          _props.cooldown-ms = 150;
          focus-workspace-up = [ ];
        };

        "Mod+1".focus-workspace = 1;
        "Mod+2".focus-workspace = 2;
        "Mod+3".focus-workspace = 3;
        "Mod+4".focus-workspace = 4;
        "Mod+5".focus-workspace = 5;
        "Mod+6".focus-workspace = 6;
        "Mod+7".focus-workspace = 7;
        "Mod+8".focus-workspace = 8;
        "Mod+9".focus-workspace = 9;
        "Mod+Ctrl+1".move-column-to-workspace = 1;
        "Mod+Ctrl+2".move-column-to-workspace = 2;
        "Mod+Ctrl+3".move-column-to-workspace = 3;
        "Mod+Ctrl+4".move-column-to-workspace = 4;
        "Mod+Ctrl+5".move-column-to-workspace = 5;
        "Mod+Ctrl+6".move-column-to-workspace = 6;
        "Mod+Ctrl+7".move-column-to-workspace = 7;
        "Mod+Ctrl+8".move-column-to-workspace = 8;
        "Mod+Ctrl+9".move-column-to-workspace = 9;

        "Mod+BracketLeft".consume-or-expel-window-left = [ ];
        "Mod+BracketRight".consume-or-expel-window-right = [ ];
        "Mod+Comma".consume-window-into-column = [ ];
        "Mod+Period".expel-window-from-column = [ ];

        "Mod+R".switch-preset-column-width = [ ];
        "Mod+Shift+R".switch-preset-window-height = [ ];
        "Mod+Ctrl+R".reset-window-height = [ ];
        "Mod+F".maximize-column = [ ];
        "Mod+Shift+F".fullscreen-window = [ ];
        "Mod+C".center-column = [ ];
        "Mod+Minus".set-column-width = "-10%";
        "Mod+Equal".set-column-width = "+10%";
        "Mod+Shift+Minus".set-window-height = "-10%";
        "Mod+Shift+Equal".set-window-height = "+10%";
        "Mod+V".toggle-window-floating = [ ];
        "Mod+Shift+V".switch-focus-between-floating-and-tiling = [ ];
        "Mod+W".toggle-column-tabbed-display = [ ];

        "Mod+Shift+E".quit = [ ];

        "XF86AudioMute" = {
          _props = {
            allow-when-locked = true;
            repeat = false;
          };
          spawn = [
            "noctalia"
            "msg"
            "volume-mute"
          ];
        };
        "XF86AudioLowerVolume" = {
          _props.allow-when-locked = true;
          spawn = [
            "noctalia"
            "msg"
            "volume-down"
          ];
        };
        "XF86AudioRaiseVolume" = {
          _props.allow-when-locked = true;
          spawn = [
            "noctalia"
            "msg"
            "volume-up"
          ];
        };
        "XF86MonBrightnessDown" = {
          _props.allow-when-locked = true;
          spawn = [
            "noctalia"
            "msg"
            "brightness-down"
          ];
        };
        "XF86MonBrightnessUp" = {
          _props.allow-when-locked = true;
          spawn = [
            "noctalia"
            "msg"
            "brightness-up"
          ];
        };
        "XF86Launch5" = {
          _props = {
            allow-when-locked = true;
            repeat = false;
          };
          spawn = [
            "noctalia"
            "msg"
            "power-cycle"
          ];
        };
        "XF86TouchpadToggle" = {
          _props.repeat = false;
          toggle-touchpad = [ ];
        };
      };
    };
    extraConfig = ''
      include optional=true "${config.xdg.configHome}/niri/noctalia.kdl"
    '';
  };

  programs.noctalia = {
    enable = true;
    settings = {
      hot_corners = {
        enabled = true;
        delay_ms = 250;
        top_left = {
          action = "command";
          command = "${config.wayland.windowManager.niri.package}/bin/niri msg action toggle-overview";
        };
      };
      backdrop = {
        enabled = true;
        blur_intensity = 0.8;
        tint_intensity = 0.5;
      };
      shell = {
        font_family = "Sarasa Gothic SC";
        polkit_agent = true;
        launch_apps_as_systemd_services = true;
      };
      theme.templates = {
        enable_builtin_templates = true;
        builtin_ids = [
          "niri"
          "ghostty"
          "gtk3"
          "gtk4"
        ];
      };
      widget.launcher = {
        custom_image = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake-white.svg";
        custom_image_colorize = false;
      };
    };
  };
}
