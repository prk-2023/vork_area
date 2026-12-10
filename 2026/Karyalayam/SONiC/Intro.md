# SONiC: open-sourced linux based OS designed to run on high-speed network switches. 

**SONiC** (**S**oftware for **O**pen **N**etworking in the **C**loud) is an open-source, Linux-based operating system designed to 
run on high-speed network switches. 

Originally built by Microsoft for Azure and later donated to the Linux Foundation, SONiC lets cloud providers and data centers
run the exact same switch software across hardware built by different manufacturers.

---

### 1. Why SONiC Exists (The Problem It Solves)

Traditionally, buying a network switch meant buying a locked box: The hardware (chassis + switching chip) and the software (OS) 
came bundled from one vendor. 

If you wanted to fix a bug, add a telemetry feature, or swap hardware vendors, you had to wait months for vendor releases or
retrain your team on a completely new OS.

=> SONiC breaks this lock-in using a **disaggregated ("white-box") model**:  <=

* **The Switch Hardware:** You buy an open switch (from companies like Edgecore/Accton, Celestica, or Dell) that boots via 
  **ONIE** (Open Network Install Environment) essentially a BIOS/PXE-style bootloader for network switches.

* **The OS (SONiC):** You install SONiC onto that switch just like installing Debian Linux on a bare-metal server.

---

### 2. The Three Core Design Pillars

To make one operating system run on dozens of different switch chips and scale to massive cloud networks, SONiC relies on
three foundational ideas:

1. **Microservices via Docker Containers:** 
    Instead of one giant, monolithic program where a bug in SNMP can crash the whole switch, SONiC splits every networking 
    function into separate **Docker containers** running on top of Debian Linux. You can restart or upgrade a single feature 
    container (like BGP) without rebooting the switch.
    
2. **A Central Redis Database as the "Message Bus":** 
    Containers do not talk directly to each other via messy custom APIs. Instead, every container reads from and writes to 
    a central, in-memory **Redis key-value database**. If you want to know what SONiC is doing right now, you can inspect the 
    Redis database directly.

3. **Switch Abstraction Interface (SAI):** 
    Inside every switch is a specialized forwarding chip called an **ASIC** (Application-Specific Integrated Circuit, 
    e.g., Broadcom Tomahawk) that moves packets at terabits per second. Every chip vendor has a different low-level driver 
    (SDK). **SAI** is a standardized C-language API that acts like a universal translator, SONiC speaks one standard language 
    (SAI), and the chip vendor provides the translation library (`libsai.so`) for their specific ASIC.

---

### 3. How the Pieces Fit Together (Architecture Layers)

| Layer | Key Components | What It Does in Plain English |
| --- | --- | --- |
| **Application Containers** | `bgp` (FRR), `teamd`, `lldp`, `snmp`, `pmon` | Run standard networking protocols (BGP routing, link aggregation, neighbor discovery) and monitor fans/power supplies. |
| **Central Database** | `database` container (Redis) | Holds separate logical tables: `CONFIG_DB` (intended config), `APPL_DB` (protocol state), `STATE_DB` (system readiness), `ASIC_DB` (chip instructions), and `COUNTERS_DB` (port stats). |
| **State & Orchestration** | `swss` (Switch State Service) & `orchagent` | The brain in the middle. `orchagent` watches `APPL_DB` for changes, validates dependencies, and translates them into hardware instructions in `ASIC_DB`. |
| **Hardware Sync & ASIC** | `syncd` + **SAI** + Vendor SDK | `syncd` reads `ASIC_DB` and calls SAI APIs to program the actual physical switching silicon so packets flow at line rate. |

---

### 4. Step-by-Step Example: What Happens When a New Route Arrives?

To see how these containers cooperate, trace a single BGP route update arriving at the switch:

1. **Receive:** The `bgp` container (running FRRouting) receives a new network route from a neighboring router and writes it 
   to the Linux kernel.
   
2. **Publish:** A helper process (`fpmsyncd`) catches that route and writes it into Redis's **`APPL_DB`**.

3. **Translate:** Inside the `swss` container, **`orchagent`** sees the new entry in `APPL_DB`, verifies the next-hop interface 
   s up, and writes a hardware-ready forwarding instruction into **`ASIC_DB`**.
   
