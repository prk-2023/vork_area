# Building a Virtual RDMA Test Lab on Linux

A hands-on tutorial for building a two-node RDMA test lab on a single PC **without an RDMA-capable NIC**. You will use the mainline Linux software RDMA drivers, run real verbs and RDMA CM traffic over an isolated virtual network, and verify it with `rping`, `perftest`, and packet capture.

- **Audience:** Linux developers, systems engineers, and students who need a functional RDMA environment.
- **Time:** About 30–45 minutes once the guest images are available.
- **Primary path:** Two small KVM/QEMU virtual machines using Soft-RoCE.
- **Optional paths:** Soft-iWARP (SIW) and a lighter network-namespace setup.

> **Scope note:** This lab is for functional, control-plane, and wire-protocol testing. It does not reproduce hardware RDMA performance, offloads, or congestion-control behavior.

---

## Table of Contents

1. [Overview](#1-overview)
2. [How Software RDMA Works](#2-how-software-rdma-works)
3. [Choose a Lab Topology](#3-choose-a-lab-topology)
4. [Build the Two-VM Lab](#4-build-the-two-vm-lab)
5. [Configure Soft-RoCE](#5-configure-soft-roce)
6. [Test RDMA Traffic](#6-test-rdma-traffic)
7. [Optional Soft-iWARP with SIW](#7-optional-soft-iwarp-with-siw)
8. [Lightweight Alternative with Network Namespaces](#8-lightweight-alternative-with-network-namespaces)
9. [Troubleshooting](#9-troubleshooting)
10. [Limitations and When to Use Real Hardware](#10-limitations-and-when-to-use-real-hardware)
11. [Cleanup and Reset](#11-cleanup-and-reset)
12. [References](#12-references)

---

## 1. Overview

At the end of this tutorial you will have two Linux VMs on one PC:

```text
Node A VM                              Node B VM
+----------------------+               +----------------------+
| perftest / rping     |               | perftest / rping     |
| libibverbs/librdmacm |               | libibverbs/librdmacm |
| rdma_rxe  (UDP 4791) |               | rdma_rxe  (UDP 4791) |
| enp1s0 10.10.0.11/24 |               | enp1s0 10.10.0.12/24 |
+----------+-----------+               +-----------+----------+
           |                                       |
           +------ virbr-rdma (isolated L2) -------+
```

You will be able to:

- Create an `rxe0` Soft-RoCE device on each node.
- Select the correct RoCEv2 GID.
- Run `rping` to validate RDMA CM connection setup.
- Run `ib_write_bw`, `ib_send_bw`, `ib_read_bw`, and latency tests.
- Inspect RoCEv2 packets with `tcpdump`.
- Optionally remove `rxe0` and create an `siw0` Soft-iWARP device instead.

The lab uses these fixed addresses. Change them if they conflict with your environment:

| Node | Lab interface | Lab IPv4 address | Lab subnet |
|---|---|---|---|
| Node A | `enp1s0` | `10.10.0.11/24` | `10.10.0.0/24` |
| Node B | `enp1s0` | `10.10.0.12/24` | `10.10.0.0/24` |

> **Important:** `enp1s0` is an example interface name. Check the actual name with `ip -br link` and substitute it throughout.

---

## 2. How Software RDMA Works

RDMA lets one computer read or write another computer's memory through a queue-pair (QP) interface, usually with the network adapter handling the transfer. The core objects you will exercise are:

| Object | Purpose |
|---|---|
| **PD** (protection domain) | Isolates groups of verbs resources |
| **MR** (memory region) | Memory registered and pinned for RDMA access |
| **CQ** (completion queue) | Receives work-completion notifications |
| **QP** (queue pair) | Send and receive queues used for transfers |
| **GID** (global identifier) | IPv6-formatted address that identifies a RoCE endpoint |
| **RDMA CM** | Connection-manager layer that resolves addresses and establishes QPs |

Linux provides two software RDMA drivers that plug into the same verbs framework used by hardware:

| Driver | Transport | Network encapsulation | Kernel module | Typical port |
|---|---|---|---|---|
| **RXE** (Soft-RoCE) | RoCEv2 | RDMA over UDP/IPv4 or UDP/IPv6 | `rdma_rxe` | UDP 4791 |
| **SIW** (Soft-iWARP) | iWARP | RDMA over TCP/IP | `siw` | TCP 5445 |

The userspace side comes from `rdma-core` (`libibverbs`, `librdmacm`, provider plug-ins, and utilities). `iproute2` supplies the `rdma` command used to create and inspect software RDMA links. `perftest` supplies the common bandwidth and latency tools.

Both drivers operate on an ordinary Linux network interface. That interface can be a physical NIC, a `veth` pair, or a virtual NIC inside a VM. No RDMA hardware is involved.

> **Why two nodes?** RXE is an RDMA device layered on top of a netdev. Two separate network stacks give you clean GID tables, routing, and RDMA CM behavior. Two VMs are the most reliable way to provide those two stacks on one PC.

---

## 3. Choose a Lab Topology

| Approach | Kernel requirement | Supports | Recommendation |
|---|---|---|---|
| **Two KVM/QEMU VMs** | Any recent distro kernel with `rdma_rxe` and/or `siw` modules | RXE, SIW, full perftest suite | **Recommended** |
| **Two network namespaces + veth on the host** | Linux 7.1+ for RXE per-netns support; prefer 7.3+ | RXE functional tests | Good lightweight alternative |
| **Single `rxe` device on one host** | Normal kernel | Loopback smoke tests only | Not a two-node lab |

### Why the VM path is recommended

Each VM has its own kernel network stack and its own `init_net` namespace. The RXE UDP socket and RDMA device therefore behave like they would on a real host. This works on ordinary distribution kernels without depending on recent per-netns RXE changes.

### The network-namespace caveat

The lightweight namespace approach relies on RXE working inside a non-initial network namespace. That support was added in Linux 7.1, with follow-up fixes afterward. On older kernels—including Ubuntu 26.04 LTS with 7.0 and Debian 13—an RXE device created inside a namespace may appear to exist but fail to pass traffic. See [Section 8](#8-lightweight-alternative-with-network-namespaces) for the requirements and verification steps.

Containers on the same host share the host kernel and network-namespace behavior, so they are not a substitute for VMs on those older kernels.

---

## 4. Build the Two-VM Lab

### 4.1 Host requirements

You need:

- A Linux PC with hardware virtualization enabled in firmware (Intel VT-x or AMD-V).
- At least 4 CPU cores and 8 GB of RAM recommended.
- Roughly 20–25 GB of free disk space.
- KVM/QEMU plus a management tool such as `libvirt`/`virt-manager`, Incus, or plain QEMU.

Check virtualization support on the host:

```bash
grep -cE '(vmx|svm)' /proc/cpuinfo
ls -l /dev/kvm
```

The first command should print a number greater than zero, and `/dev/kvm` should exist. On Debian/Ubuntu, a typical host installation is:

```bash
sudo apt update
sudo apt install -y qemu-system-x86 libvirt-daemon-system virtinst
```

Add your user to the virtualization groups if needed, then log out and back in. Group names vary by distribution; check with `getent group libvirt` and `getent group kvm`.

Guest recommendations:

- Any current Linux distribution with `rdma_rxe` available: Debian 13, Ubuntu 26.04/26.10, RHEL/Rocky 9+, Fedora 44+, and similar.
- 2 vCPUs, 2 GB RAM, and 10 GB disk per VM is enough for functional tests.
- A second, NAT/management NIC is optional but convenient for package installation and SSH.

### 4.2 Create an isolated L2 network

The lab network must be a private Layer 2 segment with no route to your home or office LAN. With libvirt, define a bridge-only isolated network:

```bash
cat > rdma-lab.xml <<'EOF'
<network>
  <name>rdma-lab</name>
  <bridge name='virbr-rdma' stp='on' delay='0'/>
</network>
EOF

sudo virsh net-define rdma-lab.xml
sudo virsh net-start rdma-lab
sudo virsh net-autostart rdma-lab
sudo virsh net-list --all
```

This network has no host IP address, no DHCP server, and no forwarding. That is intentional: assign static addresses inside the guests. Verify the bridge exists:

```bash
ip -br link show virbr-rdma
```

If you are not using libvirt, create an equivalent isolated bridge or virtual L2 segment with your VM tool. Do not attach this lab interface to a bridged physical network.

### 4.3 Provision the two VMs

Create two guests named `rdma-a` and `rdma-b` using virt-manager, `virt-install`, Cockpit, Incus, or your usual workflow.

Give each VM:

1. One virtio NIC attached to the **`rdma-lab`** network. This is the RDMA lab interface.
2. Optionally, one virtio NIC attached to your normal NAT/management network for package updates and SSH.

Do **not** pass through an RDMA device; no such device exists on the host.

Boot both VMs and list their interfaces:

```bash
ip -br link
ip -br addr
```

Identify the NIC connected to `rdma-lab`. It will have no `10.10.0.x` address yet, while the management NIC might have a NAT address such as `192.168.122.x`. In the rest of this tutorial it is called `enp1s0`; replace it with your actual name.

If the guest installer waits for DHCP on the lab NIC, either configure `10.10.0.11/24` or `10.10.0.12/24` statically during installation or leave that NIC disconnected until the OS is installed.

Configure the lab addresses. On **Node A**:

```bash
LAB_IF=enp1s0
sudo ip link set "$LAB_IF" up
sudo ip addr add 10.10.0.11/24 dev "$LAB_IF"
```

On **Node B**:

```bash
LAB_IF=enp1s0
sudo ip link set "$LAB_IF" up
sudo ip addr add 10.10.0.12/24 dev "$LAB_IF"
```

Do not add a default gateway on the lab NIC; the management NIC, if present, should keep the default route. The `ip addr add` commands above are suitable for a temporary lab. For a persistent setup, configure the static address in NetworkManager, netplan, or systemd-networkd.

Verify IP connectivity before touching RDMA. From Node A:

```bash
ping -c 3 10.10.0.12
```

### 4.4 Install the RDMA packages

Install the same packages on both nodes. On **Debian/Ubuntu**:

```bash
sudo apt update
sudo apt install -y \
  rdma-core \
  ibverbs-providers \
  ibverbs-utils \
  rdmacm-utils \
  perftest \
  iproute2 \
  tcpdump
```

On **RHEL/Fedora/Rocky/AlmaLinux**:

```bash
sudo dnf install -y \
  rdma-core \
  libibverbs-utils \
  librdmacm-utils \
  perftest \
  iproute \
  tcpdump
```

What the packages provide:

| Component | Debian/Ubuntu package | RHEL-family package |
|---|---|---|
| RDMA libraries, provider plug-ins, daemons | `rdma-core`, `ibverbs-providers` | `rdma-core` |
| `ibv_devices`, `ibv_devinfo`, pingpong tests | `ibverbs-utils` | `libibverbs-utils` |
| `rping` and other RDMA CM examples | `rdmacm-utils` | `librdmacm-utils` |
| `ib_write_bw`, `ib_send_bw`, latency tools | `perftest` | `perftest` |
| `rdma` command | `iproute2` | `iproute` |

`rping` is not a separate package on Ubuntu; it comes from `rdmacm-utils`. If you plan to compile RDMA applications, also install `libibverbs-dev` and `librdmacm-dev` (or `rdma-core-devel` on RHEL family).

Verify the tools exist on both nodes:

```bash
command -v rdma
command -v ibv_devices
command -v ibv_devinfo
command -v rping
command -v ib_write_bw
```

### 4.5 Verify the kernel modules

On both nodes:

```bash
modinfo rdma_rxe
modinfo siw
```

If `modinfo` reports that a module cannot be found, install the kernel modules-extra package that matches the running kernel. On Ubuntu:

```bash
sudo apt install -y "linux-modules-extra-$(uname -r)"
```

On RHEL-family systems, install the matching `kernel-modules-extra` or `kernel-modules` package using your subscription repositories, then reboot. Confirm that `uname -r` matches an installed kernel and its modules directory under `/lib/modules/`.

> **Snapshot now:** Once both VMs have packages installed and the lab IPs configured, take a VM snapshot. You can return to this clean baseline after experiments.

---

## 5. Configure Soft-RoCE

Run these steps on **both nodes**, after the lab interface is up and has its IPv4 address.

### 5.1 Create the RXE device

```bash
LAB_IF=enp1s0

sudo modprobe rdma_rxe
sudo rdma link add rxe0 type rxe netdev "$LAB_IF"
```

Inspect the result:

```bash
rdma link show
ibv_devices
ibv_devinfo -d rxe0
```

Expected `rdma link show` output includes:

```text
link rxe0/1 state ACTIVE physical_state LINK_UP netdev enp1s0
```

`ibv_devices` should list `rxe0`. `ibv_devinfo -d rxe0` should report `PORT_ACTIVE`, `link_layer: Ethernet`, `max_mtu: 4096`, and usually `active_mtu: 1024`.

> `active_mtu: 1024` is normal. RXE derives the usable RDMA MTU from the Ethernet MTU of 1500, after allowing for headers.

### 5.2 Find the RoCEv2 GID index

RoCEv2 uses a GID from a table attached to the RDMA port. Print the table on each node:

```bash
for f in /sys/class/infiniband/rxe0/ports/1/gids/*; do
  idx=${f##*/}
  type=$(cat "/sys/class/infiniband/rxe0/ports/1/gid_attrs/types/$idx" 2>/dev/null || echo unknown)
  printf '%s  %s  %s\n' "$idx" "$(cat "$f")" "$type"
done
```

Example output on Node A:

```text
0  fe80:0000:0000:0000:5254:00ff:fe12:3456  RoCE v2
1  0000:0000:0000:0000:0000:ffff:0a0a:000b  RoCE v2
```

The second entry is the IPv4-mapped GID for `10.10.0.11`:

- `0a0a:000b` is the hexadecimal form of `10.10.0.11`.
- On Node B, the corresponding value ends in `0a0a:000c` for `10.10.0.12`.

Select the index of the **IPv4-mapped** entry whose type is **`RoCE v2`**. In this example it is index `1`, so record:

```bash
GID_INDEX=1
```

In practice the IPv4-mapped entry is usually index `1` on RXE, but verify on each node rather than assuming. Do not use index `0` unless it is the IPv4-mapped RoCEv2 entry for your lab address; index `0` is often a link-local GID, and tools defaulting to it commonly produce a hang or `Failed to modify QP to RTR`.

> **Perftest flag:** `-x <index>` selects the GID index. The older `ibv_*_pingpong` utilities use `-g <index>`.

### 5.3 Make RXE creation repeatable

`rdma link add` does not persist across reboots. A minimal idempotent setup script for a lab VM:

```bash
#!/usr/bin/env bash
set -euo pipefail

LAB_IF="${LAB_IF:-enp1s0}"

modprobe rdma_rxe
if rdma link show | grep -q '^link rxe0/'; then
  echo "rxe0 already exists"
else
  rdma link add rxe0 type rxe netdev "$LAB_IF"
fi
rdma link show
```

Save it as `/usr/local/sbin/rdma-lab-up` (or anywhere on your PATH), make it executable, and run it after networking is up. For automatic startup, call the script from a systemd unit or cloud-init `runcmd` that runs after the lab interface has been configured. For a disposable lab, a VM snapshot or manual run is usually enough.

---

## 6. Test RDMA Traffic

Run test commands on both nodes in separate terminals. Commands below use `sudo` so that device permissions and memory-lock limits are handled consistently; if you are already root, omit it.

### 6.1 Prepare limits and firewalling

RDMA memory registration pins pages in RAM and is limited by the `memlock` resource limit. If it is too low, registration fails with errors such as `No space left on device` or `ibv_reg_mr failed`.

Raise the limit on both nodes:

```bash
sudo tee /etc/security/limits.d/90-rdma.conf >/dev/null <<'EOF'
*  soft  memlock  unlimited
*  hard  memlock  unlimited
EOF
```

Log out and back in for the limit to apply. For a quick root shell, `ulimit -l unlimited` works as well. If you later run RDMA tests from a systemd service, add `LimitMEMLOCK=infinity` to that unit.

The isolated lab interface should have no firewall in the way. If a firewall is active on the guest, allow traffic on the lab interface or from `10.10.0.0/24`. The simplest lab setup is to leave the lab NIC unmanaged by the firewall entirely.

### 6.2 IP and RDMA CM smoke test with `rping`

First confirm basic IP connectivity. From Node A:

```bash
ping -c 3 10.10.0.12
```

Then start an `rping` server. On **Node A**:

```bash
sudo rping -s -a 10.10.0.11 -v
```

On **Node B**:

```bash
sudo rping -c -a 10.10.0.11 -d -v -C 3
```

`rping` uses the RDMA Connection Manager to establish a reliable (RC) connection. A successful run prints several `ping data: rdma-ping-...` lines and finishes after three messages. The server stays listening; stop it with `Ctrl+C` when you are done.

If `rping` is missing, install `rdmacm-utils`/`librdmacm-utils`. If it hangs or fails, see [Section 9](#9-troubleshooting).

### 6.3 Bandwidth test with `ib_write_bw`

Set `GID_INDEX` to the value you found for each node. This lab is symmetric, so the value is normally the same on both sides, but each node must use its own IPv4-mapped RoCEv2 GID index.

On **Node A** (server):

```bash
GID_INDEX=1   # replace with the value found in Section 5.2
sudo ib_write_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5
```

On **Node B** (client):

```bash
GID_INDEX=1   # use Node B's actual GID index
sudo ib_write_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5 10.10.0.11
```

- `-d rxe0` selects the RXE device.
- `-x` selects the GID index.
- `-s 65536` sends 64 KiB messages.
- `-D 5` runs the bandwidth test for five seconds.
- The client adds the server's IP address at the end.

Perftest prints a bandwidth table with peak and average bandwidth. The numbers depend on CPU speed and VM configuration and are **not** hardware RDMA benchmarks. If TCP port `18515` is already in use, add the same `-p <port>` option to both sides.

To confirm that traffic is logically traveling over the lab L2 segment, run on Node A while a test is active:

```bash
sudo tcpdump -ni enp1s0 -c 20 'udp port 4791'
```

During the RoCEv2 test you should see UDP packets to and from port 4791. Substitute the actual lab interface name if it is not `enp1s0`.

### 6.4 Run the other perftest tests

Use the same server/client pattern. Each row lists the server command for Node A and the client command for Node B.

| Test | Node A (server) | Node B (client) |
|---|---|---|
| SEND/RECV bandwidth | `sudo ib_send_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5` | `sudo ib_send_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5 10.10.0.11` |
| RDMA Read bandwidth | `sudo ib_read_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5` | `sudo ib_read_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5 10.10.0.11` |
| RDMA Write latency | `sudo ib_write_lat -d rxe0 -x "$GID_INDEX" -n 1000` | `sudo ib_write_lat -d rxe0 -x "$GID_INDEX" -n 1000 10.10.0.11` |
| RDMA Read latency | `sudo ib_read_lat -d rxe0 -x "$GID_INDEX" -n 1000` | `sudo ib_read_lat -d rxe0 -x "$GID_INDEX" -n 1000 10.10.0.11` |
| SEND/RECV latency | `sudo ib_send_lat -d rxe0 -x "$GID_INDEX" -n 1000` | `sudo ib_send_lat -d rxe0 -x "$GID_INDEX" -n 1000 10.10.0.11` |
| Bidirectional Write bandwidth | `sudo ib_write_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5 -b` | `sudo ib_write_bw -d rxe0 -x "$GID_INDEX" -s 65536 -D 5 -b 10.10.0.11` |

Pass the same test-specific options on both sides. Append the server IP only to the client command.

What the main tests exercise:

- `rping` — RDMA CM address resolution, connection setup, and RC send/receive.
- `ib_send_bw` / `ib_send_lat` — SEND/RECV data path.
- `ib_write_bw` / `ib_write_lat` — RDMA Write and completion handling.
- `ib_read_bw` / `ib_read_lat` — RDMA Read and completion handling.
- `-b` — bidirectional traffic in bandwidth tests.

---

## 7. Optional Soft-iWARP with SIW

SIW provides an iWARP device over ordinary TCP/IP. It is useful for testing RDMA CM based iWARP paths. Keep these differences in mind:

- iWARP connections are established through RDMA CM, so perftest needs `-R` on both sides.
- SIW is RC-only; unreliable datagram (UD) tests do not apply.
- Data packets use TCP port 5445.
- `max_mtu` and `active_mtu` are typically 1024.

To test SIW on the same lab NIC, remove the RXE link first. To keep both RXE and SIW available at the same time, give SIW its own lab NIC on a second isolated L2 segment; having multiple RDMA devices over the same IP address can make RDMA CM address resolution ambiguous.

On **both nodes**:

```bash
LAB_IF=enp1s0

sudo rdma link del rxe0
sudo modprobe siw
sudo rdma link add siw0 type siw netdev "$LAB_IF"
rdma link show
ibv_devinfo -d siw0
```

Expected output includes:

```text
link siw0/1 state ACTIVE physical_state LINK_UP netdev enp1s0
```

`ibv_devinfo -d siw0` should report `transport: iWARP (1)` and a link layer of Ethernet.

Run the bandwidth test. On **Node A**:

```bash
sudo ib_write_bw -d siw0 -R -s 65536 -D 5
```

On **Node B**:

```bash
sudo ib_write_bw -d siw0 -R -s 65536 -D 5 10.10.0.11
```

Verify the wire traffic on Node A while the test runs:

```bash
sudo tcpdump -ni enp1s0 -c 20 'tcp port 5445'
```

To return to RXE:

```bash
sudo rdma link del siw0
sudo rdma link add rxe0 type rxe netdev enp1s0
```

You can also test SIW with `ib_send_bw -d siw0 -R` and the latency tools using the same server/client pattern. `rping` works with iWARP too; run it when `siw0` is the only RDMA device on the lab IP so the selected device is unambiguous.

---

## 8. Lightweight Alternative with Network Namespaces

If you want to avoid VMs, you can create two network namespaces connected by a `veth` pair and attach an RXE device in each namespace. This is lighter, but it depends on kernel support that older distribution kernels lack.

> **Kernel requirement:** Per-netns RXE support was introduced in Linux 7.1. Follow-up fixes landed afterward, so prefer Linux 7.3 or newer. For example, Ubuntu 26.10 ships Linux 7.3. Ubuntu 26.04 LTS (7.0), Debian 13, and Fedora 44 (6.19) are not sufficient without a newer kernel. Do not rely on `rdma system set netns exclusive` to work around this—it controls RDMA device visibility, not RXE's per-namespace UDP socket handling.

On a suitable kernel, set up the namespaces:

```bash
sudo modprobe rdma_rxe

sudo ip netns add ns-a
sudo ip netns add ns-b

sudo ip link add va type veth peer name vb
sudo ip link set va netns ns-a
sudo ip link set vb netns ns-b

sudo ip netns exec ns-a ip link set lo up
sudo ip netns exec ns-b ip link set lo up

sudo ip netns exec ns-a ip addr add 10.20.0.11/24 dev va
sudo ip netns exec ns-b ip addr add 10.20.0.12/24 dev vb
sudo ip netns exec ns-a ip link set va up
sudo ip netns exec ns-b ip link set vb up

sudo ip netns exec ns-a rdma link add rxe_a type rxe netdev va
sudo ip netns exec ns-b rdma link add rxe_b type rxe netdev vb
```

Use distinct RDMA device names (`rxe_a`, `rxe_b`) to avoid ambiguity when both devices are visible from the host.

Verify that each namespace has its own RXE device and its own UDP listener:

```bash
sudo ip netns exec ns-a rdma link show
sudo ip netns exec ns-b rdma link show

sudo ip netns exec ns-a ss -Huln 'sport == :4791'
sudo ip netns exec ns-b ss -Huln 'sport == :4791'
```

Both `ss` commands must return a listener. If one is empty, or if a device appears only in the host's initial namespace, this kernel does not have working per-netns RXE support. Use the two-VM lab or upgrade the kernel.

Test IP and RDMA CM connectivity:

```bash
sudo ip netns exec ns-a ping -c 2 10.20.0.12
```

In one terminal:

```bash
sudo ip netns exec ns-a rping -s -a 10.20.0.11 -v
```

In a second terminal:

```bash
sudo ip netns exec ns-b rping -c -a 10.20.0.11 -d -v -C 3
```

Perftest can also be run inside the namespaces. Choose the IPv4-mapped RoCEv2 GID index for the NS-local device (commonly `1`) and pass it with `-x`:

```bash
# Terminal 1: server in ns-a
sudo ip netns exec ns-a ib_write_bw -d rxe_a -x 1 -s 65536 -D 5

# Terminal 2: client in ns-b
sudo ip netns exec ns-b ib_write_bw -d rxe_b -x 1 -s 65536 -D 5 10.20.0.11
```

If perftest fails at QP setup, inspect the GID table for the namespace's device and adjust `-x`. Soft-iWARP coverage is best done with the VM lab; this lightweight route is intended for RXE functional checks.

---

## 9. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `modprobe: FATAL: Module rdma_rxe not found` | Driver not built or modules-extra package missing | Install the kernel modules package matching `uname -r`; check `modinfo rdma_rxe`; reboot if you installed a new kernel |
| `rdma link add` says `Cannot find device` | Wrong `$LAB_IF` name | Run `ip -br link` and use the exact interface name |
| `rdma link add` says `RTNETLINK answers: File exists` | The netdev already has an RXE device, or the RDMA name is already used | Check `rdma link show`; remove the old link with `sudo rdma link del rxe0` and recreate it |
| `rdma link add` says `RTNETLINK answers: Operation not supported` | Module/kernel support missing, or old kernel inside a network namespace | Confirm `modprobe rdma_rxe`; see [Section 8](#8-lightweight-alternative-with-network-namespaces) for the netns kernel requirement |
| `ibv_devices` is empty or `rxe0` is missing | Module not loaded, creation failed, or you are in the wrong namespace | Check `rdma link show`, `dmesg | tail`, and run `modprobe rdma_rxe` and `rdma link add` in the intended namespace |
| `Failed to modify QP to RTR`, hangs, or pingpong reports `No space left on device` | Wrong GID index, typically using the link-local GID | Select the IPv4-mapped `RoCE v2` GID and pass its index with `-x` (perftest) or `-g` (pingpong) |
| Memory registration failures, `ibv_reg_mr failed`, `Cannot allocate memory` | `memlock` limit too low | Set `memlock unlimited` in `/etc/security/limits.d/90-rdma.conf`, log in again, or use `ulimit -l unlimited`; add `LimitMEMLOCK=infinity` for systemd units |
| `rping` or perftest hangs; no packets in `tcpdump` | Firewall on the lab NIC, wrong interface, routing conflict, or GID problem | Verify `ping` works between lab IPs; keep the lab NIC out of any firewall zone; capture unfiltered traffic with `tcpdump -ni "$LAB_IF"` |
| `rdma link show` shows the link but tests fail | Lab interface down, missing IP, or wrong GID | Check `ip -br addr show "$LAB_IF"`; bring it up with `ip link set "$LAB_IF" up`; verify GID table |
| SIW test without `-R` fails to connect | iWARP requires RDMA CM connection setup | Pass `-R` on both server and client |
| SIW UD or multicast test fails | iWARP/SIW does not support UD | Use RC tests only |
| RDMA CM picks an unexpected device | Both `rxe0` and `siw0` are bound to the same IP/netdev | Remove one link or put the second device on a separate lab NIC/bridge |
| Namespace RXE device exists but no listener on UDP 4791 inside the namespace | Kernel older than 7.1 or lacks the follow-up fixes | Upgrade to Linux 7.3+ or use the two-VM lab |
| `rping: command not found` | Utility package not installed | Install `rdmacm-utils` (Debian/Ubuntu) or `librdmacm-utils` (RHEL family) |
| `modprobe -r rdma_rxe` says the module is in use | An RXE link still exists | Delete the link first: `sudo rdma link del rxe0` |
| Throughput is low or jitter is high | Software datapath runs on the CPU and VMs add scheduling overhead | Expected; use hardware RDMA for performance benchmarking |
| `active_mtu` shows `1024` instead of `4096` | RXE accounts for headers on a 1500-byte Ethernet MTU | Not an error; leave it as is |

Useful diagnostic commands:

```bash
rdma link show
ibv_devices
ibv_devinfo -v -d rxe0
dmesg | tail -n 50
ip -br addr
sudo ss -tulpn
sudo tcpdump -ni "$LAB_IF"
```

---

## 10. Limitations and When to Use Real Hardware

Software RDMA is a good fit for:

- Developing and validating verbs/RDMA CM applications.
- Testing connection setup, memory registration, and completion handling.
- Exercising RoCEv2 or iWARP packet formats and firewall behavior.
- Reproducing functional bugs in CI or on a laptop.
- Introducing packet loss or delay with Linux traffic control for robustness tests.

It is not a replacement for RDMA hardware when you need:

- Real throughput, latency, or CPU-utilization measurements.
- Kernel bypass or line-rate transfers.
- Hardware offloads and vendor-specific extensions.
- RoCE congestion control behavior such as PFC, ECN, or DCQCN.
- SR-IOV, virtual functions, or multi-tenant hardware isolation.
- InfiniBand fabric features such as subnet management and LID-based addressing.
- Hardware counters and firmware-level debugging.

Soft-RoCE and Soft-iWARP can interoperate with hardware implementations of their respective protocols in some configurations, but that is outside this lab. Treat the virtual lab as a functional test environment, not a performance model.

---

## 11. Cleanup and Reset

### Remove software RDMA links inside a node

```bash
sudo rdma link del rxe0 2>/dev/null || true
sudo rdma link del siw0 2>/dev/null || true
sudo modprobe -r rdma_rxe 2>/dev/null || true
sudo modprobe -r siw 2>/dev/null || true
```

Reboot the VM or restore its snapshot to return to a clean state.

### Remove the network-namespace lab

```bash
sudo ip netns exec ns-a rdma link del rxe_a 2>/dev/null || true
sudo ip netns exec ns-b rdma link del rxe_b 2>/dev/null || true
sudo ip netns del ns-a
sudo ip netns del ns-b
```

### Remove the VM lab

Shut down or destroy the VMs and undefine them. If you want to delete their disks as well, be careful: the following is destructive.

```bash
sudo virsh destroy rdma-a
sudo virsh destroy rdma-b
sudo virsh undefine rdma-a --remove-all-storage
sudo virsh undefine rdma-b --remove-all-storage
```

Remove the isolated network when you no longer need it:

```bash
sudo virsh net-destroy rdma-lab
sudo virsh net-undefine rdma-lab
```

---

## 12. References

- [rdma-core documentation: Soft-RoCE (RXE)](https://github.com/linux-rdma/rdma-core/blob/master/Documentation/rxe.md)
- [rdma-core project](https://github.com/linux-rdma/rdma-core)
- [perftest project and README](https://github.com/linux-rdma/perftest)
- [`rdma-link(8)` man page](https://man7.org/linux/man-pages/man8/rdma-link.8.html)
- [`rdma-system(8)` man page](https://man7.org/linux/man-pages/man8/rdma-system.8.html)
- [`rping(1)` man page](https://man7.org/linux/man-pages/man1/rping.1.html)
- [Red Hat: Configuring InfiniBand and RDMA networks](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_infiniband_and_rdma_networks/index)
- [Linux kernel selftest: RXE between network namespaces](https://github.com/torvalds/linux/blob/master/tools/testing/selftests/rdma/rxe_rping_between_netns.sh)
- [LWN: RDMA/rxe — support for RXE in network namespaces](https://lwn.net/Articles/1061946)
- [libvirt network XML format](https://libvirt.org/formatnetwork.html)
