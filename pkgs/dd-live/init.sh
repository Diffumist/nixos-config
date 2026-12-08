#!/bin/sh
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mkdir -p /dev/pts /run /tmp /var/run /etc/dropbear
mount -t devpts devpts /dev/pts

# Load hardware modules detected by modalias (two passes for bus -> device)
load_modaliases() {
  for f in $(find /sys/devices -name modalias 2>/dev/null); do
    alias=$(cat "$f" 2>/dev/null) || continue
    [ -n "$alias" ] && modprobe -q "$alias" 2>/dev/null || true
  done
}
load_modaliases
load_modaliases

# Ensure common virtio/block/net modules are loaded even if modalias missed
for mod in virtio_pci virtio_mmio virtio_blk virtio_scsi virtio_net \
           sd_mod ahci ata_piix nvme xen_blkfront xen_netfront \
           vmw_pvscsi vmxnet3 hv_storvsc hv_netvsc e1000 e1000e af_packet \
           crc32c_generic crc32c_intel; do
  modprobe -q "$mod" 2>/dev/null || true
done

ip link set lo up

# Configure networking from captured overlay script, or fallback to DHCP
if [ -x /live/net.sh ]; then
  /live/net.sh || true
elif [ -f /live/net.sh ]; then
  sh /live/net.sh || true
else
  for iface in /sys/class/net/*; do
    dev=$(basename "$iface")
    [ "$dev" = "lo" ] && continue
    ip link set "$dev" up || true
    udhcpc -i "$dev" -n -q -t 5 -s /bin/udhcpc-script || true
  done
fi

# Prepare SSH authorized_keys and host key
mkdir -p /root/.ssh
chown -R 0:0 /root
chmod 700 /root /root/.ssh
[ -f /root/.ssh/authorized_keys ] && chmod 600 /root/.ssh/authorized_keys

if [ ! -f /etc/dropbear/dropbear_ed25519_host_key ]; then
  dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >/dev/null
fi

echo "dd-live: ready (starting dropbear on port 22)"
dropbear -E -s -g -p 22

# Keep PID 1 alive and provide console shell if attached
while true; do
  if [ -c /dev/console ]; then
    setsid cttyhack /bin/sh </dev/console >/dev/console 2>&1 || sleep 5
  else
    sleep 60
  fi
done
