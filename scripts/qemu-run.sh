#!/usr/bin/env bash
# Boot the image built by scripts/qemu-image.sh.
#
# Ports forwarded to the guest:
#   4433/udp  QUIC / WebTransport (the media path)
#   4433/tcp  HTTP/3 over TCP fallback
#   8080/tcp  guest HTTP serves nothing by default; kept for experiments
#
# The guest reaches the *host* at 10.0.2.2 (slirp), which is how files are
# deployed: run `python3 -m http.server 8000` on the host and `curl` from QNX.
# There is no working sshd in the generated image (/usr is read-only and
# sshd-auth is missing), so nothing is forwarded for ssh.
#
# Stop the VM with Ctrl-A then X. Detach from tmux with Ctrl-B then D.
set -euo pipefail

cd "$(dirname "$0")/.."
VM_DIR="${VM_DIR:-$PWD/.qnx-vm}"
MEM="${MEM:-1G}"
SMP="${SMP:-2}"

DISK="$VM_DIR/output/disk-qemu.vmdk"
KERNEL="$VM_DIR/output/ifs.bin"

[ -f "$KERNEL" ] || { echo "no kernel at $KERNEL — run scripts/qemu-image.sh" >&2; exit 1; }
[ -f "$DISK" ]   || { echo "no disk at $DISK — run scripts/qemu-image.sh" >&2; exit 1; }

# A stale lock from a killed QEMU blocks the next boot.
rm -f "$VM_DIR"/output/*.lock "$VM_DIR"/output/*.lck "$VM_DIR"/output/qemu.pid 2>/dev/null || true

echo "==> booting QNX (4433/udp forwarded; host reachable at 10.0.2.2)"
echo "    Ctrl-A X to quit, Ctrl-B D to detach"

exec qemu-system-x86_64 \
    -smp "$SMP" -cpu max -m "$MEM" \
    -rtc base=utc,clock=host,driftfix=slew \
    -drive file="$DISK",if=ide,id=drv0 \
    -netdev "user,id=net0,hostfwd=tcp::4433-:4433,hostfwd=udp::4433-:4433,hostfwd=tcp::8080-:8080" \
    -device virtio-net-pci,netdev=net0,mac=52:54:00:26:ea:44 \
    -kernel "$KERNEL" \
    -object rng-random,filename=/dev/urandom,id=rng0 \
    -device virtio-rng-pci,rng=rng0 \
    -nographic
