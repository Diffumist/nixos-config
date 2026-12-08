{
  cpio,
  linuxPackages,
  makeModulesClosure,
  pkgsStatic,
  runCommand,
  zstd,
}:
let
  kernel = linuxPackages.kernel;

  modulesClosure = makeModulesClosure {
    kernel = kernel.modules;
    firmware = kernel.modules;
    rootModules = [
      # Storage
      "virtio_pci"
      "virtio_mmio"
      "virtio_blk"
      "virtio_scsi"
      "ahci"
      "ata_piix"
      "sd_mod"
      "sr_mod"
      "nvme"
      "xen_blkfront"
      "vmw_pvscsi"
      "hv_storvsc"
      "mptspi"
      # Network
      "virtio_net"
      "e1000"
      "e1000e"
      "igb"
      "ixgbe"
      "r8169"
      "tg3"
      "8139cp"
      "8139too"
      "vmxnet3"
      "xen_netfront"
      "hv_netvsc"
      "af_packet"
      # Filesystem (for injecting secretspec bootstrap into @persist after dd)
      "btrfs"
      "crc32c_generic"
      "crc32c_intel"
      "crc32c_cryptoapi"
      "xxhash_generic"
    ];
    allowMissing = true;
  };
in
runCommand "dd-live"
  {
    nativeBuildInputs = [
      cpio
      zstd
    ];
  }
  ''
    root="$TMPDIR/initrd-root"
    mkdir -p "$root"/{bin,sbin,etc,proc,sys,dev,run,tmp,root/.ssh,lib/modules,live}

    cp ${pkgsStatic.busybox}/bin/busybox "$root/bin/busybox"
    chmod 0755 "$root/bin/busybox"
    for applet in sh ash mount umount mkdir chmod chown rm cp mv ln ls cat echo \
                  find grep awk sed cut tr sort uniq head tail wc sleep sync \
                  dd reboot poweroff modprobe insmod rmmod lsmod udhcpc blockdev \
                  setsid cttyhack basename dirname mdev ps free df uname; do
      ln -s busybox "$root/bin/$applet"
    done
    ln -s ../bin/busybox "$root/sbin/modprobe"

    cp ${pkgsStatic.dropbear}/bin/dropbear "$root/bin/dropbear"
    cp ${pkgsStatic.dropbear}/bin/dropbearkey "$root/bin/dropbearkey"
    cp ${pkgsStatic.zstd.bin}/bin/zstd "$root/bin/zstd"
    cp ${pkgsStatic.iproute2}/bin/ip "$root/sbin/ip"
    chmod 0755 "$root/bin/dropbear" "$root/bin/dropbearkey" "$root/bin/zstd" "$root/sbin/ip"

    # Minimal udhcpc script for DHCP fallback (e.g. QEMU testing)
    cat > "$root/bin/udhcpc-script" <<'EOF'
    #!/bin/sh
    case "$1" in
      deconfig)
        ip addr flush dev "$interface"
        ip link set "$interface" up
        ;;
      bound|renew)
        ip addr flush dev "$interface"
        ip addr add "$ip/$mask" dev "$interface"
        if [ -n "''${router:-}" ]; then
          for gw in $router; do
            ip route replace default via "$gw" dev "$interface" onlink
          done
        fi
        ;;
    esac
    EOF
    chmod 0755 "$root/bin/udhcpc-script"

    # Minimal /etc files required by dropbear & root login
    cat > "$root/etc/passwd" <<'EOF'
    root:x:0:0:root:/root:/bin/sh
    EOF
    cat > "$root/etc/group" <<'EOF'
    root:x:0:
    EOF
    cat > "$root/etc/shells" <<'EOF'
    /bin/sh
    EOF

    if [ -d "${modulesClosure}/lib/modules" ]; then
      cp -r ${modulesClosure}/lib/modules/. "$root/lib/modules/"
    fi
    cp ${./init.sh} "$root/init"
    chmod 0755 "$root/init"

    mkdir -p "$out"
    cp "${kernel}/bzImage" "$out/bzImage"
    cp "${pkgsStatic.kexec-tools}/bin/kexec" "$out/kexec"
    chmod 0755 "$out/kexec"
    (
      cd "$root"
      find . | sort | cpio -o -H newc --quiet
    ) | zstd -19 -T0 -o "$out/initrd.cpio.zst"
  ''
