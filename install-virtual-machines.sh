#!/usr/bin/bash
#
# Script: install-virtual-machines.sh
# Description: Installs and configures virtualization tools such as QEMU,
# libvirt, and VirtualBox on a Linux system.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

# BEGIN QEMU and libvirt installation section
# Install the QEMU/KVM hypervisor, libvirt daemon and clients (virsh),
# bridge-utils, virt-install (virt-install, virt-clone), virt-manager,
# GNOME Boxes, virt-top, and qemu-utils (qemu-img).
sudo apt install -y qemu-system-x86 qemu-utils libvirt-daemon-system libvirt-clients bridge-utils virt-install virt-manager gnome-boxes virt-top

# Start the libvirt daemon
sudo systemctl start libvirtd

# Enable the libvirt daemon to start automatically at system boot
sudo systemctl enable libvirtd
# END QEMU and libvirt installation section

# BEGIN virtual network bridge configuration
# Define the bridge network configuration
cat <<EOF | sudo tee /etc/libvirt/qemu/networks/br0.xml
<network>
  <name>br0</name>
  <forward mode="bridge"/>
  <bridge name="br0"/>
</network>
EOF

# Start the bridge network
sudo virsh net-define /etc/libvirt/qemu/networks/br0.xml
sudo virsh net-start br0

# Enable the bridge network to start automatically at system boot
sudo virsh net-autostart br0

# Configure VMs to use the bridge network
for vm in $(sudo virsh list --all | awk 'NR > 2 {print $2}'); do
  sudo virsh attach-interface --domain "$vm" --type bridge --source br0 --model virtio --config
  # `virsh start` errors on an already-running VM; that's not a failure worth aborting for.
  sudo virsh start "$vm" || echo "Note: $vm may already be running."
done
# END virtual network bridge configuration

# Install VirtualBox (includes VBoxHeadless), its Qt manager, kernel
# modules, extension pack, and the guest additions ISO
sudo apt install -y virtualbox virtualbox-qt virtualbox-dkms virtualbox-ext-pack virtualbox-guest-additions-iso

# Passwordless sudo for vboxmanage is opt-in -- see install-vboxmanage-nopasswd.sh
# (packages.conf OPTIONAL_MODULES: --with-vboxmanage-nopasswd), not granted here.

# Restart libvirt for changes to take effect
sudo systemctl restart libvirtd

