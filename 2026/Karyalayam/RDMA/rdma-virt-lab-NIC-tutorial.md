# Extending the RDMA Virtual Lab with a Dual-Port RDMA NIC

*A hardware-in-the-loop companion to [Building a Virtual RDMA Test Lab on Linux](./rdma-virtual-lab-tutorial.md).*

This tutorial adds a physical dual-port RDMA NIC to the software-only lab. The device under test is an **Ethernet/RoCEv2 NIC that appears as two separate PCI physical functions (PFs), each SR-IOV-capable**. Both PFs stay bound to the host driver, while each PF's network interface and RDMA device are confined to its own RDMA network namespace. The two physical ports are connected directly with a DAC cable; no switch is required. SR-IOV virtual functions (VFs) are then tested in separate namespaces and in KVM virtual machines.

The goals are to evaluate:

- Driver, firmware, and port bring-up
- Verbs, RDMA CM, data integrity, and error handling
- Single-port and dual-port performance
- Concurrent traffic, link flap, and recovery
- SR-IOV VFs in namespaces and VMs
- What can—and cannot—be concluded about PFC, ECN, and congestion control without a switch

The software RXE/SIW lab from the companion tutorial remains useful as a regression environment. Nothing here replaces it.

> **Assumptions:** The NIC uses **Ethernet/RoCEv2**, both PFs bind to a host kernel driver, the lab runs on a dedicated test machine, and the two physical ports are connected directly. If the NIC is InfiniBand instead, the verbs and perftest material still applies, but the namespace addressing, GID selection, and PFC/ECN sections must be adapted. See [Section 9](#9-pfc-ecn-and-congestion-without-a-switch) for the main differences.

---

## Table of Contents

1. [Architecture and Scope](#1-architecture-and-scope)
2. [Safety and Host Preparation](#2-safety-and-host-preparation)
3. [Hardware, Driver, and Cable Baseline](#3-hardware-driver-and-cable-baseline)
4. [Confine the PFs to RDMA Network Namespaces](#4-confine-the-pfs-to-rdma-network-namespaces)
5. [Verify RDMA, Select GIDs, and Run Functional Tests](#5-verify-rdma-select-gids-and-run-functional-tests)
6. [Performance Evaluation Methodology](#6-performance-evaluation-methodology)
7. [Dual-Port Concurrency, Link Flap, and Recovery](#7-dual-port-concurrency-link-flap-and-recovery)
8. [SR-IOV and Virtualization](#8-sr-iov-and-virtualization)
9. [PFC, ECN, and Congestion Without a Switch](#9-pfc-ecn-and-congestion-without-a-switch)
10. [Observability and Evidence Collection](#10-observability-and-evidence-collection)
11. [Troubleshooting](#11-troubleshooting)
12. [Evaluation Checklist](#12-evaluation-checklist)
13. [Cleanup and Restore](#13-cleanup-and-restore)
14. [References](#14-references)

---

## 1. Architecture and Scope

The test host owns both physical functions. A network namespace is used only to give each PF a separate IP stack and routing table, so that traffic between the two lab addresses must leave one physical port and arrive on the other. The driver, firmware, PCI functions, and hardware queues remain host-wide resources.

```text
                       Linux test host
+--------------------------------------------------------------+
| root network namespace                                       |
|   management NIC (SSH, logs, firmware tools)                 |
|   host PCI driver owns PF0 and PF1                           |
|                                                              |
|   +------------------------+   +------------------------+    |
|   | netns rdma-p0          |   | netns rdma-p1          |    |
|   |   PF0_NET 10.10.0.11/24|   |   PF1_NET 10.10.0.12/24|    |
|   |   RDMA0 (port 1)       |   |   RDMA1 (port 1)       |    |
|   +-----------+------------+   +------------+-----------+    |
+---------------|-----------------------------|----------------+
                | physical port 0             | physical port 1
                +-------- DAC cable -----------+
```

The PFs are **not** unbound from the host driver and passed through to a VM for the primary PF tests. Moving `PF0_NET` and `RDMA0` into `rdma-p0` changes which network namespace owns those kernel objects; it does not change which PCI driver controls the hardware. VFs are a separate layer and are covered in [Section 8](#8-sr-iov-and-virtualization).

### What this lab can prove

| Area | What the direct-cable lab validates |
|---|---|
| Bring-up | Driver probe, firmware load, port link, RDMA device registration, GID table, SR-IOV capability |
| Correctness | RDMA CM connection setup, verbs operations, data validation, error and timeout behavior |
| Performance | Single-port bandwidth and latency, QP/MTU/message-size scaling, bidirectional aggregate, CPU and PCIe bottlenecks |
| Isolation | Only the intended PF netdev and RDMA device are visible in each namespace |
| Concurrency | Simultaneous workloads in both namespaces and across VFs/VMs sharing the card |
| Recovery | Link down/up, cable pull, QP failure, driver reload, host reboot, VF reset, VM restart |
| SR-IOV | Cross-PF VF-to-VF traffic in namespaces or VMs; VF performance relative to PF |
| DCB/PFC | Local capability and configuration checks; link-level pause counters if the driver exposes them |

### What it cannot prove

- **No switch, no real congestion fabric.** A direct cable has no independent congestion point to mark ECN, no shared switch buffers, no incast across three or more ports, and no headroom/PFC tuning against a real fabric. Local DCB configuration checks are not a substitute for switch-based PFC/ECN/DCQCN validation.
- **No multipath failover.** The two ports are the two ends of a single cable. If one side goes down, the only path goes down. Active/standby or multipath failover requires at least two independent links and a switch or multi-homed peers.
- **Not a two-host test.** Both endpoints share one CPU, one memory system, and one PCIe root complex (or at least one host). Latency and aggregate bandwidth include host-local interference and differ from a two-server measurement.
- **Not a production configuration.** Network namespaces are configuration isolation, not fault isolation. A kernel panic, firmware hang, or PCIe error affects the whole host.

### Placeholders and shell variables

The examples use variables for device names, PCI addresses, and GID indexes. Discover the real values in Sections 3 and 5, then export them in the root shell before running copy-paste commands. The values below are **examples only**.

```bash
# Replace every value with what your system reports.
export PF0_PCI=0000:af:00.0      # first PF PCI address
export PF1_PCI=0000:b1:00.0      # second PF PCI address
export PF0_NET=enp175s0f0np0     # first PF network interface
export PF1_NET=enp175s0f1np1     # second PF network interface
export RDMA0=mlx5_0              # RDMA device for PF0 (example name)
export RDMA1=mlx5_1              # RDMA device for PF1 (example name)
export GID0=3                    # RoCEv2 GID index for 10.10.0.11 on PF0
export GID1=3                    # RoCEv2 GID index for 10.10.0.12 on PF1
export LAB0=10.10.0.11
export LAB1=10.10.0.12
export NS0=rdma-p0
export NS1=rdma-p1
```

`mlx5_*` is only an example naming convention. Do not assume `mlx5` commands, counters, debugfs files, or VF parameters apply to an in-development NIC. Use `rdma link show`, sysfs, and vendor documentation to discover the actual device model.

### Software prerequisites

Install the standard RDMA tools plus the utilities used for diagnostics. Package names vary by distribution.

```bash
# Debian/Ubuntu example
sudo apt update
sudo apt install -y \
  iproute2 ethtool pciutils \
  rdma-core ibverbs-utils librdmacm-utils \
  perftest infiniband-diags \
  numactl linux-tools-common

# Optional: dcb may be packaged with iproute2 or as its own package.
sudo apt install -y dcb 2>/dev/null || true
```

On RHEL-family systems, the equivalents are typically `rdma-core`, `libibverbs-utils`, `librdmacm-utils`, `perftest`, `iproute`, `ethtool`, `pciutils`, `numactl`, and `infiniband-diags`. `dcb` is part of iproute2 on many distributions. Confirm the tools exist before starting; missing optional tools should not block the PF tests.

---

## 2. Safety and Host Preparation

Treat this as destructive hardware testing. An in-development NIC driver or firmware can oops the kernel, hang a PCI function, or leave the device in a state that requires a host reboot. Prepare recovery before moving devices or enabling SR-IOV.

### Protect management access

- Use a **dedicated test host**, or at minimum a host with no production workloads.
- Keep SSH, console, and log collection on a **separate management NIC**. Never use `PF0_NET`, `PF1_NET`, a VF, or a namespace address for management access.
- Verify access to a **serial console**, IPMI/BMC, or hypervisor console before testing. A hung NIC driver can take the primary network stack down with it.
- Confirm that a **known-good kernel** remains installed and selectable in the bootloader. Do not upgrade the kernel or NIC driver in the middle of a test series.
- Enable a crash capture path such as `kdump` and, where supported, `pstore`/`ramoops`. Verify at least that the service is configured; an untested crash path is not a recovery plan.
- Be ready to power-cycle the host remotely if a PF reset hangs the system. Save the serial-console log if possible.

### Record the baseline and protect data

Back up `/etc` network configuration and any existing driver, firmware, or DCB settings. Do not run these experiments on a machine whose NIC is needed for storage or cluster traffic.

Firmware updates can reset the device or change link behavior. Perform firmware changes as a **separate, recorded step** with a known-good recovery image, not while a benchmark is running.

### Preflight information

Collect the software baseline before touching namespaces or SR-IOV:

```bash
uname -a
cat /etc/os-release
cat /proc/cmdline
lspci -Dnn | grep -i -E 'ethernet|infiniband|network' || true
lspci -Dnnk | grep -i -E 'ethernet|infiniband' -A 4 || true
ip -V
rdma --version 2>/dev/null || rdma --help | head -1
ethtool --version
ls /sys/class/infiniband
ls /sys/class/net
systemctl --failed --no-pager || true
dmesg --level=err,warn --ctime | tail -50
```

If SR-IOV VFs will be assigned to VMs, check that IOMMU support is active (it is not required for PF-only tests):

```bash
# Look for DMAR (Intel) or AMD-Vi / IVRS (AMD) messages.
dmesg | grep -i -E 'DMAR|AMD-Vi|IOMMU' | head -30

# Check the boot command line; the exact parameters depend on the platform.
grep -o -E 'intel_iommu=[^ ]*|amd_iommu=[^ ]*|iommu=[^ ]*' /proc/cmdline || true

# Check that IOMMU groups exist.
ls /sys/kernel/iommu_groups 2>/dev/null | head
```

If IOMMU is disabled, plan a bootloader change and reboot before the VFIO/VM section. Common x86_64 settings are `intel_iommu=on iommu=pt` on Intel or `amd_iommu=on iommu=pt` on AMD. Do not add these parameters blindly; confirm platform and kernel support first.

### Confirm RDMA namespace tooling

```bash
rdma system show
rdma link show
ibv_devices
```

`rdma system show` reports whether RDMA namespace mode is `shared` or `exclusive`. This lab uses exclusive mode so each namespace sees only its own RDMA device. The switch is covered in [Section 4](#4-confine-the-pfs-to-rdma-network-namespaces). Do not change it until the hardware baseline is recorded.

---

## 3. Hardware, Driver, and Cable Baseline

Record the unmodified hardware state before introducing namespaces. Later failures are much easier to interpret when the baseline includes firmware, PCIe link, cable, and link-layer details.

### 3.1 Map each PF to its netdev and RDMA device

```bash
# Verify the mapping: PF netdev -> PCI address
for net in "$PF0_NET" "$PF1_NET"; do
  printf '%-20s %s\n' "$net" "$(basename "$(readlink -f "/sys/class/net/$net/device")")"
done

# Verify the mapping: RDMA device -> netdev
rdma link show
ibv_devices
ibdev2netdev -v 2>/dev/null || true
```

Example output from `rdma link show` (names and formatting vary by version and driver):

```text
link mlx5_0/1 state ACTIVE physical_state LINK_UP netdev enp175s0f0np0
link mlx5_1/1 state ACTIVE physical_state LINK_UP netdev enp175s0f1np1
```

Confirm that:

- `PF0_PCI` is the PCI address of `PF0_NET` and `RDMA0` reports `PF0_NET`.
- `PF1_PCI` is the PCI address of `PF1_NET` and `RDMA1` reports `PF1_NET`.
- Both PF RDMA devices report `PORT_ACTIVE` for their RDMA port (shown as port 1 in the examples).
- The RDMA devices are not already owned by VMs, containers, or another namespace.

Here, **physical port 0** is the Ethernet port owned by PF0 and **physical port 1** is the Ethernet port owned by PF1. Each PF's RDMA device is expected to expose one RDMA port numbered `1`; that is why commands use `-i 1` and `/ports/1` regardless of which physical port the PF drives. If a driver enumerates multiple RDMA ports per PF, record the mapping and substitute the matching RDMA port.

If the mapping is ambiguous, inspect sysfs directly:

```bash
for dev in "$RDMA0" "$RDMA1"; do
  echo "== $dev =="
  cat /sys/class/infiniband/$dev/device/numa_node 2>/dev/null || true
  ls /sys/class/infiniband/$dev/ports
  cat /sys/class/infiniband/$dev/ports/1/link_layer 2>/dev/null || true
done
```

### 3.2 Record driver, firmware, PCIe, and NUMA details

```bash
for net in "$PF0_NET" "$PF1_NET"; do
  echo "===== $net ====="
  driver=$(basename "$(readlink -f "/sys/class/net/$net/device/driver")")
  pci=$(basename "$(readlink -f "/sys/class/net/$net/device")")
  echo "driver=$driver pci=$pci numa_node=$(cat "/sys/class/net/$net/device/numa_node")"
  ethtool -i "$net"
  ethtool "$net" | grep -E 'Speed|Duplex|Auto-negotiation|Link detected|Supported link modes' || true
  lspci -vv -s "$pci" | grep -E 'LnkCap:|LnkSta:' || true
  devlink dev info "pci/$pci" 2>/dev/null | head -40 || true
done
```

`devlink` and `ethtool -i` fields are driver-specific. If a field is unavailable, record that fact rather than assuming it. `LnkSta` is important: a 200G port behind a Gen3 x8 PCIe link cannot reach line rate. For dual-port tests, remember that both ports on one PCIe function share the host-side PCIe bandwidth.

Record the NUMA node for each PF. Later, pin the server and client processes to CPUs local to their respective NICs; otherwise a throughput result may describe cross-NUMA memory traffic rather than the NIC.

### 3.3 Connect the physical ports and verify the link

Connect physical port 0 directly to physical port 1 with a supported DAC cable. Use a cable known to work with the NIC under test; some high-speed direct-attach cables are directional or lane-specific. There is no switch in this topology.

If the netdevs are administratively down, bring them up briefly in the host namespace without assigning addresses:

```bash
sudo ip link set dev "$PF0_NET" up
sudo ip link set dev "$PF1_NET" up
ip -br link show "$PF0_NET" "$PF1_NET"
ip -s link show dev "$PF0_NET"
ip -s link show dev "$PF1_NET"
```

Then inspect the RDMA port state and speed:

```bash
rdma link show
ibv_devinfo -d "$RDMA0"
ibv_devinfo -d "$RDMA1"
```

For each device, record:

- `link_layer` (`Ethernet` in this lab)
- `state` (`PORT_ACTIVE` expected)
- `phys_state` (`LINK_UP` expected)
- `active_mtu`
- `active_speed` and `active_width`, if reported
- MAC and RDMA port counters before any traffic

Cable and link checks:

```bash
for net in "$PF0_NET" "$PF1_NET"; do
  echo "===== $net ====="
  ethtool "$net" | grep -E 'Speed|Duplex|Link detected' || true
  ethtool -m "$net" 2>/dev/null | head -30 || true
  ethtool -S "$net" 2>/dev/null || true
done
```

A DAC may not expose diagnostic pages through `ethtool -m`; that is normal. If the link does not come up, stop here and see [Troubleshooting](#11-troubleshooting). Do not proceed with RDMA tests on a port that is administratively up but has no carrier.

> **InfiniBand variant:** If `link_layer` is `InfiniBand` rather than `Ethernet`, the physical link and verbs path are different. InfiniBand normally needs a subnet manager, including on a direct link; IP addressing may be absent or provided by IPoIB; and GIDs are not IPv4-mapped RoCEv2 GIDs. Use this tutorial for the verbs/perftest methodology, but replace the IP/GID, DCB, and PFC sections with the InfiniBand equivalents.

### 3.4 Verify SR-IOV capability, then leave VFs disabled

Before moving the PFs, confirm that both report SR-IOV capability and inspect the current VF count:

```bash
for pf in "$PF0_PCI" "$PF1_PCI"; do
  echo "===== $pf ====="
  printf 'sriov_totalvfs: '
  cat "/sys/bus/pci/devices/$pf/sriov_totalvfs" 2>&1 || true
  printf 'sriov_numvfs:   '
  cat "/sys/bus/pci/devices/$pf/sriov_numvfs" 2>&1 || true
done
```

A positive `sriov_totalvfs` on both PFs is the expected baseline. If either file is missing or the kernel returns an error, the PF driver or firmware is not exposing SR-IOV; record the exact error and driver version.

Optionally prove that VF creation works on this driver while the PF is still in the root namespace:

```bash
# Only do this if sriov_numvfs is currently 0.
printf '1\n' | sudo tee "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
ls -l "/sys/bus/pci/devices/$PF0_PCI"/virtfn* 2>/dev/null || true
for vf in "/sys/bus/pci/devices/$PF0_PCI"/virtfn*; do
  [ -e "$vf" ] || continue
  basename "$(readlink -f "$vf")"
done
rdma link show

# Return to zero before continuing.
printf '0\n' | sudo tee "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
```

Repeat the optional create/inspect/remove sequence for `$PF1_PCI` if you want to confirm VF creation on both functions. If your driver rejects changing the count while VFs are already assigned or while the PF is in a namespace, expect to perform VF work in a separate boot session with VFs disabled at startup. Do not try to force a nonzero-to-nonzero count change; on many drivers the sequence is `0` first, then the desired count.

**Leave `sriov_numvfs` at `0` on both PFs before Section 4.** This keeps the PF movement deterministic and avoids leaving VF netdevs or VF RDMA devices in an ambiguous namespace. VF creation is covered in detail in [Section 8](#8-sr-iov-and-virtualization).

### 3.5 Baseline record

At this point, save a short baseline record (in a file or ticket) containing:

| Item | Example / source |
|---|---|
| Kernel, OS, driver, firmware | `uname -a`, `ethtool -i`, vendor tool |
| PF PCI addresses and netdevs | `lspci`, sysfs mapping |
| RDMA devices and port state | `rdma link show`, `ibv_devinfo` |
| PCIe link speed and width | `lspci -vv`, `LnkSta` |
| NUMA nodes | `/sys/class/net/*/device/numa_node` |
| Cable type and negotiated speed | physical label, `ethtool` |
| SR-IOV total VFs per PF | `sriov_totalvfs` |
| Initial link/port counters | `ethtool -S`, `rdma statistic show` |
| Namespace mode | `rdma system show` |

---

## 4. Confine the PFs to RDMA Network Namespaces

The objective is two isolated IP stacks, each with one physical PF interface and its matching RDMA device:

| Namespace | Netdev | IPv4 address | RDMA device | Route |
|---|---|---|---|---|
| `rdma-p0` | `$PF0_NET` | `10.10.0.11/24` | `$RDMA0` | connected `10.10.0.0/24` only |
| `rdma-p1` | `$PF1_NET` | `10.10.0.12/24` | `$RDMA1` | connected `10.10.0.0/24` only |

Do not add a default route in either namespace. The lab traffic must match the connected route and leave through the PF.

### 4.1 Enable RDMA exclusive namespace mode

In exclusive mode, an RDMA device is visible only in the network namespace that owns it. In shared mode, RDMA devices remain visible across namespaces and a namespace-local verbs test is much harder to reason about.

```bash
rdma system show
sudo rdma system set netns exclusive
rdma system show
```

The second command should report `netns exclusive`. If it fails with `EBUSY`, an existing network namespace or RDMA device is preventing the runtime switch. The cleanest fix is a reboot on this dedicated host, followed by switching mode before creating any namespaces or moving devices.

To make exclusive mode persistent across reboots, use the `ib_core` module option and rebuild the initramfs:

```bash
# Run on the dedicated test host only.
printf 'options ib_core netns_mode=0\n' | sudo tee /etc/modprobe.d/ib-core-netns.conf

# Debian/Ubuntu:
sudo update-initramfs -u -k all

# RHEL/Fedora/Rocky (if using dracut):
sudo dracut -f

sudo reboot
```

After reboot, verify `rdma system show` again. `netns_mode=0` selects exclusive mode; `netns_mode=1` is shared mode. Do not try to unload `ib_core` while RDMA devices are in use. If persistent mode is not wanted, skip the modprobe file and run `rdma system set netns exclusive` after each boot.

### 4.2 Clear the PFs in the root namespace

Before moving a netdev, make sure it has no addresses, routes, or VFs that you need to preserve.

```bash
# Double-check the names before flushing anything.
ip -br addr show "$PF0_NET" "$PF1_NET"

# VFs must be zero for the clean PF-only setup.
cat "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
cat "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs"

sudo ip link set dev "$PF0_NET" down
sudo ip link set dev "$PF1_NET" down
sudo ip addr flush dev "$PF0_NET"
sudo ip addr flush dev "$PF1_NET"
```

If any VF count is nonzero, disable VFs only after stopping VMs or processes using them; do not flush a management interface by mistake.

### 4.3 Create namespaces and move the devices

Move the netdev first, then move its RDMA device into the same namespace. This is the ordering used by RDMA CNI-style tooling and keeps the netdev association straightforward. Both objects must end up in the same namespace.

```bash
sudo ip netns add "$NS0"
sudo ip netns add "$NS1"

# Optional: make the namespace names easier to inspect from shell prompts.
sudo ip netns exec "$NS0" ip link set lo up
sudo ip netns exec "$NS1" ip link set lo up

# Netdev first.
sudo ip link set dev "$PF0_NET" netns "$NS0"
sudo ip link set dev "$PF1_NET" netns "$NS1"

# RDMA device second.
sudo rdma dev set "$RDMA0" netns "$NS0"
sudo rdma dev set "$RDMA1" netns "$NS1"
```

If `rdma dev set` fails, verify that `rdma system show` says `netns exclusive`, the RDMA device name is still correct, and the target namespace exists. Do not delete a namespace to "clean up" an RDMA device before understanding where the RDMA device is; in exclusive mode, a namespace teardown does not reliably return an RDMA device to the initial namespace on all kernels. Move it explicitly (see [Section 13](#13-cleanup-and-restore)).

### 4.4 Configure addresses and verify isolation

```bash
# Use a known baseline MTU on both ends. Keep the same value on both ports.
sudo ip -n "$NS0" link set dev "$PF0_NET" mtu 1500
sudo ip -n "$NS1" link set dev "$PF1_NET" mtu 1500

sudo ip -n "$NS0" addr add "$LAB0/24" dev "$PF0_NET"
sudo ip -n "$NS1" addr add "$LAB1/24" dev "$PF1_NET"

sudo ip -n "$NS0" link set dev "$PF0_NET" up
sudo ip -n "$NS1" link set dev "$PF1_NET" up
```

Verify that each namespace sees only its own interface and RDMA device, and that the root namespace no longer sees the lab RDMA devices:

```bash
ip netns list
ip -n "$NS0" -br addr
ip -n "$NS1" -br addr

echo "--- $NS0 RDMA ---"
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS0" ibv_devices

echo "--- $NS1 RDMA ---"
sudo ip netns exec "$NS1" rdma link show
sudo ip netns exec "$NS1" ibv_devices

echo "--- root namespace RDMA (lab devices should be absent) ---"
rdma link show
ibv_devices
```

If the root namespace still lists `$RDMA0` or `$RDMA1`, do not proceed: check `rdma system show`, repeat the `rdma dev set ... netns` command, and confirm the namespace name. If both lab RDMA devices appear inside a single namespace, they were moved incorrectly.

Check routing before running RDMA tests. Each namespace must resolve the peer through its own physical interface, never through loopback or a host-local route:

```bash
sudo ip -n "$NS0" route show
sudo ip -n "$NS1" route show
sudo ip -n "$NS0" route get "$LAB1"
sudo ip -n "$NS1" route get "$LAB0"
```

Expected output resembles:

```text
10.10.0.12 dev enp175s0f0np0 src 10.10.0.11
10.10.0.11 dev enp175s0f1np1 src 10.10.0.12
```

There must be no default route in either namespace unless your lab plan explicitly requires one. The connected route to `10.10.0.0/24` is sufficient and avoids leaking test traffic through management.

Test basic L2/L3 reachability. This exercises the normal netdev path, not RDMA, but it populates ARP/neighbor entries that RDMA CM will also need:

```bash
sudo ip netns exec "$NS0" ping -c 3 -W 2 "$LAB1"
sudo ip netns exec "$NS1" ping -c 3 -W 2 "$LAB0"

# Inspect resolved neighbors.
sudo ip -n "$NS0" neigh show dev "$PF0_NET"
sudo ip -n "$NS1" neigh show dev "$PF1_NET"

# Confirm counters move on both ports.
sudo ip -n "$NS0" -s link show dev "$PF0_NET"
sudo ip -n "$NS1" -s link show dev "$PF1_NET"
```

Keep IPv6 enabled on the lab interfaces. RoCEv2 uses an IPv4-mapped GID, but the RDMA stack and neighbor machinery may expect IPv6 to remain available. Do not disable IPv6 globally inside the namespace to "simplify" the setup.

If ping fails:

1. Confirm both links report carrier and `PORT_ACTIVE`.
2. Confirm both addresses are `/24` in the same subnet.
3. Confirm `ip -n ... route get` shows the PF netdev.
4. Confirm no nftables/iptables rules inside the namespace block ICMP or ARP; start with an empty ruleset.
5. Inspect `ip -s link` and `ethtool -S` on both sides to see whether frames leave one side and arrive on the other.

### 4.5 Repeatable bring-up script

Network namespaces, addresses, and RDMA device placement do not survive a reboot. The following one-shot script captures the setup after the hardware baseline and exclusive-mode configuration. Edit the variables, save it as `/usr/local/sbin/rdma-nic-lab-up.sh`, and run it as root on a clean boot (or after [Section 13](#13-cleanup-and-restore)). It deliberately refuses to run if namespaces already exist or VFs are enabled.

```bash
#!/usr/bin/env bash
set -euo pipefail

# Edit these values for the host under test.
PF0_PCI=0000:af:00.0
PF1_PCI=0000:b1:00.0
PF0_NET=enp175s0f0np0
PF1_NET=enp175s0f1np1
RDMA0=mlx5_0
RDMA1=mlx5_1
NS0=rdma-p0
NS1=rdma-p1
LAB0=10.10.0.11
LAB1=10.10.0.12

if [[ $EUID -ne 0 ]]; then
  echo "Run as root." >&2
  exit 1
fi

if ! rdma system show | grep -q 'netns exclusive'; then
  echo "RDMA namespace mode is not exclusive; set it before running this script." >&2
  exit 1
fi

for pf in "$PF0_PCI" "$PF1_PCI"; do
  if [[ "$(cat "/sys/bus/pci/devices/$pf/sriov_numvfs")" != "0" ]]; then
    echo "VFs are enabled on $pf; disable them before moving the PFs." >&2
    exit 1
  fi
done

for ns in "$NS0" "$NS1"; do
  if ip netns list | awk '{print $1}' | grep -qx "$ns"; then
    echo "Namespace $ns already exists; refusing to modify it." >&2
    exit 1
  fi
done

ip netns add "$NS0"
ip netns add "$NS1"
ip netns exec "$NS0" ip link set lo up
ip netns exec "$NS1" ip link set lo up

ip link set dev "$PF0_NET" down
ip link set dev "$PF1_NET" down
ip addr flush dev "$PF0_NET"
ip addr flush dev "$PF1_NET"

ip link set dev "$PF0_NET" netns "$NS0"
ip link set dev "$PF1_NET" netns "$NS1"
rdma dev set "$RDMA0" netns "$NS0"
rdma dev set "$RDMA1" netns "$NS1"

ip -n "$NS0" link set dev "$PF0_NET" mtu 1500
ip -n "$NS1" link set dev "$PF1_NET" mtu 1500
ip -n "$NS0" addr add "$LAB0/24" dev "$PF0_NET"
ip -n "$NS1" addr add "$LAB1/24" dev "$PF1_NET"
ip -n "$NS0" link set dev "$PF0_NET" up
ip -n "$NS1" link set dev "$PF1_NET" up

echo "Bring-up complete. Run verification commands from Section 4.4."
```

Do not make this script idempotent without adding explicit checks for partial failures; a half-moved PF is worse than a failed bring-up. If a step fails, inspect the current state before retrying.

---

## 5. Verify RDMA, Select GIDs, and Run Functional Tests

Now confirm that the RDMA devices moved correctly, select the RoCEv2 GIDs explicitly, and run CM and verbs tests before measuring performance.

### 5.1 Verify port and RDMA device state inside each namespace

```bash
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS0" ibv_devinfo -d "$RDMA0"

sudo ip netns exec "$NS1" rdma link show
sudo ip netns exec "$NS1" ibv_devinfo -d "$RDMA1"

sudo ip -n "$NS0" -s link show dev "$PF0_NET"
sudo ip -n "$NS1" -s link show dev "$PF1_NET"
```

Confirm in each namespace:

- The expected RDMA device is present and no other lab RDMA device is present.
- `state` is `PORT_ACTIVE` and `phys_state` is `LINK_UP`.
- `link_layer` is `Ethernet` for RoCEv2.
- `active_mtu` is the value you expect for the current netdev MTU.
- The netdev is `UP` with carrier and the correct IPv4 address.

If the interface is `UP` but the RDMA port is not active, return to the link checks in Section 3. Do not start perftest against a down port; it will fail in ways that look like a verbs bug.

### 5.2 Discover the RoCEv2 GID index

RoCEv2 uses an IPv4-mapped IPv6 GID. For `10.10.0.11` the mapped form ends in `0a0a:000b`; for `10.10.0.12` it ends in `0a0a:000c`. The GID index is **not guaranteed to be `1`**, and it can change after a reboot, namespace move, address change, VLAN change, or MTU change. Always rediscover it in the namespace where the process will run.

The sysfs GID table can be printed without any vendor-specific tools:

```bash
sudo ip netns exec "$NS0" bash -c '
  dev=$1; port=$2
  base=/sys/class/infiniband/$dev/ports/$port
  for g in "$base"/gids/*; do
    idx=${g##*/}
    printf "%2s  gid=%-39s  type=%-10s  netdev=%s\n" \
      "$idx" "$(cat "$g")" \
      "$(cat "$base/gid_attrs/types/$idx" 2>/dev/null)" \
      "$(cat "$base/gid_attrs/ndevs/$idx" 2>/dev/null)"
  done
' _ "$RDMA0" 1

sudo ip netns exec "$NS1" bash -c '
  dev=$1; port=$2
  base=/sys/class/infiniband/$dev/ports/$port
  for g in "$base"/gids/*; do
    idx=${g##*/}
    printf "%2s  gid=%-39s  type=%-10s  netdev=%s\n" \
      "$idx" "$(cat "$g")" \
      "$(cat "$base/gid_attrs/types/$idx" 2>/dev/null)" \
      "$(cat "$base/gid_attrs/ndevs/$idx" 2>/dev/null)"
  done
' _ "$RDMA1" 1
```

Some rdma-core installations also provide `show_gids`, which prints similar information. If it is available, `sudo ip netns exec "$NS0" show_gids` is a convenient cross-check; do not depend on it being installed.

Look for a row that satisfies all of these conditions:

| Field | Required value for this lab |
|---|---|
| GID | IPv4-mapped form of the namespace's address (`...:ffff:0a0a:000b` for `.11`, `...:ffff:0a0a:000c` for `.12`) |
| Type | RoCEv2 (may be printed as `RoCE v2` or `RoCEv2`) |
| Netdev | The PF interface in that namespace (`$PF0_NET` or `$PF1_NET`) |
| Index | Whatever index the table reports; export it as `GID0` or `GID1` |

Avoid selecting:

- A link-local `fe80::` GID
- A RoCEv1 GID
- A GID attached to a VLAN or management netdev
- A GID learned from a different address in the same subnet

Set the discovered indexes for the current session:

```bash
# Example values only; replace each with the index printed in its table above.
export GID0=3
export GID1=5
```

Because the GID table can change, scripts should re-run the lookup and select by **address, type, and netdev**, not by a hard-coded index.

> **InfiniBand variant:** An InfiniBand port does not have an IPv4-mapped RoCEv2 GID. Use the GID assigned to the port by the subnet manager and configure IPoIB if you need IP-based RDMA CM addressing. A direct-cable InfiniBand setup also needs a subnet manager; verify that first with `ibstat`/`ibportstate` before following the RoCEv2 examples.

### 5.3 RDMA CM smoke test with `rping`

`rping` uses `librdmacm` and validates address resolution, connection establishment, and a simple send/recv exchange. Start the server in `rdma-p1`:

```bash
sudo ip netns exec "$NS1" rping -s -a "$LAB1" -v
```

In a second terminal, run the client in `rdma-p0`:

```bash
sudo ip netns exec "$NS0" rping -c -a "$LAB1" -C 10 -V -v
```

The client should report ping data round trips and exit after ten exchanges. `-V` enables payload validation. The `rping` server listens on RDMA CM port 7174 by default (`-p` changes it), while perftest's TCP control connection defaults to port 18515. Stop the `rping` server with Ctrl-C when the test is complete so it does not remain as a stray process, and use distinct ports if you intentionally run `rping` and perftest servers concurrently.

If `rping` fails while ping succeeds, the likely causes are a GID/CM mapping problem, a firewall rule inside the namespace, or the RDMA device not actually being in the same namespace as the netdev. See [Troubleshooting](#11-troubleshooting).

### 5.4 Explicit-GID verbs smoke tests with perftest

Perftest without `-R` exchanges QP parameters over a TCP control connection and uses the GID specified by `-x` for the local QP. It also works without RDMA CM, which makes it a useful cross-check of the verbs data path. The server and client must use the same test options; the local GID index is an exception because each side selects its own local GID. Start the server in `rdma-p1`:

```bash
sudo ip netns exec "$NS1" \
  ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 65536 -n 2000 -q 1 --report_gbits
```

Then run the client in `rdma-p0`, passing the server's namespace IP as the last argument:

```bash
sudo ip netns exec "$NS0" \
  ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 65536 -n 2000 -q 1 --report_gbits "$LAB1"
```

A successful run reports bandwidth, message rate, and completion counts. The process must run **inside** the namespace so that `-d "$RDMA0"` resolves to the RDMA device in that namespace and the TCP control connection uses the lab netdev.

Repeat the functional pair with the other verbs:

| Test | What it exercises |
|---|---|
| `ib_write_bw` | One-sided RDMA Write |
| `ib_read_bw` | One-sided RDMA Read |
| `ib_send_bw` | Two-sided Send/Receive |
| `ib_write_lat` | Write latency, small messages |
| `ib_send_lat` | Send/Receive latency, small messages |

For example, change only the tool name in the server/client commands above:

```bash
# Server in rdma-p1
sudo ip netns exec "$NS1" \
  ib_send_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 4096 -n 5000 -q 1 --report_gbits

# Client in rdma-p0
sudo ip netns exec "$NS0" \
  ib_send_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 4096 -n 5000 -q 1 --report_gbits "$LAB1"
```

Run the tests in both directions (swap which namespace is server) before declaring the basic path healthy. Some NICs or drivers behave differently for a port acting as requester versus responder.

### 5.5 RDMA CM path with perftest

Once the explicit-GID tests pass, verify the RDMA CM path with perftest as well. With `-R`, perftest asks `rdma_cm` to resolve the destination IP and establish the QP; it should select the GID associated with the lab netdev automatically. Do not assume `-x` forces the GID in CM mode.

Server in `rdma-p1`:

```bash
sudo ip netns exec "$NS1" \
  ib_write_bw -d "$RDMA1" -i 1 -R \
  -s 65536 -n 2000 -q 1 --report_gbits
```

Client in `rdma-p0`:

```bash
sudo ip netns exec "$NS0" \
  ib_write_bw -d "$RDMA0" -i 1 -R \
  -s 65536 -n 2000 -q 1 --report_gbits "$LAB1"
```

If both this and the explicit-GID test pass, you have covered both the CM control path and a manually selected RoCEv2 GID. If `-R` fails while `-x` succeeds, debug RDMA CM and address resolution rather than blaming the verbs data path.

### 5.6 Data integrity and repeatability

Bandwidth counters alone do not prove that payload bytes arrived correctly. Use a data-checking option when your perftest version supports it:

```bash
# Check whether this perftest build supports payload validation.
ib_write_bw --help 2>&1 | grep -E -- '--data_validation|data validation' || true
```

If supported, run a small transfer with validation enabled on **both** server and client:

```bash
# Server in rdma-p1
sudo ip netns exec "$NS1" \
  ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 4096 -n 5000 --data_validation

# Client in rdma-p0
sudo ip netns exec "$NS0" \
  ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 4096 -n 5000 --data_validation "$LAB1"
```

Older perftest builds may not have `--data_validation`. If the option is absent, do not assume a normal bandwidth run verified payload contents; record the perftest version and use `rping -V` plus a verbs-level integrity test compiled against the system `rdma-core` libraries.

Finish the functional phase with these checks:

- `rping` succeeds repeatedly, including after stopping and restarting the server.
- `ib_write_bw`, `ib_read_bw`, and `ib_send_bw` all succeed in both directions.
- Both the explicit-GID and `-R` paths work.
- Data validation passes, or the limitation is explicitly documented.
- No unexpected error counter increments appear in `rdma statistic`, `ethtool -S`, or the kernel log.

---

## 6. Performance Evaluation Methodology

The goal is not to find one impressive peak number. It is to characterize the NIC repeatably enough that a driver or firmware change can be judged, and to separate NIC limits from PCIe, CPU, NUMA, and test-tool limits.

### 6.1 Establish a controlled baseline

For the first baseline, keep the system as close to stock as practical and record the settings. Then, if you tune, treat the tuned settings as a separate experiment.

Record or set the following:

```bash
# CPU topology and NUMA nodes.
lscpu
numactl -H 2>/dev/null || true

# NIC NUMA nodes (PCI sysfs still works while netdevs are in namespaces).
cat "/sys/bus/pci/devices/$PF0_PCI/numa_node"
cat "/sys/bus/pci/devices/$PF1_PCI/numa_node"

# PCIe link state for both PFs.
lspci -vv -s "$PF0_PCI" | grep -E 'LnkCap:|LnkSta:'
lspci -vv -s "$PF1_PCI" | grep -E 'LnkCap:|LnkSta:'

# CPU frequency policy (record before changing anything).
cpupower frequency-info 2>/dev/null | head -40 || true
```

Export convenient CPU/node values for the examples. Choose one CPU local to each PF's NUMA node, and prefer distinct physical cores, not two hyperthreads on the same core.

```bash
# Examples only: replace with CPUs from lscpu/numactl on your host.
export CPU0=2
export CPU1=4
export NODE0=0
export NODE1=0
```

If a PF reports `numa_node=-1`, do not pass `--membind=-1` to `numactl`; omit `numactl` and pin only with `taskset`, or choose an explicit node from the host topology.

Useful controls, in order of preference:

- Pin the server process to a CPU local to the server's PF and the client to a CPU local to the client's PF.
- Keep the OS and management traffic off those CPUs where possible.
- Leave interrupt coalescing, CPU idle states, and frequency policy at their baseline for the first run; change one at a time and record the change.
- Keep the two lab namespaces free of unrelated processes and firewall rules.
- Run warm-up iterations and discard them. Report the median and range of at least three measured runs, not the single best run.

### 6.2 A sanity bandwidth run

This pair runs a one-sided RDMA Write at a large message size for 20 seconds. Start the server in `rdma-p1`:

```bash
sudo ip netns exec "$NS1" \
  numactl --membind="$NODE1" taskset -c "$CPU1" \
  ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 1048576 -D 20 -q 1 -t 128 \
  --report_gbits \
  --out_json --out_json_file=/tmp/pf1-write-srv.json
```

Then run the client in `rdma-p0`:

```bash
sudo ip netns exec "$NS0" \
  numactl --membind="$NODE0" taskset -c "$CPU0" \
  ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 1048576 -D 20 -q 1 -t 128 \
  --report_gbits \
  --out_json --out_json_file=/tmp/pf0-write-cli.json "$LAB1"
```

Both processes must use the same message size, duration, QP count, and test options. The local GID index, CPU pinning, memory binding, and output filename are intentionally per-side. The client measures and prints the unidirectional bandwidth for an RDMA Write test.

To measure the other verbs, keep the same environment and change the executable:

```bash
# On the server (rdma-p1):
ib_read_bw   -d "$RDMA1" -i 1 -x "$GID1" -s 1048576 -D 20 -q 1 -t 128 --report_gbits
ib_send_bw   -d "$RDMA1" -i 1 -x "$GID1" -s 65536   -D 20 -q 1 -t 128 --report_gbits

# On the client (rdma-p0), add "$LAB1" at the end and use the client's GID:
ib_read_bw   -d "$RDMA0" -i 1 -x "$GID0" -s 1048576 -D 20 -q 1 -t 128 --report_gbits "$LAB1"
ib_send_bw   -d "$RDMA0" -i 1 -x "$GID0" -s 65536   -D 20 -q 1 -t 128 --report_gbits "$LAB1"
```

The `--out_json_file` paths are on the host filesystem (namespaces do not isolate the filesystem), so choose distinct filenames for each side and each run. If your perftest build supports `--cpu_util`, add it to both server and client commands to include CPU utilization in the report.

### 6.3 Measurement matrix

Do not attempt every combination of every flag. Use staged sweeps so that one independent variable changes at a time.

**Stage 1: message-size sweep, one QP, unidirectional**

- Verbs: `ib_write_bw`, `ib_read_bw`, `ib_send_bw`
- Sizes: 64 B, 256 B, 1 KiB, 4 KiB, 16 KiB, 64 KiB, 256 KiB, 1 MiB; add 4 MiB only if both sides accept it
- QPs: 1
- Tx depth: 128
- Duration: 10–20 s per point
- Direction: both `p0 -> p1` and `p1 -> p0`

This identifies the small-message message-rate regime, the transition to bandwidth-bound behavior, and any read/write asymmetry.

**Stage 2: QP and queue-depth scaling at representative sizes**

- Sizes: 64 KiB and 1 MiB
- QPs: 1, 2, 4, 8 (stop when CPU saturation or errors appear)
- Duration: 20 s
- Direction: both

More QPs can expose NIC queue or driver scaling, but a single process may also saturate one CPU. Record CPU utilization and do not interpret a flat curve as a hardware limit unless CPU and PCIe headroom are verified. If you run multiple processes, pin each to a distinct CPU and keep the total number of busy cores explicit.

**Stage 3: bidirectional and concurrent traffic**

- `ib_write_bw -b` with the same options on both sides
- Separate simultaneous client/server pairs in opposite directions

Perftest `-b` reports **bidirectional aggregate** bandwidth, which is not directly comparable to a unidirectional number. On a full-duplex link the two directions can be active at once, but on a single host they also share PCIe, memory bandwidth, and CPU. Record the aggregate and, where available, the per-direction values from the JSON output rather than assuming each direction is half the total.

**Stage 4: latency**

Latency runs use iteration counts rather than duration. For example:

```bash
# Server in rdma-p1
sudo ip netns exec "$NS1" \
  numactl --membind="$NODE1" taskset -c "$CPU1" \
  ib_write_lat -d "$RDMA1" -i 1 -x "$GID1" \
  -s 64 -n 20000 --out_json --out_json_file=/tmp/pf1-lat-srv.json

# Client in rdma-p0
sudo ip netns exec "$NS0" \
  numactl --membind="$NODE0" taskset -c "$CPU0" \
  ib_write_lat -d "$RDMA0" -i 1 -x "$GID0" \
  -s 64 -n 20000 --out_json --out_json_file=/tmp/pf0-lat-cli.json "$LAB1"
```

Repeat for sizes such as 2 B, 8 B, 64 B, 256 B, 1 KiB, and 4 KiB, and for `ib_send_lat` and `ib_read_lat`. Perftest latency tests measure round-trip time and report **half of the round trip** as one-way latency; state that convention whenever you publish a number. Report median and tail values (maximum/p99 if available), not only the minimum.

### 6.4 MTU experiments

RoCE MTU is a path property. Check the active MTU first:

```bash
sudo ip netns exec "$NS0" ibv_devinfo -d "$RDMA0" | grep -E 'active_mtu|max_mtu'
sudo ip netns exec "$NS1" ibv_devinfo -d "$RDMA1" | grep -E 'active_mtu|max_mtu'
```

To test a larger MTU, change both interfaces while no test is running, bounce both links, and verify `active_mtu` before benchmarking:

```bash
sudo ip -n "$NS0" link set dev "$PF0_NET" down
sudo ip -n "$NS1" link set dev "$PF1_NET" down
sudo ip -n "$NS0" link set dev "$PF0_NET" mtu 4200
sudo ip -n "$NS1" link set dev "$PF1_NET" mtu 4200
sudo ip -n "$NS0" link set dev "$PF0_NET" up
sudo ip -n "$NS1" link set dev "$PF1_NET" up

sleep 2
sudo ip netns exec "$NS0" ibv_devinfo -d "$RDMA0" | grep -E 'state|active_mtu|max_mtu'
sudo ip netns exec "$NS1" ibv_devinfo -d "$RDMA1" | grep -E 'state|active_mtu|max_mtu'
```

If the driver limits `active_mtu` to 1024 or 2048 despite a larger netdev MTU, record that behavior; it is a real characteristic of the driver/firmware under test. Do not pass a perftest `-m` value larger than the active MTU. A lower `-m` can be useful to quantify MTU sensitivity, but only if the QP MTU negotiation accepts it on both sides. After changing MTU, re-check GID indexes: a link reset or address change can reorder the GID table.

### 6.5 PCIe, CPU, and host bottlenecks

Before attributing a throughput ceiling to the NIC, check the rest of the path:

- **PCIe link:** `lspci -vv` `LnkSta`. Approximate one-way ceilings are roughly 63 Gbit/s for Gen3 x8, 126 Gbit/s for Gen4 x8, 252 Gbit/s for Gen4 x16, and 504 Gbit/s for Gen5 x16. These are raw link-rate ceilings, not achievable application throughput.
- **Shared PCIe:** two ports on one card share the PCIe interface. Dual-port aggregate traffic can hit the PCIe ceiling even when each port's Ethernet link is not saturated.
- **CPU:** one polling perftest process can consume a full core. Check with `mpstat -P ALL 1`, `pidstat -u -p <pid> 1`, or perftest's `--cpu_util` output if your build supports it.
- **NUMA:** confirm the process memory is on the NIC's NUMA node. Cross-node memory traffic can reduce throughput and increase latency.
- **MTU and message size:** small messages are dominated by message rate and CPU; large messages by MTU, PCIe, and memory bandwidth.
- **Link state:** verify the negotiated Ethernet speed/width and that the cable is the expected type.

Do not change IRQ affinity, coalescing, or driver flags during the baseline sweep. If you evaluate them later, record the old and new values and rerun the same matrix points.

### 6.6 What the numbers mean in a single-host lab

A single-host PF-to-PF test has different bottlenecks than a two-server benchmark:

- Traffic traverses host memory, PCIe twice, and both physical ports on the same NIC. CPU and memory contention between the two processes is unavoidable unless carefully isolated.
- `ib_write_bw` and `ib_read_bw` can stress the responder differently. A read-heavy workload may be limited by responder PCIe or memory read bandwidth.
- Bidirectional results on one host can be limited by shared PCIe, memory, or CPU before the wire is full duplex-saturated.
- Latencies include host scheduling and polling behavior. A virtualized VF test adds guest scheduling and VF/PF switching overhead.

Use this lab for **relative** comparisons under identical conditions and for finding functional or scaling bugs. Use a two-host setup for publishable absolute performance claims.

### 6.7 Experiment record

For every measured point, store:

```text
run_id:
date/time:
kernel / OS:
NIC driver + version:
NIC firmware:
perftest version:
PF0/PF1 PCI addresses and NUMA nodes:
CPU pinning and memory binding:
MTU (netdev and active_mtu):
verb / tool:
direction:
message size / QPs / tx depth / duration or iterations:
flags (bidirectional, inline, events, etc.):
JSON result files:
CPU utilization and link error counters:
notes / anomalies:
```

Keep the raw JSON, command line, and pre/post error counters together. A graph without the firmware/driver version and test options is not reproducible.

---

## 7. Dual-Port Concurrency, Link Flap, and Recovery

### 7.1 What "dual-port concurrency" means on one cable

Because port 0 and port 1 are connected to each other by one cable, they form a single bidirectional link, not two independent networks. With this topology you can test:

- Simultaneous traffic in both directions (port 0 transmitting while port 1 transmits)
- Multiple QPs and multiple processes on the same port pair
- PF and VF workloads sharing the same physical ports
- Independent control planes in the two namespaces

You cannot test:

- Port 0 connected to peer A while port 1 is connected to peer B
- Per-port independent line-rate saturation with separate far-end bottlenecks
- Active/standby or multipath failover when a port or link fails
- Switch-driven congestion, PFC, or ECN across an oversubscribed fabric

Do not configure bonding, teaming, bridging, or routing tricks to "create" a second path between the two ports. The two ports are already the two ends of the same cable; such a configuration does not add redundancy and can create loops or local-shortcut artifacts.

### 7.2 Concurrent bidirectional traffic

The simplest bidirectional test is perftest's `-b` mode. It must be passed to both sides:

```bash
# Server in rdma-p1
sudo ip netns exec "$NS1" \
  numactl --membind="$NODE1" taskset -c "$CPU1" \
  ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" -b \
  -s 65536 -D 20 -q 1 -t 128 --report_gbits

# Client in rdma-p0
sudo ip netns exec "$NS0" \
  numactl --membind="$NODE0" taskset -c "$CPU0" \
  ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" -b \
  -s 65536 -D 20 -q 1 -t 128 --report_gbits "$LAB1"
```

Remember that the `-b` figure is the **sum of both directions**. On a full-duplex Ethernet link, two directions can run at once; on a single host, PCIe and memory bandwidth are shared. Compare the bidirectional aggregate with the sum of the two unidirectional measurements, not with one unidirectional number.

For stronger concurrency, run two independent perftest pairs with different control ports. This checks that two processes can pass traffic in opposite directions through the two PFs at the same time:

```bash
# Pair A server in rdma-p1, control port 18515.
# The client in rdma-p0 will write to this server at $LAB1.
sudo ip netns exec "$NS1" \
  taskset -c "$CPU1" ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 65536 -D 20 -q 1 -t 128 -p 18515 --report_gbits

# Pair B server in rdma-p0, control port 18516.
# The client in rdma-p1 will write to this server at $LAB0.
sudo ip netns exec "$NS0" \
  taskset -c "$CPU0" ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 65536 -D 20 -q 1 -t 128 -p 18516 --report_gbits
```

Start both servers in separate terminals, then start both clients in separate terminals:

```bash
# Pair A client in rdma-p0
sudo ip netns exec "$NS0" \
  taskset -c "$CPU0" ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 65536 -D 20 -q 1 -t 128 -p 18515 --report_gbits "$LAB1"

# Pair B client in rdma-p1
sudo ip netns exec "$NS1" \
  taskset -c "$CPU1" ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 65536 -D 20 -q 1 -t 128 -p 18516 --report_gbits "$LAB0"
```

This is a **host-concurrency** test. With only two CPUs, all four processes contend for cores and the result says more about CPU scheduling than wire capacity. Record the CPU assignment, the total active cores, and per-process CPU utilization. Use additional cores and re-pin if you have them.

Measure these cases and record all of them:

1. Single unidirectional stream, `p0 -> p1`
2. Single unidirectional stream, `p1 -> p0`
3. Perftest `-b` bidirectional aggregate
4. Two independent opposite-direction processes on different control ports
5. Multiple QPs (`-q 2/4/8`) at a fixed size, with CPU utilization

### 7.3 Link flap without traffic

Start a timestamped observer in a separate terminal before flapping the link:

```bash
while true; do
  printf '%s ' "$(date +%s.%N)"
  sudo ip netns exec "$NS0" rdma link show | grep -w "$RDMA0/1" || true
  sleep 0.2
done
```

In another terminal, administratively bounce one side:

```bash
sudo ip -n "$NS0" link set dev "$PF0_NET" down
sleep 2
sudo ip -n "$NS0" link set dev "$PF0_NET" up
```

Because the ports are directly connected, bringing down `PF0_NET` should make the peer link lose carrier as well, even though `PF1_NET` remains administratively up. Observe both namespaces:

```bash
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS1" rdma link show
sudo ip -n "$NS0" -br link show dev "$PF0_NET"
sudo ip -n "$NS1" -br link show dev "$PF1_NET"
```

Then verify recovery with ping and a fresh perftest run:

```bash
sudo ip netns exec "$NS0" ping -c 3 -W 2 "$LAB1"
sudo ip netns exec "$NS1" ping -c 3 -W 2 "$LAB0"
```

Record:

- Time from `up` to carrier on each side
- Time from carrier to `PORT_ACTIVE` on each RDMA device
- Whether the peer's RDMA port went down and returned
- Any `dmesg` warnings/errors and changes in link-down/recovery counters

Some drivers keep the RDMA port `ACTIVE` briefly while Ethernet carrier is down, or bring it up more slowly. Record what the device does rather than assuming an instant state transition.

### 7.4 Link flap with traffic in flight

Start a duration-based test on both sides, for example:

```bash
# Server in rdma-p1
sudo ip netns exec "$NS1" \
  ib_write_bw -d "$RDMA1" -i 1 -x "$GID1" \
  -s 65536 -D 60 2>&1 | tee /tmp/flap-srv.log

# Client in rdma-p0
sudo ip netns exec "$NS0" \
  ib_write_bw -d "$RDMA0" -i 1 -x "$GID0" \
  -s 65536 -D 60 "$LAB1" 2>&1 | tee /tmp/flap-cli.log
```

Wait until traffic is flowing, then bounce the link or briefly unplug the DAC. Expect the in-flight test to fail, time out, or report a completion error; RDMA does not promise that an existing QP survives a link outage. Record the exact error and whether the process exits promptly or hangs. After the link recovers, stop the old processes and run a **new** perftest pair to prove the datapath works again.

Do not interpret a failed in-flight QP as a link-recovery failure. Separate the questions:

- Did the physical/RDMA link return to active?
- Did a new QP establish and pass traffic?
- Did the old QP fail cleanly with an error rather than hanging the host?

### 7.5 Physical cable pull and repeated cycles

For a carrier-loss test that exercises the actual cable and connector path, unplug the DAC at one end for 1–2 seconds and reconnect it. This can only be done manually on the test host, and connector wear is real; a handful of cycles is enough.

Repeat a short sequence such as:

1. Confirm both sides are `PORT_ACTIVE`.
2. Unplug the cable; wait 1–2 seconds.
3. Reconnect the cable; wait for both sides to become active.
4. Confirm ping succeeds and a new perftest pair passes.
5. Check `dmesg` and error counters.

Run 5–10 cycles, not hundreds. If a cycle fails to recover, stop immediately and capture state before rebooting:

```bash
sudo dmesg -T > /tmp/flap-dmesg.txt
rdma link show > /tmp/flap-rdma-root.txt
sudo ip netns exec "$NS0" rdma link show > /tmp/flap-rdma-p0.txt
sudo ip netns exec "$NS1" rdma link show > /tmp/flap-rdma-p1.txt
sudo ip netns exec "$NS0" ethtool -S "$PF0_NET" > /tmp/flap-eth-p0.txt 2>&1 || true
sudo ip netns exec "$NS1" ethtool -S "$PF1_NET" > /tmp/flap-eth-p1.txt 2>&1 || true
sudo ip netns exec "$NS0" rdma statistic show > /tmp/flap-stat-p0.txt 2>&1 || true
sudo ip netns exec "$NS1" rdma statistic show > /tmp/flap-stat-p1.txt 2>&1 || true
```

### 7.6 Recovery matrix

Test each recovery path separately so its cause and effect are clear.

| Recovery test | What it exercises | Expected behavior to verify |
|---|---|---|
| Netdev admin down/up | Software carrier loss, link debounce, port state machine | Peer sees carrier loss; both ports return to `PORT_ACTIVE`; fresh QP passes |
| DAC pull/replug | Physical link loss and retraining | Carrier drops and returns; link speed/width renegotiate; fresh QP passes |
| Link flap during traffic | Error handling for in-flight WQEs | Test fails/times out with a captured error; no host hang; fresh QP works after recovery |
| Driver unbind/rebind or module reload | Driver/firmware reinitialization | The moved netdev/RDMA objects are destroyed and recreated in the initial namespace; the lab namespaces must be rebuilt; VFs must be absent or re-created |
| PF reset (vendor-specific) | Function reset and firmware recovery | Could affect only the PF or the whole adapter; VFs and both ports may be disrupted; verify which scope applies before testing |
| Host reboot | Full cold software reset | PFs return to the initial namespace; namespaces disappear; SR-IOV and DCB settings must be checked/restored |
| VF FLR / VM restart | Virtual function reset and VM lifecycle | Host PF unaffected; VF returns to working state for the next VM or namespace; see Section 8 |

Driver reload and PF reset are disruptive and vendor-specific. Use serial/BMC access, keep management off the lab PFs, and do not perform them while a benchmark or a VM using a VF is running. Because the two PFs may share firmware, PCIe function, and reset domains, a reset targeting one PF can drop the peer port too. Record that behavior if it occurs.

### 7.7 Why this is not failover testing

A failover test requires a second path that remains available when the first fails. Here, port 0 and port 1 are the two endpoints of the only path. If either end, the cable, or the shared adapter resets, the path is gone. This lab can validate **link flap and recovery**, but not active/standby or multipath failover.

A real failover test needs two switches or independent fabric paths, two links per host, and a routing/multipath mechanism that can move traffic between ports while preserving or re-establishing RDMA connections. That is a separate setup and is outside the scope of a direct-cable lab. Document it as deferred rather than drawing conclusions from this topology.

---

## 8. SR-IOV and Virtualization

SR-IOV creates virtual functions (VFs) from each PF. A VF has its own PCI function and, on this class of NIC, usually its own netdev and RDMA device. VFs can be placed in network namespaces or assigned to VMs through VFIO.

### 8.1 Choose the right VF pair

For end-to-end testing through the physical ports, pair **a VF from PF0 with a VF from PF1**:

```text
PF0 (host driver) -- physical port 0 == DAC == physical port 1 -- PF1 (host driver)
  |
  +-- VF0 netdev/RDMA  (namespace rdma-vf0 or VM 1)
                                      VF1 netdev/RDMA  (namespace rdma-vf1 or VM 2)
```

VF0 and VF1 exchange traffic through PF0's physical port, the DAC, and PF1's physical port. This is the VF equivalent of the PF-to-PF test.

Two VFs created on the **same PF** normally communicate through the NIC's internal switching/eSwitch path, not through the external cable. That is useful for testing internal switching, isolation, and SR-IOV resource management, but it does **not** validate the physical link, PFC, ECN, or external-port behavior. Do not use a same-PF VF pair as a substitute for a cross-PF pair.

### 8.2 Recommended VF session order

For deterministic results on an in-development NIC, run the namespace-based VF tests in a **separate boot session**:

1. Boot with the PFs in the initial namespace, no lab IP addresses, and `sriov_numvfs=0`.
2. Set RDMA namespace mode to `exclusive` (or confirm it is already persistent) before moving any RDMA device.
3. Create one VF on each PF.
4. Move VF0 and its RDMA device to `rdma-vf0`, and VF1 and its RDMA device to `rdma-vf1`.
5. Run traffic between the VF namespaces.

This avoids depending on whether a particular driver supports creating VFs while the PF netdev and RDMA device are already in non-initial namespaces. If you have just completed [Section 7](#7-dual-port-concurrency-link-flap-and-recovery), reboot to reset the host cleanly or run the PF teardown in [Section 13](#13-cleanup-and-restore) before starting the VF session.

If your driver does support creating VFs while the PFs remain in `rdma-p0`/`rdma-p1`, you can try the PCI-sysfs creation commands below in that state. Locate every new VF netdev and RDMA device explicitly afterward, and do not assume where the driver placed them. If the write fails or the VFs do not appear, use the clean VF session instead of forcing a PF reset.

Set the VF-specific variables:

```bash
export VF0_PCI=0000:af:00.1      # example: virtfn0 under PF0_PCI
export VF1_PCI=0000:b1:00.1      # example: virtfn0 under PF1_PCI
export VF0_NET=enp175s0f0v0      # example: VF netdev for VF0
export VF1_NET=enp175s0f1v0      # example: VF netdev for VF1
export VF0_RDMA=mlx5_2           # example: VF RDMA device for VF0
export VF1_RDMA=mlx5_3           # example: VF RDMA device for VF1
export VF_NS0=rdma-vf0
export VF_NS1=rdma-vf1
export VF_LAB0=10.20.0.21
export VF_LAB1=10.20.0.22
```

The VF addresses are discovered below; the values above are examples only. VF RDMA device numbers are not guaranteed to follow PF numbers.

### 8.3 Create one VF per PF and map the devices

Create VFs through the PCI sysfs path, which works regardless of netdev naming:

```bash
# Verify the starting point.
cat "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
cat "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs"
cat "/sys/bus/pci/devices/$PF0_PCI/sriov_totalvfs"
cat "/sys/bus/pci/devices/$PF1_PCI/sriov_totalvfs"

# If count is not zero, disable VFs first, then create one per PF.
printf '0\n' | sudo tee "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs" >/dev/null
printf '0\n' | sudo tee "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs" >/dev/null
printf '1\n' | sudo tee "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
printf '1\n' | sudo tee "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs"
sleep 2
```

If a write fails with `EINVAL`, `EBUSY`, or `EOPNOTSUPP`, record the error and inspect `dmesg` and `lspci -nnk` for the PF. Some drivers require the PF netdev to be administratively up (with no IP address) before VFs can be created; try that only if the driver documents it, and record the state. If VF creation still fails, this is a driver/firmware finding for the evaluation.

Map the VF PCI addresses to their netdevs and RDMA devices:

```bash
for pf in "$PF0_PCI" "$PF1_PCI"; do
  echo "===== VFs under $pf ====="
  for vf in "/sys/bus/pci/devices/$pf"/virtfn*; do
    [ -e "$vf" ] || continue
    vf_pci=$(basename "$(readlink -f "$vf")")
    echo "VF PCI: $vf_pci"
    if [ -e "/sys/bus/pci/devices/$vf_pci/driver" ]; then
      printf '  driver: %s\n' "$(basename "$(readlink -f "/sys/bus/pci/devices/$vf_pci/driver")")"
    else
      printf '  driver: (unbound)\n'
    fi
    printf '  netdev(s): '
    ls -1 "/sys/bus/pci/devices/$vf_pci/net" 2>/dev/null | tr '\n' ' ' || true
    echo
  done
done

rdma link show
ibdev2netdev -v 2>/dev/null || true
ip -br link
ls /sys/class/infiniband
```

From this output, export the real `VF0_PCI`, `VF1_PCI`, `VF0_NET`, `VF1_NET`, `VF0_RDMA`, and `VF1_RDMA`. Confirm that:

- Each VF is a separate PCI function under the expected PF (`virtfn0` under PF0, `virtfn0` under PF1).
- Each VF has a netdev bound to the host VF driver and appears in the initial namespace.
- Each VF has an RDMA device, if RDMA VFs are supported by this driver/firmware.
- The VF link state is not yet expected to be active: a VF netdev is commonly `DOWN` until it is moved, configured, and brought up.

If a VF has the same MAC address or an invalid all-zero MAC, assign a unique locally administered MAC before bringing it up. Prefer configuring it through the VF's netdev inside its namespace (or through the PF's VF MAC setting in the initial namespace) and record the assigned address.

### 8.4 Move VFs to dedicated namespaces

Keep the VFs separate from the PF namespaces. Each VF namespace gets only its VF netdev and VF RDMA device.

```bash
sudo ip netns add "$VF_NS0"
sudo ip netns add "$VF_NS1"
sudo ip netns exec "$VF_NS0" ip link set lo up
sudo ip netns exec "$VF_NS1" ip link set lo up

# Ensure the VF netdevs are down before moving them.
sudo ip link set dev "$VF0_NET" down
sudo ip link set dev "$VF1_NET" down

# Move netdev, then its RDMA device.
sudo ip link set dev "$VF0_NET" netns "$VF_NS0"
sudo rdma dev set "$VF0_RDMA" netns "$VF_NS0"
sudo ip link set dev "$VF1_NET" netns "$VF_NS1"
sudo rdma dev set "$VF1_RDMA" netns "$VF_NS1"

# Configure the VF lab interfaces.
sudo ip -n "$VF_NS0" link set dev "$VF0_NET" mtu 1500
sudo ip -n "$VF_NS1" link set dev "$VF1_NET" mtu 1500
sudo ip -n "$VF_NS0" addr add "$VF_LAB0/24" dev "$VF0_NET"
sudo ip -n "$VF_NS1" addr add "$VF_LAB1/24" dev "$VF1_NET"
sudo ip -n "$VF_NS0" link set dev "$VF0_NET" up
sudo ip -n "$VF_NS1" link set dev "$VF1_NET" up
```

Verify namespace visibility and addressing:

```bash
sudo ip netns exec "$VF_NS0" rdma link show
sudo ip netns exec "$VF_NS0" ibv_devices
sudo ip netns exec "$VF_NS1" rdma link show
sudo ip netns exec "$VF_NS1" ibv_devices

sudo ip -n "$VF_NS0" -br addr
sudo ip -n "$VF_NS1" -br addr
sudo ip -n "$VF_NS0" route get "$VF_LAB1"
sudo ip -n "$VF_NS1" route get "$VF_LAB0"
```

Expect each VF namespace to see only its own VF RDMA device and to route the peer through its VF netdev. The PF netdevs remain in the initial namespace, without lab IP addresses.

Bring the VF links up before checking `PORT_ACTIVE`. If a VF stays `NO-CARRIER` or its RDMA port stays down:

1. Confirm the physical cable link is up at the PF/port level.
2. Confirm the VF netdev is administratively up.
3. Check `ip link show dev "$PF0_NET"` and `ip link show dev "$PF1_NET"` in the initial namespace. Some drivers require the PF netdev to be administratively up for VF carrier; if so, bring the PF up without assigning an IP address, and record that requirement.
4. Check whether the VF's link-state policy is disabled (`ip link set dev "$PF0_NET" vf 0 state enable` is driver-dependent and manipulates the VF; use it only when the driver documents it).
5. Inspect `dmesg`, `ethtool -S`, and the VF/PF driver versions.

Test VF reachability and prove that cross-PF traffic uses the cable:

```bash
sudo ip netns exec "$VF_NS0" ping -c 3 -W 2 "$VF_LAB1"
sudo ip netns exec "$VF_NS1" ping -c 3 -W 2 "$VF_LAB0"

# Observe counters on the physical ports (PF side) while traffic runs.
sudo ip netns exec "$VF_NS0" rdma statistic show link "$VF0_RDMA/1" 2>/dev/null || true
sudo ip netns exec "$VF_NS1" rdma statistic show link "$VF1_RDMA/1" 2>/dev/null || true
```

**Cable-pull check:** if cross-PF VF ping still succeeds with the DAC unplugged, traffic is taking an internal path instead of the external ports. That is an important topology finding; do not mark the VF test as a physical-link test until it is explained. For a same-PF VF pair, ping succeeding with the cable unplugged is expected because the path is internal.

### 8.5 VF GID selection and functional tests

Discover the VF GIDs exactly as in Section 5, inside each VF namespace:

```bash
sudo ip netns exec "$VF_NS0" bash -c '
  dev=$1; port=$2
  base=/sys/class/infiniband/$dev/ports/$port
  for g in "$base"/gids/*; do
    idx=${g##*/}
    printf "%2s  gid=%-39s  type=%-10s  netdev=%s\n" \
      "$idx" "$(cat "$g")" \
      "$(cat "$base/gid_attrs/types/$idx" 2>/dev/null)" \
      "$(cat "$base/gid_attrs/ndevs/$idx" 2>/dev/null)"
  done
' _ "$VF0_RDMA" 1

sudo ip netns exec "$VF_NS1" bash -c '
  dev=$1; port=$2
  base=/sys/class/infiniband/$dev/ports/$port
  for g in "$base"/gids/*; do
    idx=${g##*/}
    printf "%2s  gid=%-39s  type=%-10s  netdev=%s\n" \
      "$idx" "$(cat "$g")" \
      "$(cat "$base/gid_attrs/types/$idx" 2>/dev/null)" \
      "$(cat "$base/gid_attrs/ndevs/$idx" 2>/dev/null)"
  done
' _ "$VF1_RDMA" 1
```

Select the RoCEv2 GID whose netdev is the VF netdev and whose IPv4-mapped address matches the VF lab IP. For reference:

- `10.20.0.21` maps to the suffix `0a14:0015`
- `10.20.0.22` maps to the suffix `0a14:0016`

Export the discovered indexes:

```bash
# Example values only; replace each with the index printed in its table above.
export VF_GID0=3
export VF_GID1=5
```

Run `rping` across the VF pair:

```bash
# Server in rdma-vf1
sudo ip netns exec "$VF_NS1" rping -s -a "$VF_LAB1" -v

# Client in rdma-vf0
sudo ip netns exec "$VF_NS0" rping -c -a "$VF_LAB1" -C 10 -V -v
```

Run the explicit-GID VF verbs test:

```bash
# Server in rdma-vf1
sudo ip netns exec "$VF_NS1" \
  ib_write_bw -d "$VF1_RDMA" -i 1 -x "$VF_GID1" \
  -s 65536 -n 2000 -q 1 --report_gbits

# Client in rdma-vf0
sudo ip netns exec "$VF_NS0" \
  ib_write_bw -d "$VF0_RDMA" -i 1 -x "$VF_GID0" \
  -s 65536 -n 2000 -q 1 --report_gbits "$VF_LAB1"
```

Then run the same performance matrix from Section 6 against the VF pair and compare it with the PF baseline. Keep the comparison fair:

- Run the same kernel, driver, firmware, MTU, CPU/NUMA pinning, sizes, QPs, and durations.
- Record the VF MTU and `active_mtu`; some drivers restrict VF MTU or inherit PF settings.
- Check whether the VF exposes fewer capabilities than the PF (`ibv_devinfo -v`), and whether the driver applies a default VF rate limit or QoS policy.
- Do not expect VF throughput to equal PF throughput; SR-IOV adds translation and may traverse internal switch/representor paths.
- VFs on the same PF share that PF's physical port and may share internal switching bandwidth; additional VFs do not create additional wire bandwidth.

### 8.6 VFIO passthrough to KVM virtual machines

For VM testing, keep VFs out of host namespaces and assign one cross-PF VF to each VM through VFIO. Start from a clean VF session: PFs in the initial namespace, no lab IP addresses on the PFs, one VF created on each PF, and no VF currently moved to a namespace or attached to a VM. If you just completed Section 8.4, either return the VF netdevs/RDMA devices to the initial namespace and delete the VF namespaces as in Section 13.2, or reboot before continuing.

Prerequisites:

- IOMMU enabled and verified (Section 2)
- `vfio-pci` available on the host
- QEMU/KVM and libvirt installed and working
- A guest kernel, VF driver, `rdma-core`, and `perftest` compatible with the NIC under test
- Each VF in an IOMMU group that can be isolated safely

Check the IOMMU group for each VF before unbinding it:

```bash
for vf in "$VF0_PCI" "$VF1_PCI"; do
  echo "===== $vf ====="
  group=$(basename "$(readlink -f "/sys/bus/pci/devices/$vf/iommu_group")")
  echo "IOMMU group: $group"
  ls -l "/sys/kernel/iommu_groups/$group/devices/"
done
```

If a VF shares an IOMMU group with the PF, another essential device, or a device you cannot assign, do not assign the group to a guest. A VFIO group is the unit of isolation; passing through one function from a non-isolated group is unsafe or will fail.

Unbind each VF from its host driver, then bind it to `vfio-pci`:

```bash
for vf in "$VF0_PCI" "$VF1_PCI"; do
  if [ -e "/sys/bus/pci/devices/$vf/driver" ]; then
    drv=$(basename "$(readlink -f "/sys/bus/pci/devices/$vf/driver")")
    echo "Unbinding $vf from $drv"
    printf '%s\n' "$vf" | sudo tee "/sys/bus/pci/drivers/$drv/unbind"
  fi
done

sudo modprobe vfio-pci

for vf in "$VF0_PCI" "$VF1_PCI"; do
  printf 'vfio-pci\n' | sudo tee "/sys/bus/pci/devices/$vf/driver_override"
  printf '%s\n' "$vf" | sudo tee /sys/bus/pci/drivers/vfio-pci/bind
done

lspci -Dnnk -s "$VF0_PCI"
lspci -Dnnk -s "$VF1_PCI"
```

If the bind fails, inspect `lspci -Dnnk` and the host `dmesg`. Make sure IOMMU is active and the `vfio-pci` module is loaded. On kernels or configurations where `driver_override` binding does not match, the fallback is to register the VF's vendor/device ID with `vfio-pci` using `new_id` and then bind; if you use that path, record it so cleanup can remove the dynamic ID. A successful bind shows `Kernel driver in use: vfio-pci` on both VFs.

Add each VF as a PCI host device in the corresponding libvirt domain. The XML below is an example for a VF at PCI address `0000:af:00.1`; adjust the bus, slot, and function fields to the actual VF addresses. Use one VF from PF0 in VM 1 and one VF from PF1 in VM 2. Because the VFs were already bound to `vfio-pci` manually, this example uses `managed='no'` so libvirt does not try to manage the binding itself.

```xml
<hostdev mode='subsystem' type='pci' managed='no'>
  <source>
    <address domain='0x0000' bus='0xaf' slot='0x00' function='0x1'/>
  </source>
</hostdev>
```

Rough BDF-to-XML mapping: `0000:af:00.1` becomes domain `0x0000`, bus `0xaf`, slot `0x00`, function `0x1`. Each field is parsed as hexadecimal. Use one consistent binding approach: either pre-bind with `driver_override` and set `managed='no'` as shown, or skip the manual unbind/bind steps and let libvirt detach/reattach with `managed='yes'`. Record which approach you use; cleanup differs as described in Section 13.2.

Inside each guest, confirm the device arrived and the guest driver loaded:

```bash
# Run inside VM 1 and VM 2.
lspci -Dnnk
ip -br link
rdma link show
ibv_devices
ibv_devinfo
```

Then configure the guest lab interfaces. In each guest, set `VF_NET` to the VF netdev name shown by `ip -br link` (the example below uses `enp1s0`):

```bash
# VM 1
VF_NET=enp1s0
sudo ip link set dev "$VF_NET" mtu 1500
sudo ip addr add 10.20.0.21/24 dev "$VF_NET"
sudo ip link set dev "$VF_NET" up

# VM 2
VF_NET=enp1s0
sudo ip link set dev "$VF_NET" mtu 1500
sudo ip addr add 10.20.0.22/24 dev "$VF_NET"
sudo ip link set dev "$VF_NET" up
```

Keep the guest's management NIC for SSH and package installation. Do not add a default route through the VF; the VF needs only its connected `/24` route. Check the guest route:

```bash
# Inside VM 1
ip route get 10.20.0.22
ping -c 3 -W 2 10.20.0.22

# Inside VM 2
ip route get 10.20.0.21
ping -c 3 -W 2 10.20.0.21
```

Discover the RoCEv2 GIDs **inside each guest**. The host's GID indexes do not apply to the guest:

```bash
# Run inside each VM. Set GUEST_VF_RDMA to the name shown by rdma link show
# (the example below uses mlx5_0).
GUEST_VF_RDMA=mlx5_0
for g in /sys/class/infiniband/"$GUEST_VF_RDMA"/ports/1/gids/*; do
  idx=${g##*/}
  base=/sys/class/infiniband/"$GUEST_VF_RDMA"/ports/1
  printf "%2s  gid=%-39s  type=%-10s  netdev=%s\n" \
    "$idx" "$(cat "$g")" \
    "$(cat "$base/gid_attrs/types/$idx" 2>/dev/null)" \
    "$(cat "$base/gid_attrs/ndevs/$idx" 2>/dev/null)"
done
```

Select the RoCEv2 GID matching `10.20.0.21` in VM 1 and `10.20.0.22` in VM 2, and use the same `rping` and perftest commands as in Section 5, omitting `ip netns exec`:

```bash
# VM 2 server
rping -s -a 10.20.0.22 -v

# VM 1 client
rping -c -a 10.20.0.22 -C 10 -V -v
```

For bandwidth, start `ib_write_bw` on VM 2 and the client on VM 1, each using the guest's VF RDMA device, guest GID index, and the peer's VM IP. Keep the flags identical on both ends except for the local device/GID, output file, and client address.

Verify the physical path while VM traffic is running:

- On the host, `ethtool -S "$PF0_NET"` and `ethtool -S "$PF1_NET"` should show traffic counters increasing on the physical ports; in this clean VF session the PF netdevs remain in the initial namespace.
- Briefly unplugging the DAC should break cross-PF VM traffic. If it does not, the VFs are not using the external ports as expected; investigate the eSwitch/internal path before treating it as a link test.
- A same-PF VF pair will normally keep passing traffic with the cable unplugged because it is internally switched.

For fair VM performance results, record and control:

- Host and guest kernel/driver/firmware versions
- QEMU and libvirt versions
- vCPU count and pinning, guest NUMA topology, and memory backing
- Whether the VF is using interrupt moderation, multiple queues, or offloads exposed in the guest
- VF rate limits or QoS configured on the PF
- Guest `active_mtu` and GID selection

Compare in stages: host PF-to-PF, host VF-to-VF in namespaces, guest VF-to-guest VF, and optionally one host-namespace VF to one guest VF. The intermediate host-VF-to-guest-VF case helps separate guest overhead from VF overhead.

### 8.7 VF and VM recovery tests

Do not equate all reset paths. Run these separately and record what remains functional afterward:

| Action | What to verify |
|---|---|
| Guest reboot | VF returns to the same guest; RDMA device and link state recover; a new QP passes traffic |
| VM graceful shutdown/start | VF is released and reassigned cleanly; no stale netdev/RDMA state |
| VM hard destroy (`virsh destroy`) | VFIO releases the VF; after FLR/reset, the VF works in the next VM or namespace |
| Host PF link flap while VM runs | Guest observes link down/up; fresh QP works after recovery; in-flight QP error is recorded |
| PF reset / driver reload | Scope may include the whole adapter; VMs and both ports may be disrupted; recover with vendor guidance |
| Host reboot | VFs are recreated according to driver/udev policy; recreate VFs and reassign to VMs as needed |

VF FLR is normally triggered by VFIO when a VM releases the device, but the exact reset behavior depends on the device and host kernel. If a VF is wedged after a guest crash, first stop the VM (`virsh destroy`), check host `dmesg` and `lspci -nnk`, and follow vendor recovery guidance. Keep management access on a non-lab NIC.

### 8.8 What the VF tests can and cannot show

They can show:

- Whether VF creation, enumeration, and RDMA registration work on both PFs
- Whether VF netdev and RDMA devices can be isolated in namespaces and VMs
- Whether cross-PF VFs exchange data through the external physical ports
- Guest driver compatibility and relative VF performance
- VF FLR/VM lifecycle recovery

They cannot show:

- Independent bandwidth for each physical port when using VFs on the same PF
- External-link behavior from a same-PF VF pair
- Switch-based PFC/ECN/DCQCN behavior or multipath failover
- Absolute two-host VM performance on a single-host test bed

---

## 9. PFC, ECN, and Congestion Without a Switch

> **Session note:** Sections 9–13 use the PF devices and, for namespaced commands, the `rdma-p0`/`rdma-p1` namespaces from Section 4. If you rebooted to run the separate VF session in Section 8, either clean up the VFs with [Section 13.2](#132-clean-up-vf-namespaces-and-vfs) and then reboot or recreate the PF lab with [Section 4.5](#45-repeatable-bring-up-script) before continuing, or adapt the remaining commands to the current session by running PF netdev commands in the initial namespace instead of `$NS0`/`$NS1`. If you recreate the PF lab after a reboot, re-export the variables and rediscover the GIDs as in Sections 4 and 5.

This section draws a hard boundary around what the direct-cable lab can claim. RoCEv2 congestion management is a fabric feature: the setting that causes congestion, the device that marks or pauses, and the device that reacts are usually not all in the two endpoints of one cable.

### 9.1 Where the DCQCN pieces live

| Component | Typical location | What it does | Direct-cable lab coverage |
|---|---|---|---|
| Priority-based Flow Control (PFC, IEEE 802.1Qbb) | Switch ports and NIC ports, per priority | Sends hop-by-hop pause frames to prevent drops on a lossless priority | Local capability/config checks; limited link-level checks if both NICs expose DCB; no realistic fabric congestion |
| ECN marking (RED/WRED or equivalent) | Switch egress queues (sometimes NICs or routers) | Marks packets instead of dropping them when a queue crosses a threshold | No independent switch queue to mark under incast; cannot validate marking thresholds end to end |
| DCQCN / RoCE congestion control | NIC firmware/driver on senders and receivers | Sender reduces rate in response to ECN; receiver generates CNPs; sender recovers | Cannot exercise realistic CNP feedback without an ECN marking point and congestion |
| PFC headroom and buffer sizing | Switch and NIC ingress buffers | Absorbs in-flight PFC reaction delay without loss | Switch-dependent; not testable on a single cable |
| Multipath / load balancing | Switch fabric and host multipath | Moves flows across paths; failover | Not present |

The direct cable gives you two NIC ports connected back-to-back. There is no oversubscribed switch buffer, no third sender creating incast, and no independent queue manager between the endpoints. Treating a successful `ib_write_bw` run on this link as proof of PFC/ECN/DCQCN would be a false conclusion.

> **InfiniBand variant:** PFC, DCB, RoCEv2 ECN marking, and DCQCN are Ethernet/RoCE concepts. InfiniBand uses credit-based link-level flow control and FECN/BECN-based congestion control rather than these Ethernet mechanisms. Do not apply the `dcb` procedures below to an InfiniBand port; record the IB equivalents instead (for example, credit/pause behavior and congestion-control counters exposed by the HCA) and use an IB fabric for fabric-level testing.

### 9.2 What can be checked locally

#### DCB capability and current configuration

Run the DCB tools inside the namespace that owns the netdev, or use `dcb -n <netns>` from the root namespace. The `ip netns exec` form avoids namespace-selection ambiguity:

```bash
mkdir -p /tmp/dcb-baseline
for ns in "$NS0" "$NS1"; do
  net=$PF0_NET
  [ "$ns" = "$NS1" ] && net=$PF1_NET
  echo "===== $ns / $net ====="
  sudo ip netns exec "$ns" dcb pfc show dev "$net" 2>&1 | tee "/tmp/dcb-baseline/$ns-pfc.txt"
  sudo ip netns exec "$ns" dcb ets show dev "$net" 2>&1 | tee "/tmp/dcb-baseline/$ns-ets.txt"
  sudo ip netns exec "$ns" dcb app show dev "$net" 2>&1 | tee "/tmp/dcb-baseline/$ns-app.txt"
done
```

The output is driver/firmware dependent. A successful `dcb pfc show` shows the PFC capability and per-priority state; `dcb ets show` shows traffic-class/priority mapping; `dcb app show` shows application priority mappings. An error such as `RTNETLINK answers: Operation not supported` means the kernel interface or driver did not expose that DCB object. Record it as a capability finding, not as proof that the hardware lacks PFC—some vendors require their own configuration tool.

Check for pause/PFC-related counters through the generic statistics interface, remembering that names are vendor-specific:

```bash
sudo ip netns exec "$NS0" ethtool -S "$PF0_NET" 2>/dev/null \
  | grep -i -E 'pause|pfc|prio|priority' | head -80 || true
sudo ip netns exec "$NS1" ethtool -S "$PF1_NET" 2>/dev/null \
  | grep -i -E 'pause|pfc|prio|priority' | head -80 || true
```

Use `-s` with `dcb` to display the PFC request/indication counters where supported:

```bash
sudo ip netns exec "$NS0" dcb -s pfc show dev "$PF0_NET"
sudo ip netns exec "$NS1" dcb -s pfc show dev "$PF1_NET"
```

#### Guarded local PFC configuration test

If, and only if, both ports expose `pfc-cap` and accept the `prio-pfc` setting, you can verify that the configuration is accepted and survives a link check. Save the baseline first, and expect the driver to bounce the link when DCB settings change.

```bash
# Example: enable PFC on priority 3 on both ends.
# Check the current output first and restore it in Section 13.
sudo ip netns exec "$NS0" dcb pfc set dev "$PF0_NET" prio-pfc 3:on
sudo ip netns exec "$NS1" dcb pfc set dev "$PF1_NET" prio-pfc 3:on

sudo ip netns exec "$NS0" dcb pfc show dev "$PF0_NET"
sudo ip netns exec "$NS1" dcb pfc show dev "$PF1_NET"
sudo ip netns exec "$NS0" dcb -s pfc show dev "$PF0_NET"
sudo ip netns exec "$NS1" dcb -s pfc show dev "$PF1_NET"

# Re-check the link after the DCB change.
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS1" rdma link show
```

This only proves that the DCB interface accepts and reports the setting. It does **not** prove that test traffic uses priority 3. Priority mapping is separate: PFC is applied per priority, while RoCEv2 traffic is classified by the switch or NIC using VLAN PCP and/or IP DSCP. Inspect `dcb ets show` and `dcb app show`, and consult vendor documentation for the mapping between DSCP, PCP, traffic class, and the PFC-enabled priority.

Do not assume perftest's `--tclass` flag sets the IP DSCP field for RoCEv2. In perftest, `--tclass` controls the GRH traffic class and is primarily relevant to InfiniBand/GRH paths; `-T/--tos` applies to RDMA CM or raw Ethernet tests depending on the perftest version. Verify what the NIC and switch actually put on the wire before drawing conclusions about a PFC priority.

Without a switch, there is also no independent congestion point to fill a priority queue and force a pause frame in a realistic way. A configured PFC priority with no pause requests/indications observed under best-effort traffic is expected; it does not demonstrate correct PFC operation.

#### ECN and DCQCN

There is no standard `dcb` command that configures a RoCE ECN marking threshold on a switch. ECN marking is normally enabled on switch egress queues, and DCQCN reaction is configured on the NICs/driver (often via vendor-specific firmware or driver parameters). The host's TCP ECN sysctls (`net.ipv4.tcp_ecn`) are irrelevant to RoCE DCQCN.

In this lab you can record:

- Whether the NIC exposes ECN/CNP/DCQCN capacity or counters in vendor tools or driver statistics
- Whether any local congestion-control or ECN configuration interface exists
- Baseline error and pause counters before and after traffic
- That no unexpected pause/drop/error counters increase during the baseline tests

You cannot validate:

- Switch ECN marking thresholds or WRED behavior
- CNP generation and sender rate reduction under congestion
- DCQCN convergence, fairness, or stability
- PFC headroom, buffer occupancy, PFC watchdog, or PFC storm behavior

Record those as **deferred to a switch-based fabric test** in the evaluation report.

### 9.3 What a switch-based follow-up must cover

When a managed DCB/PFC/ECN-capable switch is available, use at least three ports or hosts: two senders and one receiver are the minimum to create incast at a shared egress port. A two-port direct-cable setup cannot substitute for this.

A useful fabric test plan includes:

1. **End-to-end priority mapping:** configure VLAN PCP/DSCP, NIC traffic class, and switch priority consistently on every hop; verify with switch mirroring and counters.
2. **Lossless priority configuration:** enable PFC on the intended priority, configure ETS bandwidth allocation, and verify PFC pause frames and xoff/xon behavior on the switch.
3. **Headroom and buffer sizing:** confirm the switch reserves enough PFC headroom and that no drops occur while pause propagates.
4. **ECN marking and DCQCN:** enable ECN thresholds on switch queues, confirm ECN marks and CNPs, and observe sender rate reduction and recovery under incast.
5. **Stress and negative tests:** PFC storm or misconfigured priority, slow receiver, PFC watchdog, oversubscription, link failure during congestion, and fairness across flows.
6. **Failover and multipath (if supported):** use two independent links/paths and verify whether RDMA connections recover at the application/CM layer; do not assume transparent QP survival.

Only that setup can support claims about PFC, ECN, and DCQCN behavior.

### 9.4 Restore DCB settings

Because DCB changes can persist across reboots depending on driver/firmware, restore any modified PFC/ETS/app settings explicitly. If no original configuration was saved, the common default is PFC disabled on all priorities:

```bash
# Only run if you changed PFC and the driver supports this syntax.
sudo ip netns exec "$NS0" dcb pfc set dev "$PF0_NET" prio-pfc all:off 2>/dev/null || true
sudo ip netns exec "$NS1" dcb pfc set dev "$PF1_NET" prio-pfc all:off 2>/dev/null || true

sudo ip netns exec "$NS0" dcb pfc show dev "$PF0_NET" 2>/dev/null || true
sudo ip netns exec "$NS1" dcb pfc show dev "$PF1_NET" 2>/dev/null || true
```

If the driver uses vendor-specific DCB configuration, restore it with the vendor tool and confirm the saved baseline output matches.

---

## 10. Observability and Evidence Collection

A failure report is only useful if it includes the state before and after the failure. Collect data from several layers; no single counter tells the whole story.

### 10.1 Where to look

| Layer | Command / interface | Notes |
|---|---|---|
| Netdev packets and errors | `ip -s -n <ns> link show dev <net>` | Kernel netdev path only; many offloaded RDMA packets may not appear here |
| NIC/driver counters | `ethtool -S <net>` | Vendor-specific names; record deltas over the test interval |
| RDMA link/device counters | `rdma statistic show link <dev>/1` | Driver/RDMA-core counters; support and names vary |
| Generic IB port counters | `/sys/class/infiniband/<dev>/ports/1/counters/*` | Standard counter names, but units and width vary; read inside the owning namespace |
| RDMA resource state | `rdma link show`, `ibv_devinfo`, `rdma resource show` | Use to check port state and leaked QPs/MRs after failed tests |
| DCB state | `dcb pfc show`, `dcb ets show`, `dcb app show`, `dcb -s pfc show` | Only if exposed by the driver |
| Kernel log | `dmesg -T`, `journalctl -k` | Capture warnings, oopses, firmware errors, link messages |
| Firmware health | `devlink dev health ...`, vendor tool | Optional and vendor-specific; not all drivers expose it |
| Crash dump | `pstore`, `kdump`, serial console log | Verify these paths before testing, not after a hang |

Records in different layers do not always count the same events. `ip -s link` may report only packets processed by the kernel stack, while `ethtool -S` and RDMA counters include hardware-offloaded traffic. Compare counter **deltas** over the same interval rather than absolute values.

### 10.2 A before/after snapshot

Run a snapshot immediately before and after each functional or performance point, especially when investigating an error. Run the helper from a root shell (for example after `sudo -i`); it invokes `ip netns exec` internally without `sudo`. It accepts a namespace, netdev, RDMA device, and output tag:

```bash
export OUT="/tmp/rdma-lab-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"

snapshot() {
  ns=$1
  net=$2
  dev=$3
  tag=$4
  {
    echo "date=$(date -Is)"
    ip -n "$ns" -s link show dev "$net"
    echo "--- ethtool -S $net ---"
    ip netns exec "$ns" ethtool -S "$net" 2>&1 || true
    echo "--- rdma statistic show link $dev/1 ---"
    ip netns exec "$ns" rdma statistic show link "$dev/1" 2>&1 || true
    echo "--- sysfs port counters ---"
    ip netns exec "$ns" sh -c '
      base=/sys/class/infiniband/$1/ports/$2/counters
      for f in "$base"/*; do
        [ -e "$f" ] || continue
        printf "%s " "${f##*/}"
        cat "$f"
      done
    ' _ "$dev" 1
  } > "$OUT/$tag.txt" 2>&1
}

snapshot "$NS0" "$PF0_NET" "$RDMA0" pf0-before
snapshot "$NS1" "$PF1_NET" "$RDMA1" pf1-before

# ... run the test ...

snapshot "$NS0" "$PF0_NET" "$RDMA0" pf0-after
snapshot "$NS1" "$PF1_NET" "$RDMA1" pf1-after
```

The same function works with the VF namespaces and VF devices by passing `"$VF_NS0"`, `"$VF0_NET"`, and `"$VF0_RDMA"`.

For kernel and device context, add:

```bash
sudo dmesg -T > "$OUT/dmesg.txt"
lspci -Dnnk > "$OUT/lspci.txt"
lspci -vv -s "$PF0_PCI" > "$OUT/pf0-lspci-vv.txt"
lspci -vv -s "$PF1_PCI" > "$OUT/pf1-lspci-vv.txt"
sudo ip netns exec "$NS0" ethtool -i "$PF0_NET" > "$OUT/pf0-ethtool-i.txt" 2>&1 || true
sudo ip netns exec "$NS1" ethtool -i "$PF1_NET" > "$OUT/pf1-ethtool-i.txt" 2>&1 || true
rdma system show > "$OUT/rdma-system.txt" 2>&1 || true
rdma link show > "$OUT/rdma-root.txt" 2>&1 || true
```

`ethtool -i` must run in the namespace where the netdev lives; if the PF is in `rdma-p0`, use `ip netns exec "$NS0" ethtool -i "$PF0_NET"`. Do not let a missing device or unsupported option abort the whole evidence capture; use `|| true` and keep the error text.

For a long-running test, record the start and end timestamps next to each JSON file. The perftest JSON includes its own parameters and results, but it does not include the firmware version, PCIe link state, DMA/IRQ settings, or the fact that another test was running concurrently.

### 10.3 Kernel and firmware logs

Use a separate terminal while reproducing an intermittent issue:

```bash
sudo dmesg -T -w
```

Or capture a bounded window after the run:

```bash
journalctl -k --since "10 minutes ago" --no-pager > /tmp/rdma-kernel.log
```

`devlink` health reporting, if supported, can expose firmware/driver error reporters:

```bash
devlink dev info "pci/$PF0_PCI" 2>&1 | head -60 || true
devlink health show "pci/$PF0_PCI" 2>&1 | head -80 || true
```

Names and availability are vendor-specific. A missing `devlink` object is a limitation to record, not a finding that the firmware is healthy.

If the host crashes or hangs, the serial console and `pstore`/`kdump` output are the primary evidence. Do not power-cycle without first attempting to save any persistent crash log.

### 10.4 Why `tcpdump` is not an RDMA data-path oracle

On hardware RoCE, RDMA WRITE/READ/SEND data and many ACKs are handled directly by the NIC and bypass the host kernel network stack. A `tcpdump` capture on the PF netdev may show:

- ARP/ND and ICMP traffic
- The TCP control connection used by perftest without `-R` (for example, port 18515)
- RDMA CM/connection-management traffic, depending on driver and namespace
- Little or no RDMA payload traffic

That does **not** mean the test sent no RDMA data. The following are not evidence of a broken data path:

- `tcpdump` seeing only the TCP control exchange during `ib_write_bw`
- `tcpdump` seeing nothing on UDP port 4791 while throughput is non-zero
- `ip -s link` packet counts not matching the perftest byte count

Use hardware/driver counters and, when needed, switch port mirroring or NIC-specific capture/tracing. In this direct-cable lab there is no switch mirror, so counters and firmware diagnostics are the practical options. `tcpdump` remains useful for control-plane problems: ARP/ND failures, CM connection setup, and firewall drops.

### 10.5 RDMA resource and error inspection

After a failed test, check whether the process exited cleanly and released resources:

```bash
sudo ip netns exec "$NS0" rdma resource show 2>&1 | head -80 || true
sudo ip netns exec "$NS1" rdma resource show 2>&1 | head -80 || true
ps -ef | grep -E 'ib_(write|read|send)_(bw|lat)|rping' | grep -v grep || true
```

Perftest may leave QPs/MRs until the process exits or is killed. If a process is stuck in uninterruptible sleep (`D` state), capture kernel logs before taking further disruptive action. If resources remain after all test processes have exited, record it as a potential driver cleanup issue and reproduce with a fresh boot before reporting.

### 10.6 A minimal evidence bundle

A complete result bundle for one evaluation point should contain:

- Command line, tool version, kernel, driver, firmware, and NIC identity
- Namespace/device/GID/MTU/CPU/NUMA configuration
- Server and client perftest JSON (or text) outputs
- Pre/post snapshots for both endpoints
- `dmesg`/journal window and any firmware health output
- Notes on concurrent tests, link flaps, resets, or failures
- Link, pause, error, drop, retry, timeout, and completion-error counters

Keep raw data and commands. A summarized graph without the environment and raw counters is not enough to reproduce or triage a firmware/driver issue.

---

## 11. Troubleshooting

Start with the layer that failed: PCI/driver, physical link, netdev, namespace/RDMA binding, GID/CM, verbs data path, SR-IOV, or virtualization. Avoid changing several layers at once.

### 11.1 Namespace and RDMA binding problems

**`rdma system set netns exclusive` returns `EBUSY`**

An RDMA device is already assigned to a non-initial namespace, or a previous test left namespaces/processes active. In this lab, the simplest recovery is a reboot of the dedicated test host, then set exclusive mode before creating namespaces or moving devices. If you need persistence, configure `options ib_core netns_mode=0` as shown in Section 4.1 and rebuild the initramfs. Do not unload `ib_core` while the NIC or management RDMA devices are active.

**`rdma system show` still reports `shared` after reboot**

Check that the modprobe file is present, named with a `.conf` suffix under `/etc/modprobe.d/`, and included in the initramfs. On Debian/Ubuntu run `update-initramfs -u -k all`; on dracut systems run `dracut -f`. Confirm `/proc/cmdline` or boot logs do not override the option. Return to runtime `rdma system set netns exclusive` only before creating namespaces.

**`rdma dev set` fails**

Verify:

```bash
rdma system show
rdma link show
ip netns list
id
```

You must run as root (or with the required capabilities). The namespace must exist and its name must match exactly. The RDMA device name must still exist. If the namespace name is not accepted, pass the PID of a process in the target namespace instead of the name, as allowed by `rdma dev set <dev> netns <pid>`. Check `dmesg` for a driver that rejected the namespace change.

**Netdev moved, but no RDMA device inside the namespace**

Moving a netdev does not move its RDMA device. In exclusive mode, run `rdma dev set "$RDMA0" netns "$NS0"` and verify from inside the namespace:

```bash
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS0" ibv_devices
```

If `RDMA0` is still visible in the root namespace, it was not moved. If it is not visible anywhere, check for a driver unregister, a namespace deletion, or a failed partial move; inspect `dmesg` and `rdma dev show` in the root and namespace contexts.

**A namespace was deleted and an RDMA device did not come back**

Do not delete a namespace in exclusive mode while it still owns an RDMA device. Move the RDMA device back explicitly before deleting the namespace:

```bash
sudo ip netns exec "$NS0" rdma dev set "$RDMA0" netns 1
sudo ip -n "$NS0" link set dev "$PF0_NET" netns 1
sudo ip netns del "$NS0"
```

If a namespace was already deleted, inspect the root namespace and `dmesg`. Recovery may require returning the netdev (if present in another namespace) or rebooting the test host; do not repeatedly create and delete namespaces expecting the RDMA device to reappear.

**Both lab IPs answer through loopback or the wrong interface**

If both PFs are left in the same namespace with addresses in the same subnet, the kernel chooses local delivery and traffic can go through `lo` without touching the NIC. Verify the route inside the actual namespace:

```bash
sudo ip -n "$NS0" route get "$LAB1"
sudo ip -n "$NS1" route get "$LAB0"
```

It must show the PF netdev. If it shows `local` or `lo`, the namespace separation is wrong. Check that only one lab interface exists in each namespace and that both PFs are not sitting in the initial namespace with lab IPs.

### 11.2 Link and port problems

**Link does not come up**

Check in this order:

```bash
# Inside each namespace after the move:
sudo ip netns exec "$NS0" ip -s link show dev "$PF0_NET"
sudo ip netns exec "$NS1" ip -s link show dev "$PF1_NET"
sudo ip netns exec "$NS0" ethtool "$PF0_NET" | grep -E 'Speed|Duplex|Link detected'
sudo ip netns exec "$NS1" ethtool "$PF1_NET" | grep -E 'Speed|Duplex|Link detected'
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS1" rdma link show
```

- Confirm the DAC is fully seated at both ends and is supported by the NIC.
- Confirm the interfaces are administratively up (`UP` flag and `LOWER_UP`).
- Confirm the ports are not held down by a driver/firmware configuration or a port-split mode mismatch.
- Check `dmesg` for cable, firmware, FEC, or link-training errors.
- Try a known-good cable or port if available; change one variable at a time.

**Netdev is `UP` but RDMA port stays down or never reaches `PORT_ACTIVE`**

Check the RDMA port state after a short wait; some drivers require the netdev to be up before the RDMA port transitions. Ensure `link_layer` is what you expect and that the port is not administratively down in vendor firmware. `ibv_devinfo -d "$RDMA0"` and the RDMA port sysfs state are useful; inspect `dmesg`. If the Ethernet port is active but RDMA is down, this is a driver/firmware finding—capture both states before rebooting.

**Port flaps repeatedly**

Capture a timestamped observer and `dmesg` while it happens. Check cable seating, FEC/autoneg compatibility, firmware version, and whether DCB or MTU changes are bouncing the link. Do not run latency benchmarks during a flap storm.

### 11.3 GID, addressing, and connection failures

**`ib_write_bw` reports an invalid GID index or fails to query the GID**

The GID index changed or the index belongs to another namespace/device. Re-run the GID table discovery from Section 5 inside the namespace. Confirm the selected row has:

- The IPv4-mapped GID for that namespace's lab address
- Type RoCEv2
- The namespace's PF netdev
- An index within the table's current range

Re-export `GID0`/`GID1` (or `VF_GID0`/`VF_GID1`) and rerun. GID indexes can change after MTU changes, link bounce, address changes, and reboots.

**`ping` works but `rping` fails**

`ping` tests the normal IP netdev path; `rping` additionally needs RDMA CM and a valid RDMA GID/route. Check:

```bash
sudo ip netns exec "$NS0" rdma link show
sudo ip netns exec "$NS1" rdma link show
sudo ip netns exec "$NS0" ip route get "$LAB1"
sudo ip netns exec "$NS1" ip route get "$LAB0"
sudo ip netns exec "$NS0" ss -ltnp 2>/dev/null || true
```

- Confirm each namespace has the correct RDMA device and port state.
- Confirm no firewall or packet filter inside the namespace blocks the RDMA CM port used by `rping` (default 7174) or perftest's TCP control port (default 18515).
- Confirm the server is binding the address in the same namespace as the client's route.
- Check for a stale server holding the RDMA CM port or perftest control port.
- Try the explicit-GID perftest `ib_write_bw` first. If explicit GID works but `-R` fails, focus on RDMA CM/address resolution rather than verbs.

**Perftest client hangs or cannot connect**

- Confirm the server is running and its namespace/IP is the one the client passes as the final argument.
- Confirm both commands use the same test tool, port, message size, and options. The server and client must agree on options; mismatches can hang or fail.
- Check that no previous perftest process is still running (`ps -ef | grep ib_`), and stop stale servers.
- Check the client's route inside its namespace; it must not have a default route sending the lab subnet elsewhere.
- Check the server's `ssh`/firewall rules inside the namespace; by default a fresh namespace has no filtering, but a previous experiment may have added rules.
- Try `timeout 15 ...` around a failing client so it does not hang indefinitely.

**Perftest fails when modifying the QP (`Failed to modify QP` / RTR/RTS errors)**

Common causes are a GID mismatch, MTU mismatch, port down, or using a GID attached to a different netdev. Verify both sides are `PORT_ACTIVE`, the selected GID is RoCEv2 for the lab address, and the MTU is valid on both sides. Do not pass `-m` higher than the active MTU. Recheck the GID table after any link or MTU change.

**Perftest runs but reports zero or implausibly low bandwidth**

Check in this order:

1. `ip -n ... route get` shows the lab netdev, not loopback.
2. `ibv_devinfo` shows `PORT_ACTIVE` and the expected `active_mtu`.
3. Both endpoints use the correct local GID and device inside their namespaces.
4. No old server or test is consuming the port or the link.
5. CPU utilization is not pegged by one process; try a lower or higher QP count with proper pinning.
6. PCIe `LnkSta`, NUMA placement, and link speed are as expected.
7. For VFs, check for a VF rate limit/QoS or a constrained MTU/capability set.

### 11.4 SR-IOV and VM problems

**Writing `sriov_numvfs` fails with `EINVAL`/`EBUSY`**

- Read `sriov_numvfs` first. To change a nonzero count, set it to `0`, then set the new count.
- Stop VMs and host processes using existing VFs; unbind VFs from `vfio-pci` if present.
- Confirm `sriov_totalvfs` is nonzero and the PF driver/firmware supports SR-IOV.
- Check `dmesg` for the driver's exact error.
- For in-development NICs, test VF creation in a clean boot state with the PF in the initial namespace and no lab IPs, before adding namespace complexity.

**VF appears but has no netdev or no RDMA device**

Inspect:

```bash
lspci -Dnnk -s "$VF0_PCI"
ls -l "/sys/bus/pci/devices/$VF0_PCI"
ls -1 "/sys/bus/pci/devices/$VF0_PCI/net" 2>/dev/null || true
rdma link show
dmesg | tail -80
```

The VF driver may not be loaded, the VF may have failed probe, or RDMA on VFs may not be enabled by the driver/firmware. Some drivers expose VF netdevs only after setting a VF MAC/state through the PF. Check vendor documentation and record the exact state.

**VF cross-PF traffic still works with the DAC unplugged**

For a cross-PF VF pair, this is unexpected and means traffic is taking an internal path. It may be because the VFs are actually on the same PF, the netdev mapping is wrong, or the driver/eSwitch is configured in a mode that forwards internally. Re-check `VF0_PCI`/`VF1_PCI` parent PFs (`readlink -f .../physfn`) and re-run the cable-pull check. For a same-PF pair, internal forwarding is expected.

**VF in a VM is not visible or the guest RDMA port is down**

- Verify IOMMU is enabled and the VF was bound to `vfio-pci` before starting the VM.
- Inspect the libvirt XML hostdev address and `virsh dumpxml` for the running domain.
- Confirm the VF is not still owned by the host driver, a namespace, or another VM.
- In the guest, check `lspci -nnk`, `dmesg`, and whether the vendor VF driver is installed and loaded.
- Check that the guest kernel matches the driver's requirements; an in-development NIC may require a specific guest driver version.
- Confirm the guest VF netdev is up and the guest route points to it.

**Stopping a VM leaves the VF unusable**

Stop the VM completely (`virsh destroy` if needed), inspect host `dmesg` and `lspci -nnk`, and check whether the VF is bound to `vfio-pci` or the host driver. VF FLR often happens on release, but a crashed guest or driver bug can leave the VF wedged. Follow vendor reset guidance; if the PF is affected, a PF reset or host reboot may be required. Record the sequence before retrying.

### 11.5 DCB, PFC, and ECN

**`dcb` returns `Operation not supported`**

The driver/firmware does not expose that DCB object through the kernel interface, even if the hardware or vendor tool supports it. Record the exact command and error. Check whether the vendor provides a supported configuration tool; do not assume `dcb` syntax applies to the in-development NIC.

**PFC is enabled but no pause frames are observed**

This is expected under best-effort direct-link traffic. The test traffic may not be mapped to the PFC-enabled priority, and there is no oversubscribed switch queue to force backpressure. Verify priority mapping and use a switch-based incast test if PFC behavior must be validated.

**`tcpdump` shows no RDMA data**

Expected for offloaded RoCE data. See Section 10.4. Use hardware counters, `ethtool -S`, and RDMA counters; do not debug the data path using packet capture absence alone.

### 11.6 Performance and stability surprises

**Throughput is below the port line rate**

Check PCIe width/speed and sharing, CPU saturation, NUMA placement, message size, MTU, QP count, and whether the number is unidirectional or bidirectional aggregate. A single host with two ports often saturates CPU, memory, or PCIe before the Ethernet links. Compare with the theoretical PCIe ceiling and with a simple memory-bandwidth test before calling it a NIC bug.

**Latency is high or noisy**

Check CPU frequency/idle states, pinning, competing processes, SMT siblings, interrupt placement, and whether the test is using polling or events. Run multiple iterations and report the distribution. Compare baseline and tuned settings separately.

**A test hangs in uninterruptible sleep or the kernel logs an oops**

Stop launching new traffic. Save the serial console, `dmesg`, and crash dump if available. Do not repeatedly reset the device; capture the state first. On a dedicated test host, a reboot may be the fastest recovery, but preserve evidence (serial/kdump/pstore) before doing so.

### 11.7 Cleanup problems

**`ip netns del` fails with `Device or resource busy`**

Check for processes still running in the namespace:

```bash
sudo ip netns pids "$NS0"
sudo ip netns exec "$NS0" ps -ef
```

Stop leftover test processes. Move any RDMA device and netdev back to the initial namespace **before** deleting the namespace; do not remove the namespace first. See Section 13 for the full sequence.

**Returning PFs to the initial namespace fails**

Bring the netdev down first, make sure no VF or process holds the device, and check that the RDMA device was moved out of the namespace. If the PF is wedged, capture logs and reboot; do not delete the namespace while it still owns the RDMA device.

---

## 12. Evaluation Checklist

Use this as the test record for an in-development NIC. Mark an item only when the evidence is saved and reproducible.

### Safety and preflight

- [ ] Dedicated test host or explicit permission to disrupt the host
- [ ] Management access on a separate NIC; serial/BMC access verified
- [ ] Known-good kernel available in the bootloader
- [ ] kdump/pstore configured and, ideally, previously verified
- [ ] Driver, firmware, kernel, OS, rdma-core, perftest, and tool versions recorded
- [ ] Existing network/DCB configuration backed up

### Hardware, driver, and cable baseline

- [ ] Both PFs identified by PCI address, netdev, and RDMA device
- [ ] Physical port 0 directly connected to physical port 1 with a supported DAC
- [ ] Both ports report carrier, expected speed, and `PORT_ACTIVE`
- [ ] Link layer, active MTU, active speed/width, and PCIe `LnkSta` recorded
- [ ] NUMA node for each PF recorded
- [ ] SR-IOV `sriov_totalvfs` verified on both PFs
- [ ] Baseline link/RDMA/error counters saved

### RDMA namespace isolation

- [ ] RDMA namespace mode is `exclusive` (`rdma system show`)
- [ ] VFs disabled before moving the PFs
- [ ] `rdma-p0` contains only `PF0_NET` and `RDMA0`
- [ ] `rdma-p1` contains only `PF1_NET` and `RDMA1`
- [ ] Root namespace does not list the two lab RDMA devices
- [ ] Addresses are `10.10.0.11/24` and `10.10.0.12/24`, with no default route
- [ ] `ip route get` shows the PF netdev, not loopback
- [ ] Ping succeeds in both directions and neighbor entries resolve
- [ ] IPv6 remains enabled in the namespaces

### GID and functional correctness

- [ ] Correct RoCEv2 IPv4-mapped GID selected for each PF and namespace
- [ ] Selected GID type and netdev recorded, not just the index
- [ ] `rping` succeeds with RDMA CM and payload validation (`-V`)
- [ ] `ib_write_bw` succeeds with explicit `-x` GIDs in both directions
- [ ] `ib_read_bw` and `ib_send_bw` succeed in both directions
- [ ] Perftest with `-R` succeeds
- [ ] Data validation passes, or the perftest limitation is documented
- [ ] No unexpected error-counter increments

### Performance methodology

- [ ] CPU/NUMA pinning, memory binding, kernel, driver, and firmware recorded
- [ ] Warm-up runs discarded; at least three measured runs per point
- [ ] Unidirectional message-size sweep for Write, Read, and Send
- [ ] QP-count and queue-depth scaling measured
- [ ] Bidirectional `-b` aggregate measured and labeled as aggregate
- [ ] Separate opposite-direction concurrent tests measured
- [ ] Latency measured for representative sizes with median and tail reported
- [ ] MTU sweep performed with matching MTU and verified `active_mtu`
- [ ] PCIe link, CPU utilization, and NUMA bottlenecks checked
- [ ] Raw JSON/text outputs and pre/post counters saved

### Concurrency, link flap, and recovery

- [ ] Simultaneous opposite-direction traffic tested with distinct control ports
- [ ] Netdev admin down/up tested with and without traffic
- [ ] DAC pull/replug tested with and without traffic
- [ ] Link recovery time and state transitions recorded for both ports
- [ ] Old-QP failure behavior separated from new-QP recovery
- [ ] Repeated flap cycles completed without unrecovered errors, or failure captured
- [ ] Driver reload / PF reset scope tested if supported and safe
- [ ] Host reboot recovery verified
- [ ] Limitations of failover testing documented

### SR-IOV in namespaces

- [ ] One VF created on each PF and mapped to PCI, netdev, RDMA device
- [ ] Cross-PF VF pair used (`VF0` from PF0, `VF1` from PF1)
- [ ] VF netdev and RDMA device both moved to their own namespaces
- [ ] VF IPs and routes configured; no default route added
- [ ] VF GIDs discovered inside each namespace
- [ ] `rping` and perftest succeed across the VF pair
- [ ] Cable-pull check performed to confirm external path for cross-PF VFs
- [ ] Same-PF VF behavior recorded separately, if tested
- [ ] VF performance compared with PF under matched conditions
- [ ] VF namespace cleanup performed without stranding RDMA devices

### SR-IOV with KVM/VMs

- [ ] IOMMU enabled and VF IOMMU groups isolated
- [ ] VF bound to `vfio-pci` and libvirt hostdev XML recorded
- [ ] Guest driver, `rdma-core`, and `perftest` installed
- [ ] Guest VF netdev, RDMA device, port state, MTU, and GID verified
- [ ] Guest ping, `rping`, and perftest succeed across VMs
- [ ] Host physical-port counters confirm traffic traverses the cable
- [ ] Guest reboot, VM restart, and VF release/reassignment tested
- [ ] PF link flap while VM runs tested
- [ ] VF performance compared with host VF and PF baselines
- [ ] VF/VFIO cleanup completed and VFs disabled

### PFC, ECN, and congestion

- [ ] `dcb pfc/ets/app show` output saved for both ports
- [ ] DCB unsupported errors recorded with tool and driver version
- [ ] PFC capability and local configuration test performed only if supported
- [ ] Priority mapping (DSCP/PCP/traffic class) documented
- [ ] ECN/DCQCN capabilities and counters documented
- [ ] No claim of switch-level PFC/ECN/DCQCN validation without a switch
- [ ] Switch-based incast/PFC/ECN test listed as deferred if not available

### Evidence and cleanup

- [ ] Results, commands, versions, JSON, dmesg, and counter snapshots archived
- [ ] No test processes or stale servers left running
- [ ] VF netdevs/RDMA devices returned and VFs disabled
- [ ] PF netdevs and RDMA devices returned to initial namespace
- [ ] RDMA namespace mode restored to the desired runtime/persistent value
- [ ] DCB/PFC settings restored to baseline
- [ ] MTU and any temporary host configuration restored
- [ ] Final `rdma link show`, `ibv_devices`, `ip -br link`, and DCB state match the expected post-test state

---

## 13. Cleanup and Restore

Cleanup order matters in exclusive namespace mode: move RDMA devices out of namespaces **before** deleting those namespaces. Stop traffic and shut down VMs before touching VFs.

### 13.1 Stop test processes and VMs

```bash
# Stop any perftest or rping processes.
pgrep -af 'ib_(write|read|send)_(bw|lat)|rping' || true
# Kill only your test processes, then verify.
# pkill -f 'ib_write_bw|ib_read_bw|ib_send_bw|rping'

# If VMs are running, stop them through libvirt (substitute the domain names).
# for vm in vm1 vm2; do virsh shutdown "$vm"; done
# for vm in vm1 vm2; do virsh destroy "$vm"; done   # only if graceful shutdown is not possible
```

### 13.2 Clean up VF namespaces and VFs

If the VF namespace session is active:

```bash
sudo ip -n "$VF_NS0" addr flush dev "$VF0_NET"
sudo ip -n "$VF_NS1" addr flush dev "$VF1_NET"
sudo ip -n "$VF_NS0" link set dev "$VF0_NET" down
sudo ip -n "$VF_NS1" link set dev "$VF1_NET" down

# Move the RDMA devices back while the namespaces still exist.
sudo ip netns exec "$VF_NS0" rdma dev set "$VF0_RDMA" netns 1
sudo ip netns exec "$VF_NS1" rdma dev set "$VF1_RDMA" netns 1

# Move the netdevs back.
sudo ip -n "$VF_NS0" link set dev "$VF0_NET" netns 1
sudo ip -n "$VF_NS1" link set dev "$VF1_NET" netns 1

sudo ip netns del "$VF_NS0"
sudo ip netns del "$VF_NS1"
```

These commands assume the recommended clean VF session, where the PFs were in the initial namespace when the VFs were created and the VF netdevs therefore started in the initial namespace. If you used the optional in-place path with VFs created while the PFs were in `rdma-p0`/`rdma-p1`, run the move commands from whatever namespace actually owns each VF netdev and RDMA device.

If VFs were assigned to VMs:

1. Shut down or destroy both VMs and remove or disable their hostdev entries.
2. Verify the VFs are no longer in use by a guest, for example with `lspci -Dnnk -s "$VF0_PCI"` and the same command for `VF1_PCI`.
3. For the manual `managed='no'` path, unbind each VF from `vfio-pci`, clear `driver_override`, and record whether a dynamic `new_id` was added. For the libvirt-managed `managed='yes'` path, libvirt normally restores the host driver when the VM shuts down; verify that with `lspci -Dnnk` before doing any manual unbind.

```bash
# Manual `managed='no'` path: example for one VF; repeat for VF1.
printf '%s\n' "$VF0_PCI" | sudo tee /sys/bus/pci/drivers/vfio-pci/unbind 2>/dev/null || true
printf '\n' | sudo tee "/sys/bus/pci/devices/$VF0_PCI/driver_override"
```

If you used `new_id` instead of `driver_override`, remove the dynamic ID after unbinding:

```bash
# Replace with the vendor/device ID you added.
# printf '<vendor> <device>\n' | sudo tee /sys/bus/pci/drivers/vfio-pci/remove_id
```

If the PF driver requires the VF to be bound to its host VF driver before VF removal, rebind it using the original VF driver name recorded earlier:

```bash
# Example only; substitute the real driver name and VF BDF.
# printf '%s\n' "$VF0_PCI" | sudo tee /sys/bus/pci/drivers/<vf-driver>/bind
```

Then disable VFs on both PFs:

```bash
printf '0\n' | sudo tee "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
printf '0\n' | sudo tee "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs"
cat "/sys/bus/pci/devices/$PF0_PCI/sriov_numvfs"
cat "/sys/bus/pci/devices/$PF1_PCI/sriov_numvfs"
```

If `echo 0` fails, confirm no VM, namespace, or process still owns a VF, check `dmesg`, and only then use a PF reset/reboot according to vendor guidance.

### 13.3 Clean up PF namespaces

Run this section only if the PF namespace session from Section 4 is active. If you ran only the clean VF session and the PFs are already in the initial namespace, skip to Section 13.4.

```bash
sudo ip -n "$NS0" addr flush dev "$PF0_NET"
sudo ip -n "$NS1" addr flush dev "$PF1_NET"
sudo ip -n "$NS0" link set dev "$PF0_NET" down
sudo ip -n "$NS1" link set dev "$PF1_NET" down

# Move RDMA devices back first, while namespaces still exist.
sudo ip netns exec "$NS0" rdma dev set "$RDMA0" netns 1
sudo ip netns exec "$NS1" rdma dev set "$RDMA1" netns 1

# Then move the netdevs back to the initial namespace.
sudo ip -n "$NS0" link set dev "$PF0_NET" netns 1
sudo ip -n "$NS1" link set dev "$PF1_NET" netns 1

sudo ip netns del "$NS0"
sudo ip netns del "$NS1"
```

Verify that the PFs returned cleanly:

```bash
ip netns list
rdma link show
ibv_devices
ip -br link show "$PF0_NET" "$PF1_NET"
ip -br addr show "$PF0_NET" "$PF1_NET"
```

The lab netdevs should be back in the initial namespace, down or in the desired administrative state, with no lab IP addresses. Both RDMA devices should be visible from the initial namespace.

### 13.4 Restore RDMA namespace mode and DCB settings

If you changed PFC/ETS/app settings, restore the baseline saved in `/tmp/dcb-baseline` or use the vendor tool. The PFs are back in the initial namespace at this point, so run the DCB commands there:

```bash
# Example if you enabled PFC on priority 3 and the driver supports this syntax.
sudo dcb pfc set dev "$PF0_NET" prio-pfc all:off 2>/dev/null || true
sudo dcb pfc set dev "$PF1_NET" prio-pfc all:off 2>/dev/null || true
```

If you changed MTU in Section 6 and want the original value back, restore it in the initial namespace after the devices return:

```bash
# Substitute the original MTU if it was not 1500.
sudo ip link set dev "$PF0_NET" mtu 1500
sudo ip link set dev "$PF1_NET" mtu 1500
```

Return RDMA namespace mode to shared only after both RDMA devices are in the initial namespace and no lab namespaces remain:

```bash
rdma system show
sudo rdma system set netns shared
rdma system show
```

If you created the persistent modprobe file in Section 4.1 and want shared mode again after reboot, remove it and rebuild the initramfs:

```bash
sudo rm -f /etc/modprobe.d/ib-core-netns.conf
sudo update-initramfs -u -k all     # Debian/Ubuntu
# sudo dracut -f                    # dracut systems
```

Then reboot and verify `rdma system show` and `rdma link show`. If you want to keep exclusive mode as the default for future lab sessions, leave the modprobe file in place and skip the runtime switch back to shared.

### 13.5 Final state check

```bash
rdma system show
rdma link show
ibv_devices
ip netns list
for pf in "$PF0_PCI" "$PF1_PCI"; do
  echo "===== $pf ====="
  cat "/sys/bus/pci/devices/$pf/sriov_numvfs" 2>/dev/null || true
  lspci -Dnnk -s "$pf"
done
```

Confirm:

- The PFs are bound to their original host driver.
- No VFs remain enabled unless intentionally left for the next test.
- No lab IP addresses, routes, or namespaces remain.
- No test processes are running.
- The evidence bundle is saved before deleting any temporary logs.
- Any temporary script in `/usr/local/sbin` is either intentionally kept or removed.

If the NIC or driver state is uncertain after a failure, reboot the test host rather than leaving a partially configured VF/namespace state for the next person.

---

## 14. References

- Companion software RDMA lab: [`rdma-virtual-lab-tutorial.md`](./rdma-virtual-lab-tutorial.md)
- `network_namespaces(7)`: <https://man7.org/linux/man-pages/man7/network_namespaces.7.html>
- `ip-netns(8)`: <https://man7.org/linux/man-pages/man8/ip-netns.8.html>
- `rdma-system(8)`: <https://man7.org/linux/man-pages/man8/rdma-system.8.html>
- `rdma-dev(8)`: <https://man7.org/linux/man-pages/man8/rdma-dev.8.html>
- `rdma-statistic(8)`: <https://man7.org/linux/man-pages/man8/rdma-statistic.8.html>
- `dcb(8)`: <https://man7.org/linux/man-pages/man8/dcb.8.html>
- `dcb-pfc(8)`: <https://man7.org/linux/man-pages/man8/dcb-pfc.8.html>
- `ip-link(8)`: <https://man7.org/linux/man-pages/man8/ip-link.8.html>
- `ethtool(8)`: <https://man7.org/linux/man-pages/man8/ethtool.8.html>
- rdma-core: <https://github.com/linux-rdma/rdma-core>
- perftest: <https://github.com/linux-rdma/perftest>
- RDMA CNI (namespace move order reference): <https://github.com/k8snetworkplumbingwg/rdma-cni>
- Linux kernel PCI SR-IOV HOWTO: <https://docs.kernel.org/PCI/pci-iov-howto.html>
- Linux kernel VFIO documentation: <https://docs.kernel.org/driver-api/vfio.html>
- libvirt PCI host device assignment: <https://libvirt.org/formatdomain.html#host-device-assignment>
- IEEE 802.1 Data Center Bridging: <https://www.ieee802.org/1/pages/dcbridges.html>
- RFC 3168, The Addition of Explicit Congestion Notification (ECN) to IP: <https://www.rfc-editor.org/rfc/rfc3168>
- Y. Zhu et al., "Congestion Control for Large-Scale RDMA Deployments," ACM SIGCOMM 2015 (DCQCN background)
- Vendor documentation for the NIC under test: firmware, SR-IOV VF policies, DCB/PFC configuration, reset/recovery procedures, and counter definitions (not included here because the hardware is in development and vendor-specific)
