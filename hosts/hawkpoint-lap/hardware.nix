{
  config,
  pkgs,
  ...
}:
{
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  boot.extraModulePackages = [ config.boot.kernelPackages.acpi_call ];
  boot.kernelModules = [ "acpi_call" ];
  environment.systemPackages = [ pkgs.wujie14x-cc ];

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
  # Wake
  services.udev.extraRules = ''
    # Disable wakeup for 2.4G mouse receiver
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="2023", ATTR{idProduct}=="f013", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
  '';

  # yubikey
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
