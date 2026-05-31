# Chromebook (Crostini) — one-time setup

Goal: mount the Unraid `documents` share inside the Linux container, install
OpenTTD + rsync, then run `deploy-and-launch.sh` like the Windows `.bat`.

All commands run in the Crostini **Terminal** (ChromeOS → Terminal app → Linux).

## 1. Install OpenTTD + tools

```bash
sudo apt update
sudo apt install -y openttd rsync cifs-utils
```

(If you prefer the newest OpenTTD, use the Flatpak instead — but then the
content dir differs; see note at the bottom.)

## 2. Store the Unraid credentials (once)

```bash
mkdir -p ~/.config/unraid
cat > ~/.config/unraid/creds <<'EOF'
username=YOUR_UNRAID_USER
password=YOUR_UNRAID_PASSWORD
EOF
chmod 600 ~/.config/unraid/creds
```

Replace with your Unraid SMB login. (`chmod 600` keeps it private.)

## 3. Create the mount point

```bash
sudo mkdir -p /mnt/unraid-documents
```

## 4. Mount automatically on boot (fstab)

```bash
echo '//192.168.178.101/documents /mnt/unraid-documents cifs credentials=/home/'"$USER"'/.config/unraid/creds,uid='"$(id -u)"',gid='"$(id -g)"',iocharset=utf8,vers=3.0,nofail,_netdev 0 0' | sudo tee -a /etc/fstab
sudo mount -a
```

Check it worked:

```bash
ls /mnt/unraid-documents/code/openttd-battle
```

You should see `mod/`, `ai/`, etc. If you get a permission/version error, try
`vers=2.1` or `vers=1.0` in the fstab line.

> Crostini note: the container is rebuilt rarely but not never. If the mount
> ever disappears after a ChromeOS update, just re-run steps 3–4.

## 5. Run it

```bash
cd /mnt/unraid-documents/code/openttd-battle/scripts/linux
chmod +x deploy-and-launch.sh      # first time only
./deploy-and-launch.sh
```

This syncs changed files and launches OpenTTD. `--no-launch` to sync only.

Tip: make a shortcut so you don't type the path each time:

```bash
ln -s /mnt/unraid-documents/code/openttd-battle/scripts/linux/deploy-and-launch.sh ~/test-ottd
# then just:  ~/test-ottd
```

## Flatpak OpenTTD instead of apt?

Flatpak sandboxes its files. The content dir becomes
`~/.var/app/org.openttd.OpenTTD/.local/share/openttd`. If you go that route,
edit `USER_DIR` at the top of `deploy-and-launch.sh` to point there, and
launch with `OTTD_BIN="flatpak run org.openttd.OpenTTD"`.
