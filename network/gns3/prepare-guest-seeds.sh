#!/bin/sh
set -eu

images="$HOME/GNS3/images/QEMU"
key="$HOME/.ssh/lab2-guest-ed25519"
umask 077
mkdir -p "$HOME/.ssh" "$images"
if [ ! -f "$key" ]; then
    ssh-keygen -q -t ed25519 -N '' -C lab2-guest -f "$key"
fi
public_key="$(cat "$key.pub")"

work="$(mktemp -d)"
trap 'rm -f "$work/meta-data" "$work/user-data" "$work/network-config" "$work/seed.img"; rmdir "$work"' EXIT

make_seed() {
    guest="$1" mac="$2" address="$3" gateway="$4"
    target="$images/lab2-$guest-seed.img"
    [ ! -e "$target" ] || return 0
    cat > "$work/meta-data" <<EOF
instance-id: private-lab-$guest
local-hostname: $guest
EOF
    cat > "$work/user-data" <<EOF
#cloud-config
ssh_pwauth: false
ssh_authorized_keys:
  - $public_key
EOF
    cat > "$work/network-config" <<EOF
version: 2
ethernets:
  lab0:
    match:
      macaddress: "$mac"
    set-name: lab0
    dhcp4: false
    addresses: [$address/24]
    routes:
      - to: default
        via: $gateway
EOF
    truncate -s 2M "$work/seed.img"
    mkfs.vfat -n CIDATA "$work/seed.img" >/dev/null
    mcopy -i "$work/seed.img" "$work/meta-data" "$work/user-data" "$work/network-config" ::
    mv "$work/seed.img" "$target"
}

make_seed k3s-01 02:77:20:00:00:10 10.77.20.10 10.77.20.1
make_seed db-01 02:77:30:00:00:10 10.77.30.10 10.77.30.1
