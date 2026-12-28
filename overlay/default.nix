final: prev:
let
  inherit (prev) lib;
  localPackages = import ../pkgs { inherit lib; };
  importedPkgs = localPackages.fromPkgs final;
in
importedPkgs
// {
  microfetch = prev.microfetch.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or [ ]) ++ [ ./microfetch/storage.patch ];
  });
  # Rust 1.100 infers ! for the unused SetSelection reply in ashpd 0.8.1.
  fragments = prev.fragments.overrideAttrs (oldAttrs: {
    postPatch =
      (oldAttrs.postPatch or "")
      + lib.optionalString (oldAttrs.version == "3.0.1") ''
        substituteInPlace "$cargoDepsCopy"/source-registry-*/ashpd-0.8.1/src/desktop/clipboard.rs \
          --replace-fail 'self.0.call("SetSelection"' 'self.0.call::<()>("SetSelection"'
      '';
  });
  # PyOTP rejects the short OTP secret in both PyKeePass test databases.
  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (_: pyPrev: {
      pykeepass = pyPrev.pykeepass.overridePythonAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + lib.optionalString (old.version == "4.2.0") ''
            substituteInPlace tests/tests.py --replace-fail \
              'pyotp.parse_uri(results[0].otp)' \
              'pyotp.parse_uri(results[0].otp.replace("OTPSECRETT", "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"))'
          '';
      });
    })
  ];
  # nixpkgs gives the bundled steamfiles module RimSort's version.
  rimsort = prev.rimsort.overrideAttrs (oldAttrs: {
    buildInputs = map (
      dep:
      if lib.getName dep == "steamfiles" && dep.version == "1.17.4" then
        dep.overridePythonAttrs { version = "0.1.4"; }
      else
        dep
    ) oldAttrs.buildInputs;
  });
  wemeet = prev.wemeet.overrideAttrs (oldAttrs: {
    postInstall = (oldAttrs.postInstall or "") + ''
      substituteInPlace $out/share/applications/wemeetapp.desktop \
        --replace-fail "Exec=wemeet" "Exec=wemeet-xwayland"
    '';
  });
  # Decouple SPICE/GTK GL presentation from virtio-gpu renderer blocking (Venera).
  qemu_kvm = prev.qemu_kvm.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or [ ]) ++ [
      (prev.fetchpatch2 {
        url = "https://github.com/arehnman/yttrium-qemu/commit/cf3bba5c26df3ad912c29b71dd0bf5d3f6d6b652.patch";
        hash = "sha256-WyQgiTz6YRSZWA7naAI54A6xQG0CH3I/8ac/hdztmhk=";
      })
    ];
  });
  android-tools = final.symlinkJoin {
    name = "android-tools-${prev.android-tools.version}";
    paths = [ prev.android-tools ];
    nativeBuildInputs = [ final.makeWrapper ];
    postBuild = ''
      rm "$out/bin/adb"
      makeWrapper "${prev.android-tools}/bin/adb" "$out/bin/adb" \
        --run 'export HOME="''${ANDROID_USER_HOME:-''${XDG_DATA_HOME:-$HOME/.local/share}/android}"; ${final.coreutils}/bin/mkdir -p "$HOME"'
    '';
    inherit (prev.android-tools) meta;
  };
  adwsteamgtk = final.symlinkJoin {
    name = "adwsteamgtk-${prev.adwsteamgtk.version}";
    paths = [ prev.adwsteamgtk ];
    nativeBuildInputs = [ final.makeWrapper ];
    postBuild = ''
      rm "$out/bin/adwaita-steam-gtk"
      makeWrapper "${prev.adwsteamgtk}/bin/adwaita-steam-gtk" "$out/bin/adwaita-steam-gtk" \
        --run 'export XDG_CACHE_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}" XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}" XDG_DATA_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}" XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}"; export HOME="$XDG_DATA_HOME/steam_home"'
    '';
    inherit (prev.adwsteamgtk) meta;
  };
}
