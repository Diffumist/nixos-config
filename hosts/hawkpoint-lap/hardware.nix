{
  config,
  pkgs,
  ...
}:
{
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  boot.extraModulePackages = [
    (pkgs.uniwill-laptop-wujie14x.override {
      inherit (config.boot) kernelPackages;
    })
  ];

  hardware = {
    bluetooth.enable = true;
    amdgpu.initrd.enable = true;
    graphics = {
      enable = true;
      enable32Bit = true;
    };
  };

  services = {
    gvfs.enable = true;
    upower.enable = true;
    fstrim = {
      enable = true;
      interval = "Sun";
    };
    gaze = {
      enable = true;
      gui.enable = false;
      mutableConfig = false;
      settings = {
        cameras = {
          rgb = "usb:04f2:b7dd";
          ir = "usb:04f2:b7dd";
          emitter_enabled = false;
        };
        security.level = "medium";
      };
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
    pipewire.wireplumber.extraConfig."10-bluez" = {
      "monitor.bluez.properties" = {
        "bluez5.enable-sbc-xq" = true;
        "bluez5.enable-msbc" = true;
        "bluez5.enable-hw-volume" = true;
        "bluez5.roles" = [
          "hsp_hs"
          "hsp_ag"
          "hfp_hf"
          "hfp_ag"
        ];
      };
    };
  };
  services.udev.extraRules = ''
    # Disable wakeup for 2.4G mouse receiver
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="2023", ATTR{idProduct}=="f013", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
    # Set default battery charge threshold once uniwill-laptop binds on boot
    ACTION=="bind", SUBSYSTEM=="platform", DRIVER=="uniwill", RUN+="${pkgs.runtimeShell} -c 'echo 90 > /sys/class/power_supply/BAT0/charge_control_end_threshold'"
  '';

  services.udev.packages = [ pkgs.yubikey-personalization ];
  programs.yubikey-touch-detector.enable = true;
  security.pam = {
    u2f = {
      enable = true;
      settings = {
        cue = true;
        origin = "pam://hawkpoint-u2f";
        appid = "pam://hawkpoint-u2f";
      };
    };
    services = {
      login.u2f.enable = true;
      polkit-1.u2f.enable = true;
      login.gaze = {
        enable = true;
        simultaneous = false;
      };
    };
  };
}