4. **Program Silicon:** The **`syncd`** container wakes up on the `ASIC_DB` update and uses **SAI** to program the route 
   directly into the switching ASIC's hardware forwarding table.

From that millisecond onward, packets matching that route are forwarded purely in hardware without touching the switch's CPU.

---

### 5. How Operators Manage SONiC

Because SONiC is built on standard Linux, engineers have multiple ways to configure and automate it:

* **CLI (`config` / `show`):** 
  A clean command-line interface for day-to-day checks (e.g., `show interfaces status`, `show ip bgp summary`) and 
  configuration (`config vlan add 100`).
  
* **Declarative JSON (`config_db.json`):** 
  The entire switch configuration lives in a single JSON file (`/etc/sonic/config_db.json`), making it easy to generate 
  templates with Ansible or Python and reload configurations cleanly.
  
* **Modern Cloud Telemetry (gNMI / REST):** 
  Hyperscalers stream live counters and push configuration updates via gRPC/gNMI instead of relying on slow legacy SNMP polling.
  
---

## SONiC Pattern Generalization:

The underlying design pattern behing SONiC ( disaggregated white-box HW + containerized control plane + central state 
database + HW abstaction API ) generalizes well beyond data center Ethernet switches and the industry has already extended 
it to campus switches, routers, optical transport, and GPON/XGS-PON access networks.

( GPON/XGS-PON being fundamentally different from symmetrical ethernet swiching at the physical and MAC layer, you cannot 
  simply drop unmodified data center SONiC onto a raw PON MAC chip without adapting the abstraction layer and control plane. )

**1. Where the SONiC Pattern Generalizes Directly: 

Any packet based swich or router whose forwarding chip supports **SAI ( Switch Abstraction Interface )** can adopt the 
SONiC model directly:

* **Campus & PoE Access Switches:** 
    Vendors (including Edgecore and Asterfusion) run SONiC on 1G/10G/25G PoE switches for enterprise and campus access.
   
* **Edge Routers & Packet Brokers:** 
    Disaggregated routers, cell-site gateways, and network packet brokers use the exact same Redis + `orchagent` + `syncd`
    + SAI architecture.
    
* **Optical Transport (SONiC-OTN):** 
    The Linux Foundation’s SONiC-OTN workgroup extends SONiC and OCP SAI to manage open optical transponders and 
    Optical Transport Network (OTN) gear.

---

** Why GPON / XGS-PON Needs Extra Pieces**

In a standard Ethernet switch, every port is a peer-to-peer packet interface. 
In **GPON (ITU-T G.984) or XGS-PON**, an **OLT (Optical Line Terminal)** broadcasts downstream frames over a 
passive optical splitter to up to 32–128 **ONUs/ONTs** and coordinates upstream traffic using 
**TDMA (Time-Division Multiple Access)**, **DBA (Dynamic Bandwidth Allocation)**, **OMCI** (ONU management), and 
**GEM ports**.

Because traditional SAI models Ethernet switching pipelines rather than PON MAC framing and OMCI state machines, 
the industry brings SONiC-style disaggregation to GPON in **two ways**:

| Approach | How It Works | Example in Practice |
| --- | --- | --- |
| **1. SONiC Switch + Pluggable OLT SFP/SFP+ Stick Modules** | You run **SONiC** on an open Ethernet switch and insert smart **OLT SFP+ transceivers** (which embed the PON MAC inside the transceiver module) into the switch ports. SONiC handles L2/L3 switching, VLANs, QoS, and telemetry while managing the OLT module via transceiver management APIs. | Campus and enterprise fiber-to-the-room / SMO deployments using white-box SONiC switches with OLT SFP sticks. |
| **2. Disaggregated White-Box OLT (VOLTHA / OpenOLT + SONiC)** | On dedicated white-box OLT hardware (such as Edgecore’s OCP-accepted **ASGvOLT64** for GPON or **ASXvOLT16** for XGS-PON), the PON MAC is abstracted via **OpenOLT / BAL** and managed by **VOLTHA** (Virtual OLT Hardware Abstraction), while **SONiC** runs on the aggregation/leaf switches and OpenBNG layer. | Telecom broadband access architectures (such as ONF SEBA) pairing white-box OLTs with SONiC aggregation switches. |

