{ config, pkgs, ... }:
{
  # XDG dir
  # nix run github:b3nj5m1n/xdg-ninja
  xdg = {
    enable = true;
    userDirs = {
      desktop = "$HOME/Desktop";
      download = "$HOME/Downloads";
      pictures = "$HOME/Pictures";
      documents = "$HOME/Documents";
      music = "$HOME/Music";
      videos = "$HOME/Video";
      publicShare = "$HOME";
      templates = "$HOME";
    };
    mimeApps = {
      enable = true;
      defaultApplications = {
        "x-scheme-handler/http" = "chromium-browser.desktop";
        "x-scheme-handler/https" = "chromium-browser.desktop";
        "application/pdf" = "chromium-browser.desktop";
        "inode/directory" = "dev.noctalia.luciole.desktop";
      };
    };
    autostart.readOnly = true;
    configFile = {
      "npm/npmrc".text = ''
        prefix=${config.xdg.dataHome}/npm
        cache=${config.xdg.cacheHome}/npm
        init-module=${config.xdg.cacheHome}/npm/config/npm-init.js
        logs-dir=${config.xdg.stateHome}/npm/logs
      '';
    };
    dataFile = {
      "fcitx5/rime/default.custom.yaml".text = ''
        patch:
          __include: rime_ice_suggestion:/
          schema_list:
            - schema: rime_ice
          rime_ice.dict/import_tables/+:
            - zhwiki.dict
            - moegirl.dict
      '';
    };
  };
  gtk = {
    enable = true;
    font = {
      name = "Sarasa Gothic SC";
      size = 12;
    };
    iconTheme.name = "Papirus";
    theme = {
      package = pkgs.gnome-themes-extra;
      name = "Adwaita";
    };
    gtk2.configLocation = "${config.xdg.configHome}/gtk-2.0/gtkrc";
    gtk3 = {
      theme = {
        package = pkgs.adw-gtk3;
        name = "adw-gtk3";
      };
      bookmarks = [
        "file://${config.home.homeDirectory}/Projects"
        "file://${config.home.homeDirectory}/Downloads"
        "file://${config.home.homeDirectory}/Documents"
        "file://${config.home.homeDirectory}/Pictures"
        "file://${config.home.homeDirectory}/Music"
        "file://${config.home.homeDirectory}/Videos"
      ];
      extraConfig = {
        gtk-decoration-layout = ":none";
        gtk-application-prefer-dark-theme = 1;
      };
      extraCss = ''
        @import url("noctalia.css");
      '';
    };
    gtk4 = {
      theme = config.gtk.theme;
      extraConfig = {
        gtk-decoration-layout = ":none";
        gtk-application-prefer-dark-theme = 1;
      };
      extraCss = ''
        @import url("noctalia.css");
      '';
    };
  };
  qt = {
    enable = true;
    platformTheme.name = "gtk3";
  };
  home.sessionVariables = {
    EDITOR = "micro";
    VISUAL = "micro";
    TERMINAL = "ghostty";
    DO_NOT_TRACK = 1;
    # binary
    PATH = "${config.home.homeDirectory}/.local/bin\${PATH:+:}$PATH";
    # cache
    __GL_SHADER_DISK_CACHE_PATH = "${config.xdg.cacheHome}/nv";
    CUDA_CACHE_PATH = "${config.xdg.cacheHome}/nv";
    NPM_CONFIG_CACHE = "${config.xdg.cacheHome}/npm";
    # config
    _JAVA_OPTIONS = "-Djava.util.prefs.userRoot=${config.xdg.configHome}/java";
    NPM_CONFIG_INIT_MODULE = "${config.xdg.configHome}/npm/config/npm-init.js";
    NPM_CONFIG_USERCONFIG = "${config.xdg.configHome}/npm/npmrc";
    PI_CODING_AGENT_DIR = "${config.xdg.configHome}/pi/agent";
    CLAUDE_CONFIG_DIR = "${config.xdg.configHome}/claude";
    # data
    ANDROID_USER_HOME = "${config.xdg.dataHome}/android";
    FFMPEG_DATADIR = "${config.xdg.dataHome}/ffmpeg";
    WINEPREFIX = "${config.xdg.dataHome}/wineprefixes/default";
    GRADLE_USER_HOME = "${config.xdg.dataHome}/gradle";
    CARGO_HOME = "${config.xdg.dataHome}/cargo";
    RUSTUP_HOME = "${config.xdg.dataHome}/rustup";
    CODEX_HOME = "${config.xdg.dataHome}/codex";
    MAYOI_DATA_DIR = "${config.xdg.dataHome}/mayoi";
    PASEO_HOME = "${config.xdg.dataHome}/paseo";
    XCURSOR_PATH = "/usr/share/icons:${config.xdg.dataHome}/icons";
    # state
    HISTFILE = "${config.xdg.stateHome}/bash/history";
    LESSHISTFILE = "${config.xdg.stateHome}/less/history";
    SQLITE_HISTORY = "${config.xdg.stateHome}/sqlite/history";
    NODE_REPL_HISTORY = "${config.xdg.stateHome}/node/history";
    NPM_CONFIG_TMP = "${config.xdg.stateHome}/npm";
  };
  xresources.path = "${config.xdg.dataHome}/Xresources";
}
