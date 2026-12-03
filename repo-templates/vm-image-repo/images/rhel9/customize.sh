#!/bin/bash
# Runs INSIDE the image via `virt-customize --run`. Produces the golden RHEL 9 image.
# Package installs need a reachable repo: point /etc/yum.repos.d at your internal mirror/Satellite,
# or register with subscription-manager using an activation key passed in securely.
set -euxo pipefail

dnf -y install qemu-guest-agent cloud-init chrony firewalld audit
systemctl enable qemu-guest-agent cloud-init chronyd firewalld auditd

# Baseline hardening that must be present before first boot (AAP finishes the rest)
cat > /etc/ssh/sshd_config.d/40-golden.conf <<'CFG'
PermitRootLogin no
PasswordAuthentication no
CFG
chmod 600 /etc/ssh/sshd_config.d/40-golden.conf

# Version stamp so AAP / compliance checks know which golden image a VM came from
echo "GOLDEN_IMAGE_BUILD=$(date -u +%Y%m%dT%H%M%SZ)" > /etc/golden-image-release

# Generalize: every VM must get a unique identity on first boot
dnf clean all
truncate -s 0 /etc/machine-id
rm -f /etc/ssh/ssh_host_* /var/lib/systemd/random-seed
cloud-init clean --logs || true
