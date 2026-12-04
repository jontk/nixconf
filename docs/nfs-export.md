# NFS export on nixos-dev

`/data/export` (btrfs subvolume on the 4 TB NVMe) replaces the macrack1 share
`macrack1:/Users/Shared/export` that is mounted at `/mnt/export`.
Configuration: `hosts/nixos-dev/nfs-export.nix`.

- NFSv4 only, TCP 2049, exported to `192.168.1.0/24`.
- All client requests are squashed to `jontk` (uid 1000, gid 100), so the old
  uid 501 ownership does not matter.
- Clients: `jon-mbp`, `jon-mbp-work`, `homeassistant` (`ha-backups` only).
  macrack1 does not mount it.

## Cutover

1. Rebuild so the subvolume and server exist: `sudo nixos-rebuild switch --flake '.#nixos-dev'`.
   Check `btrfs subvolume show /data/export` and `systemctl status nfs-server`.
2. Stop writers (Mac apps, tools using the source tree). Home Assistant writes
   only during its nightly backup (around 04:45), so do the cutover outside 04:00–06:00
   rather than changing its schedule.
3. Final sync from the old share, fixing ownership:
   `rsync -aH --info=progress2 --chown=1000:100 /mnt/export/ /data/export/`
   The earlier mirror at `/data/mirror/export` is from 2026-11-22 and can seed
   this to make the first run quicker.
4. Point nixos-dev at the local copy: replace the `fileSystems."/mnt/export"`
   NFS entry in `hosts/nixos-dev/default.nix` with a bind mount
   (`device = "/data/export"; options = [ "bind" ];`) and rebuild.
5. Mount on the Macs (see [Macs](#macs) below).
6. Re-point Home Assistant's backups (see [Home Assistant](#home-assistant) below).
7. Keep the old macrack1 folder read-only for a while as a fallback.

## Macs

The share is automounted at `/Users/Shared/export`, and `/mnt/export` links to it
so paths match nixos-dev. When working over ssh, first enable System Settings →
General → Sharing → Remote Login → "Allow full disk access for remote users";
without it, ssh sessions get `Operation not permitted` on the share (and on
`/etc/auto_master`). It gives ssh logins access to all files.

```sh
# autofs mount
echo '/- auto_nfs -nobrowse,nosuid' | sudo tee -a /etc/auto_master
echo '/System/Volumes/Data/Users/Shared/export -fstype=nfs,vers=4,resvport,rw nixos-dev.ar.jontk.com:/data/export' | sudo tee -a /etc/auto_nfs
sudo automount -cv

# /mnt/export (check /etc/synthetic.conf has no `mnt` line and ends with a newline;
# the separator must be a tab)
sudo mkdir -p /Users/Shared/mnt
sudo ln -s /Users/Shared/export /Users/Shared/mnt/export
printf 'mnt\tSystem/Volumes/Data/Users/Shared/mnt\n' | sudo tee -a /etc/synthetic.conf
sudo /System/Library/Filesystems/apfs.fs/Contents/Resources/apfs.util -t   # applies without a reboot

ls /mnt/export/jontk/src
```

macOS upgrades can reset `/etc/auto_master`; check it after one.

## Home Assistant

Home Assistant has a Supervisor network mount `macrack1`
(`macrack1.ar.jontk.com:/Users/Shared/export/ha-backups`, usage: backup). It is the
default backup location and one of the two backup targets, as `hassio.macrack1`; the other is
`hassio.local`. The backups are already in `ha-backups` on the share, so step 3
copies them across and Home Assistant finds them on the new mount. They stay
encrypted with the same key.

Add a new mount rather than editing the old one, because the mount name becomes
the backup target ID:

1. Check `/data/export/ha-backups` exists and contains the `.tar` files from step 3.
2. Settings → System → Storage → Add network storage:
   name `nixos_dev`, usage Backup, protocol NFS, server `nixos-dev.ar.jontk.com`,
   remote share `/data/export/ha-backups`. It should show as connected.
   NFSv4 is negotiated automatically. The export has no `fsid=0`, so the full path is used.
3. Settings → System → Backups → Backup settings → Locations: enable `nixos_dev`,
   disable `macrack1`. Keep "This system" (local) enabled. Make `nixos_dev` the
   default backup location under Storage.
4. Run a backup now (Backups → Backup now → Automatic backup settings) and check it
   appears in `/data/export/ha-backups` owned by `jontk`. All squashing maps
   Home Assistant's root user to uid 1000, which is expected.
5. Remove the `macrack1` mount once the next nightly backup has succeeded.
   `home-assistant/scripts/health.py` in the homelab repo fails if the last backup is
   over 36 hours old, and the `alert_backup` automation sends a notification if a backup fails.

## Notes

- `backup.nix` on `feat/nixos-dev-tailscale` backs up `/mnt/export`; after the
  cutover it will read the local copy, so it keeps working.
- `/data` is declared here and on `feat/nixos-dev-tailscale` with the same values;
  remove one copy when the branches are merged.
