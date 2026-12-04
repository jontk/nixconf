{ config, lib, pkgs, ... }:

# NFS export of /data/export (btrfs subvolume on the 4 TB NVMe), replacing the
# macrack1 share currently mounted at /mnt/export. Cutover steps: docs/nfs-export.md
#
# Clients: jon-mbp, jon-mbp-work, and homeassistant (ha-backups). All requests are
# squashed to jontk (uid 1000), so the uid 501 ownership from the Mac does not matter.
{
  # /data is currently only mounted by hand; declare it so it survives a reboot.
  # Same values as the declaration on feat/nixos-dev-tailscale (dedupe when merging).
  fileSystems."/data" = {
    device = "/dev/disk/by-label/data";
    fsType = "btrfs";
    options = [ "compress=zstd" "noatime" "nofail" ];
  };

  # Create the subvolume only when /data is really mounted, so a failed mount
  # can never make us export a directory on the root filesystem.
  systemd.services.export-subvolume = {
    description = "Create /data/export btrfs subvolume";
    unitConfig.RequiresMountsFor = "/data";
    wantedBy = [ "multi-user.target" ];
    before = [ "nfs-server.service" ];
    path = [ pkgs.btrfs-progs pkgs.coreutils ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      if [ ! -e /data/export ]; then
        btrfs subvolume create /data/export
        chown jontk:users /data/export
        chmod 0775 /data/export
      fi
    '';
  };

  services.nfs.server = {
    enable = true;
    exports = ''
      /data/export 192.168.1.0/24(rw,sync,no_subtree_check,insecure,all_squash,anonuid=1000,anongid=100)
    '';
  };

  # NFSv4 only: a single TCP port, no rpcbind/mountd/lockd ports to open.
  services.nfs.settings.nfsd = {
    vers3 = false;
    vers4 = true;
  };

  systemd.services.nfs-server = {
    requires = [ "export-subvolume.service" ];
    after = [ "export-subvolume.service" ];
    unitConfig.RequiresMountsFor = "/data";
  };

  networking.firewall.allowedTCPPorts = [ 2049 ];
}