---

**The Core Architectural Takeaway**

The intuition is right: **SONiC’s architecture is really a blueprint for software-defined networking hardware**, not just
a cloud switch OS:

1. **Standard Linux + Containers** for control-plane services.

2. **A single source-of-truth state database (Redis)** decoupling intent from hardware state.

3. **A clean south-bound Hardware Abstraction Layer (HAL)**—SAI for switching ASICs, OpenOLT/BAL for PON MACs, or TAI 
   (Transponder Abstraction Interface) for optical transport.

How architectural pattern extends beyond data center switching into optical networking, watch 
[SONiC for OTN: Expanding SONiC and OCP SAI into Optical Transport](https://www.youtube.com/watch?v=UKmQR6M9u90).


---

## Set up a virtual SONiC lab (sonic-vs) 

Setting up a free virtual SONiC lab (sonic-vs) on a Linux using **Containerlab**, including basic BGP and Redis
inspection commands.

To run a free virtual SONiC lab on an x86_64 Linux machine, use the native containerized 
**`sonic-vs`** image with **Containerlab** it starts in seconds, uses ~150–300 MB RAM per switch, and 
requires no nested virtualization or KVM.

---

### 1. Install Docker & Containerlab and Load `docker-sonic-vs`

1. **Install Docker and Containerlab** on your Linux host (Ubuntu/Debian recommended):

```bash
# Install Docker if not already installed
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER

# Install Containerlab
curl -sL https://containerlab.dev/setup | sudo -E bash -s "all"

```

*Verification:* Run `clab version` and `docker --version` to confirm both tools return version numbers without
 permission errors.

2. **Download and load the community `docker-sonic-vs` image** from the official SONiC Azure build pipeline 
  (it is distributed as a tarball artifact rather than a public Docker Hub pull):

```bash
mkdir -p ~/sonic-lab && cd ~/sonic-lab
curl -L -o docker-sonic-vs.gz \
  "https://sonic-build.azurewebsites.net/api/sonic/artifacts?branchName=202511&platform=vs&target=target/docker-sonic-vs.gz"
docker load -i docker-sonic-vs.gz

```

*Verification:* Run `docker images` and confirm `docker-sonic-vs:latest` appears in the output.

---

### 2. Define and Deploy a 2-Switch Topology

In Containerlab's `sonic-vs` kind, `eth0` is reserved for management, while **`eth1` maps to SONiC port 
`Ethernet0**`, **`eth2` maps to `Ethernet4**`, and so on. 
Always wire `ethN` in the YAML file and configure `EthernetN` inside SONiC.

1. **Create `sonic-bgp.clab.yml`:**

```yaml
name: sonic-bgp

topology:
  kinds:
    sonic-vs:
      image: docker-sonic-vs:latest
  nodes:
    sw1:
      kind: sonic-vs
    sw2:
      kind: sonic-vs
  links:
    - endpoints: ["sw1:eth1", "sw2:eth1"]

```

2. **Deploy the lab:**

```bash
sudo containerlab deploy -t sonic-bgp.clab.yml

```

*Verification:* Containerlab prints a summary table showing `clab-sonic-bgp-sw1` and `clab-sonic-bgp-sw2` in 
`running` state. Wait ~30 seconds after deploy for SONiC's internal daemons (`swss`, `syncd`, `bgp`) to finish 
initializing the virtual ports.

---

### 3. Configure IP Addressing and eBGP

Note two quirks of the lightweight `docker-sonic-vs` container image: you enter directly as `root` 
(`sudo` is not installed inside the container, so omit `sudo` inside the node), and `bgpd` may need to be enabled in 
`/etc/frr/daemons` before starting FRR.

1. **Configure `sw1` (AS 65001, `10.0.0.1/31` on `Ethernet0`):**

```bash
docker exec -it clab-sonic-bgp-sw1 bash

# Inside sw1:
config interface startup Ethernet0
config interface ip add Ethernet0 10.0.0.1/31

# Ensure bgpd is enabled and running
sed -i 's/bgpd=no/bgpd=yes/' /etc/frr/daemons
service frr restart

# Configure eBGP via FRR vtysh
vtysh -c "configure terminal" \
      -c "router bgp 65001" \
      -c "bgp router-id 1.1.1.1" \
      -c "neighbor 10.0.0.2 remote-as 65002" \
      -c "address-family ipv4 unicast" \
      -c "network 1.1.1.1/32" \
      -c "exit-address-family"
exit

```

*Verification:* Inside `sw1`, run `show interfaces status Ethernet0` and confirm `Oper` shows `up` before exiting.

2. **Configure `sw2` (AS 65002, `10.0.0.2/31` on `Ethernet0`):**

```bash
docker exec -it clab-sonic-bgp-sw2 bash

# Inside sw2:
config interface startup Ethernet0
config interface ip add Ethernet0 10.0.0.2/31

sed -i 's/bgpd=no/bgpd=yes/' /etc/frr/daemons
service frr restart

vtysh -c "configure terminal" \
      -c "router bgp 65002" \
      -c "bgp router-id 2.2.2.2" \
      -c "neighbor 10.0.0.1 remote-as 65001" \
      -c "address-family ipv4 unicast" \
      -c "network 2.2.2.2/32" \
      -c "exit-address-family"

```

*Verification:* Keep the `sw2` shell open and verify eBGP peering and route exchange using the commands below.

---

### 4. Essential BGP and Redis Inspection Commands

Run these commands inside `sw2` (or `sw1`) to inspect both the control plane and SONiC's central Redis state databases:

#### BGP & Routing Checks

```bash
# Check BGP neighbor session state (State/PfxRcd should show 1, not Active/Idle)
show ip bgp summary

# Inspect learned BGP routes and Linux/ASIC routing table
show ip bgp
show ip route

```

#### Redis Database Inspection (`redis-cli`)

SONiC stores each state layer in a numbered Redis logical database (`-n <db_id>`):

* **`CONFIG_DB` (`-n 4`):** Intended configuration written by `config` CLI or `config_db.json`.
* **`APPL_DB` (`-n 0`):** Protocol state pushed by daemons like FRR (`fpmsyncd`).
* **`ASIC_DB` (`-n 1`):** Translated SAI objects ready for hardware/virtual ASIC programming.
* **`STATE_DB` (`-n 6`):** Operational readiness and port/transceiver state.

```bash
# 1. Inspect configured interfaces in CONFIG_DB (DB 4)
redis-cli -n 4 KEYS "INTERFACE*"
redis-cli -n 4 HGETALL "INTERFACE|Ethernet0|10.0.0.2/31"

# 2. Verify FRR pushed the learned route (1.1.1.1/32) into APPL_DB (DB 0)
redis-cli -n 0 KEYS "ROUTE_TABLE*"
redis-cli -n 0 HGETALL "ROUTE_TABLE:1.1.1.1/32"

# 3. Confirm orchagent translated that route into SAI objects in ASIC_DB (DB 1)
redis-cli -n 1 KEYS "ASIC_STATE:SAI_OBJECT_TYPE_ROUTE_ENTRY*"

# 4. Check operational port state in STATE_DB (DB 6)
redis-cli -n 6 HGETALL "PORT_TABLE|Ethernet0"

```

---

### 5. Clean Up or Persist Configs

* **Tear down the lab:** Run `sudo containerlab destroy -t sonic-bgp.clab.yml --cleanup` on your Linux host when finished.
* **Persist setups:** Because `containerlab destroy` deletes containers and ephemeral changes, save your shell commands into a script and mount it via `binds:` + `exec:` in your `.clab.yml` file when building larger leaf-spine labs.

--- 

## Can we replace podman with docker:

**Yes—in most cases you can replace Docker with Podman**, using `podman load` and `podman exec` in place of 
`docker load` and `docker exec`, and selecting `podman` as the runtime in Containerlab. 
=> However, **Podman support in Containerlab is less battle-tested than Docker** for complex network topologies, 
   so treat it as an alternative worth testing rather than a guaranteed drop-in replacement for every lab.
   
---

### How to Replace Docker with Podman in That Setup

1. **Install Podman and Containerlab:**
Install `podman` using your Linux distribution's package manager (for example, `sudo apt update && sudo apt install -y 
podman` on Ubuntu/Debian), and install Containerlab via 
`curl -sL [https://containerlab.dev/setup](https://containerlab.dev/setup) | sudo -E bash -s "all"`.

*Verification:* Run `podman --version` and `clab version` to confirm both commands succeed.
2. **Load the `docker-sonic-vs` image into Podman:**
```bash
mkdir -p ~/sonic-lab && cd ~/sonic-lab
curl -L -o docker-sonic-vs.gz \
  "https://sonic-build.azurewebsites.net/api/sonic/artifacts?branchName=202511&platform=vs&target=target/docker-sonic-vs.gz"
podman load -i docker-sonic-vs.gz

```
*Verification:* Run `podman images` and check that `docker-sonic-vs` (`latest`) is listed.
3. **Set Podman as Containerlab's runtime:**
In `sonic-bgp.clab.yml`, set `runtime: podman` under `topology` (and if your distro or tooling expects a `docker` binary 
alias, install `podman-docker`):
```yaml
name: sonic-bgp

topology:
  runtime: podman
  kinds:
    sonic-vs:
      image: docker-sonic-vs:latest
  nodes:
    sw1:
      kind: sonic-vs
    sw2:
      kind: sonic-vs
  links:
    - endpoints: ["sw1:eth1", "sw2:eth1"]

```


Deploy with `sudo containerlab deploy -t sonic-bgp.clab.yml` (running as `root`/`sudo` is required so Containerlab can wire 
network namespaces, veth pairs, and management networking).
*Verification:* Run `sudo podman ps` and confirm `clab-sonic-bgp-sw1` and `clab-sonic-bgp-sw2` are up.

4. **Enter the switch shell with `podman exec`:**
Use `sudo podman exec -it clab-sonic-bgp-sw1 bash` instead of `docker exec`, then run the same `config`, `vtysh`, and 
`redis-cli` commands inside the container.
*Verification:* Inside `sw1`, run `show interfaces status Ethernet0` to confirm the interface and CLI respond normally.

---

### Practical Caveats with Podman vs. Docker Here

* **Root vs. rootless visibility:** Because Containerlab creates lab namespaces and containers as `root` (`sudo`), 
containers live in the root Podman store—so plain `podman ps` without `sudo` won't show them.
* **Edge cases:** Containerlab's Podman integration has ongoing updates, but multi-container networking, bridge/veth 
teardown (`containerlab destroy`), or `network-mode` options can occasionally hit edge cases that Docker handles more 
reliably. If you run into container networking or cleanup errors, switching back to Docker is the quickest fallback.

For a walkthrough on running virtual SONiC labs with Containerlab, 
[Run SONiC in containerlab: sonic-vs Step by Step](https://www.netpilot.io/blog/sonic-containerlab).


------------------------------------------------------

## Roadmap... 

For a startup building switches and entering the SONiC ecosystem, **"SONiC-ready" means delivering a complete 
hardware-plus-driver-plus-SAI integration package**—not just shipping a box with a Linux prompt.

A switch vendor must implement several key pieces to make a platform SONiC-ready and keep bring-up, upgrades, 
and support manageable for customers.

---

### 1. Bootloader & OS Installation (`ONIE` + Disk Layout)

SONiC expects a standard bootloader and installation interface so customers can install and upgrade images consistently:

* **ONIE Integration:** Ship with **ONIE (Open Network Install Environment)** supporting installer discovery and 
  installation (`onie-nos-install`) over local media, HTTP/FTP/TFTP, or DHCP.
* **Platform String & Partitioning:** Define a unique, consistent ONIE platform identifier string and proper storage 
  partitioning (e.g., SSD/eMMC layout) so SONiC's image installer and upgrade scripts (`sonic-installer`) can install side-
  by-side images and roll back cleanly without bricking the unit.

---

### 2. Switching ASIC & SAI Implementation (`libsai` + `syncd` Compatibility)

SONiC's forwarding plane (`syncd`) programs hardware exclusively through the **Switch Abstraction Interface (SAI)**:

* **Working SAI Adapter (`libsai`):** Provide a stable SAI library and ASIC SDK/driver stack built against the target 
  kernel and SONiC release line.
* **Feature & Counter Parity:** Implement the SAI objects and attributes required by your target market (L2 FDB, L3 routing/
  ECMP, ACLs, VLANs, LAGs, port counters, and—if targeting AI/lossless fabrics—PFC, ECN, buffers, and telemetry/drop 
  counters).
* **Warm-Reboot / Graceful Restart Support (as applicable):** Ensure SDK/SAI state handling supports clean restarts or warm 
  upgrades without dropping forwarding state unexpectedly.

---

### 3. Platform Drivers & `sysfs` Exposure (Board Glue)

A switch is more than a forwarding chip—it has fans, power supplies (PSUs), thermal sensors, LEDs, CPLDs/FPGAs, system EEPROMs, and transceiver cages (SFP/QSFP/OSFP).

* **Kernel & Platform Drivers:** Provide Linux kernel drivers (via I2C, LPC, PCIe, or BMC interfaces) that initialize and 
  de-initialize cleanly without requiring a host reboot after module load.
* **Standardized `sysfs` & Transceiver Control:** Expose hardware attributes via `sysfs` and support transceiver operations 
  (presence detection, EEPROM/DOM reading, low-power mode `LPMODE`, reset, and interrupts). Using SONiC's **PDDF (Platform 
  Device Driver Framework)** where supported helps avoid writing bespoke boilerplate drivers from scratch.

---

### 4. SONiC Platform API (`sonic_platform` Python Wheel)

SONiC's hardware-monitoring daemons and CLI utilities (`show platform ...`, `sfputil`, `psuutil`, `fancontrol`, `ledd`) 
talk to chassis hardware through a Python API layer:

* **Implement `sonic_platform` Classes:** Build the platform Python package (`chassis`, `psu`, `fan`, `thermal`, `sfp`, 
  `eeprom`, `led`, `component`, `watchdog`) inheriting from SONiC's platform base classes.
* **Package as a `.whl`:** Build it into a installable wheel (`sonic_platform-...whl`) placed under the device directory 
  (`/usr/share/sonic/device/<platform>/`) during image build.

---

### 5. Port Mapping & ASIC Config Files (`sonic-buildimage` Integration)

SONiC needs exact hardware-to-logical-port definitions for every SKU variant:

* **`port_config.ini` & ASIC Init Files:** Map front-panel ports, lanes, speeds, breakout modes, and SerDes/lane polarity 
  settings accurately to the physical cage layout.
* **Clean `sonic-buildimage` Packaging:** Package platform modules as `.deb` packages with declared dependencies and 
  platform makefiles under `platform/<asic>/<vendor>/<board>/` so images build reproducibly in CI/CD.

---

### 6. Validation, Upgradeability & Customer Support Readiness

For a startup, **making the first boot work is only 40% of the job**; making it easy for customers to adopt and upgrade is 

what wins business:

* **Automated Bring-Up & Regression Tests:** Validate port up/down, optics EEPROM/DOM, thermal/fan control, L2/L3 
  forwarding, and SAI stress/scale tests across releases.
* **Clear Upgrade & Rollback Matrix:** Document tested ONIE + SONiC image upgrade paths, known errata, and optics/DAC 
  compatibility matrices so customers aren't guessing.
* **Community / Lab Verification:** Contributing testbeds or validating against SONiC test suites (such as SONiC Management 
  Framework / testbeds like UNH-IOL) builds buyer confidence.

---

### Practical Startup Roadmap Advice

If you are advising or building a startup in this space:

1. **Start with a silicon partner that already maintains a solid SAI + SDK** rather than fighting incomplete ASIC  
  abstractions on day one.
2. **Standardize on PDDF + clean `.deb` / `.whl` packaging** early so adding a second SKU (e.g., a 32-port vs. 64-port 
  variant) reuses most of your platform code.
3. **Invest in repeatable build & test automation** from day one—manual bring-up scripts become a major bottleneck as soon 
  as you ship to external customers or upgrade OS versions.

Watch [Enabling open network switch hardware and software designs](https://www.youtube.com/watch?v=Tzf_mV8QYCg) 
for a practical walkthrough of enabling open switch hardware from board support up through network features.