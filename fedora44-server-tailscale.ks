# Fedora 44 Server + Tailscale kickstart
#
# Before using, replace:
#   - CHANGEME_PASSWORD_HASH  (generate with: openssl passwd -6)
#   - CHANGEME_SSH_KEY        (your public key, or delete the sshkey line)
#   - TS_AUTHKEY              (optional; Tailscale auth key from the admin console)
#
# Cockpit is enabled by default: https://<host>:9090 (log in as admin).
#
# WARNING: this kickstart wipes ALL disks it can see (clearpart --all).

#version=DEVEL

# --- Installation source --------------------------------------------------
url --mirrorlist="https://mirrors.fedoraproject.org/mirrorlist?repo=fedora-44&arch=$basearch"
repo --name=updates --mirrorlist="https://mirrors.fedoraproject.org/mirrorlist?repo=updates-released-f44&arch=$basearch"
repo --name=tailscale-stable --baseurl="https://pkgs.tailscale.com/stable/fedora/$basearch"

text
reboot --eject
eula --agreed

# --- Localization ---------------------------------------------------------
lang en_US.UTF-8
keyboard --vckeymap=us --xlayouts='us'
timezone America/New_York --utc
timesource --ntp-server=2.fedora.pool.ntp.org

# --- Network --------------------------------------------------------------
network --bootproto=dhcp --device=link --activate --onboot=on --hostname=fedora-server

# --- Disk -----------------------------------------------------------------
zerombr
clearpart --all --initlabel --disklabel=gpt
autopart --type=lvm
bootloader --timeout=5

# --- Security -------------------------------------------------------------
firewall --enabled --service=ssh,cockpit
selinux --enforcing

# --- Users ----------------------------------------------------------------
rootpw --lock
user --name=sysadm --groups=wheel --iscrypted --password='$6$vCGC2ZMAwiwYUV3w$AwmYXrDq8YpM6.DqOqBNrXL0.iNk3tZIUN.9QIQllGxuud3Fyaf6nE2XF1ctZZktoVx74VTOR3bVX.3WFBL2t0'

# --- Services -------------------------------------------------------------
services --enabled=sshd,cockpit.socket,tailscaled

firstboot --disable

# --- Packages -------------------------------------------------------------
%packages
@^server-product-environment
cockpit
tailscale
%end

# --- Post-install ---------------------------------------------------------
%post --log=/root/ks-post.log
set -euxo pipefail

# Install Tailscale's repo file + signing key so future `dnf upgrade` keeps it updated
curl -fsSL https://pkgs.tailscale.com/stable/fedora/tailscale.repo \
  -o /etc/yum.repos.d/tailscale.repo
rpm --import https://pkgs.tailscale.com/stable/fedora/repo.gpg

# Allow Tailscale's WireGuard port through firewalld for direct connections
firewall-offline-cmd --add-port=41641/udp

# Optional: join the tailnet automatically on first boot.
# tailscaled isn't running inside the installer chroot, so this runs as a
# one-shot unit on first boot. Leave TS_AUTHKEY empty to join manually later
# with `sudo tailscale up`.
TS_AUTHKEY="tskey-auth-kq8rCYUZHb11CNTRL-Rps2DBuxB6CmkZnt8hE5BCgBsa7eudpS"

if [ -n "$TS_AUTHKEY" ]; then
  install -m 0600 /dev/null /etc/tailscale-authkey
  printf '%s' "$TS_AUTHKEY" > /etc/tailscale-authkey

  cat > /etc/systemd/system/tailscale-firstboot.service <<'EOF'
[Unit]
Description=Join Tailscale tailnet on first boot
After=network-online.target tailscaled.service
Wants=network-online.target
Requires=tailscaled.service
ConditionPathExists=/etc/tailscale-authkey

[Service]
Type=oneshot
ExecStart=/bin/sh -c '/usr/bin/tailscale up --ssh --authkey="$(cat /etc/tailscale-authkey)"'
ExecStartPost=/usr/bin/rm -f /etc/tailscale-authkey
ExecStartPost=/usr/bin/systemctl disable tailscale-firstboot.service

[Install]
WantedBy=multi-user.target
EOF

  systemctl enable tailscale-firstboot.service
fi
%end
