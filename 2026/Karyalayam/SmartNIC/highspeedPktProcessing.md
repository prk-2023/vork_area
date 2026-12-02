# SmartNIC Software Architecture: From Traditional NICs to 800G+ Programmable Network Adapters

A technical roadmap for IC design houses transitioning from SmartNIC hardware development to a complete, 
production-ready networking platform

Two-part technical article | Hardware architecture, Linux networking, packet processing, virtualization, 
acceleration, and software ecosystem

## Article structure

The objective of this article is to help an IC design house that is approaching the final stages of SmartNIC silicon 
development understand the software ecosystem it needs to support.

The challenge is bigger than developing a high-speed Ethernet controller. Modern SmartNICs are programmable 
networking platforms that must integrate with Linux, hypervisors, virtual switches, cloud infrastructure, container 
networking, storage systems, and high-performance user-space applications.

The software architecture needs to evolve alongside the silicon architecture.

I will split the article into two parts:

- Part 1 — Evolution and foundations: How packet processing evolved, why SmartNICs emerged, how the Linux networking 
stack works, and how concepts such as PF, VF, SR-IOV, OVS, hardware switching, and flow offloading fit together.
- Part 2 — Advanced packet processing and implementation roadmap: DPDK, VPP, eBPF, XDP, AF\_XDP, VFIO, vDPA, RDMA, 
firmware flow management, software architecture, development strategy, and a practical roadmap for an IC design 
house.

The diagrams will use Mermaid source in standard Markdown code blocks so they can be saved, edited, and rendered in 
GitHub or Obsidian.

# Part 1 — Understanding the evolution of SmartNIC packet processing

## 1. The networking industry is undergoing an architectural transition

For many years, a Network Interface Card (NIC) had a relatively straightforward responsibility:

1. Receive Ethernet frames from the physical network.
2. Transfer packet data into host memory using DMA.
3. Notify the host CPU.
4. Allow the operating system's network stack to process the packets.
5. Transmit outgoing packets through the NIC.

The NIC was primarily a connectivity device. The host CPU performed most of the networking intelligence.

This architecture worked well when network speeds were relatively modest.

However, networking requirements have changed significantly.

Modern data centers require:

- 100G, 200G, 400G, 800G and eventually higher-speed Ethernet.
- Virtual machines and containers sharing physical network interfaces.
- Very high packet-per-second processing rates.
- Low-latency packet forwarding.
- Network virtualization and isolation.
- Hardware-based switching and routing.
- Overlay networking such as VXLAN and Geneve.
- Storage acceleration and RDMA.
- Programmable packet processing.
- Lower CPU utilization and power consumption.

At these speeds, simply transferring every packet to the host CPU and processing it through the traditional Linux 
networking stack becomes increasingly expensive.

The industry therefore started moving packet processing closer to the network interface hardware.

This is the fundamental motivation behind SmartNICs.

## 2. The historical evolution: How we arrived at SmartNICs

Understanding the history is important because many of today's technologies are not competing alternatives. They 
evolved to solve different problems at different layers.

Read this as dependency order; the eras overlap rather than replace one another.

```mermaid
flowchart LR
    A["2000s<br/>kernel + NAPI"] --> B["2007-2012<br/>SR-IOV: PF / VF"]
    B --> C["2010-2014<br/>DPDK + VFIO, RDMA / RoCE"]
    C --> D["2015-2018<br/>switchdev, tc flower, OVS offload"]
    D --> E["2016-2020<br/>eBPF, XDP, AF_XDP"]
    E --> F["2018-2022<br/>vDPA, subfunctions, DPU"]
    F --> G["2023+<br/>400G-800G, P4, GPUDirect, INT"]
```

### Generation 1: Traditional NIC — Hardware handles connectivity

The traditional NIC mainly provides:

- Ethernet MAC and PHY connectivity.
- PCIe communication with the host.
- DMA engines.
- Receive and transmit descriptor rings.
- Interrupt generation.
- Basic checksum offloads.
- TCP segmentation offload (TSO).
- Receive-side scaling (RSS).

The operating system owns the packet processing.

A simplified receive path looks like this:


```mermaid
flowchart TD
    A["Ethernet Network"] --> B["NIC Hardware"]
    B --> C["DMA to Host Memory"]
    C --> D["Linux NIC Driver"]
    D --> E["Linux Networking Stack"]
    E --> F["Socket Layer"]
    F --> G["User Application"]
```

The key observation is that the NIC transports packets, while the host CPU decides what happens to them.

### Generation 2: Multiqueue NIC — Improving parallelism

As network speeds increased, a single receive queue and a single CPU processing path became insufficient.

The industry introduced multiple hardware queues.

Important technologies included:

- Multiple RX and TX queues.
- RSS (Receive Side Scaling).
- MSI-X interrupts.
- CPU affinity.
- NAPI (New API) polling.
- Interrupt moderation.

Instead of processing every packet through one CPU, the NIC distributes packets across multiple queues, which can be 
processed by different CPU cores.

Conceptually:


```mermaid
flowchart TD
    A["Ethernet Traffic"] --> B["NIC RSS Engine"]
    B --> C["RX Queue 0"]
    B --> D["RX Queue 1"]
    B --> E["RX Queue 2"]
    B --> F["RX Queue N"]

    C --> G["CPU Core 0"]
    D --> H["CPU Core 1"]
    E --> I["CPU Core 2"]
    F --> J["CPU Core N"]

    G --> K["Linux Network Stack"]
    H --> K
    I --> K
    J --> K
```

This was an important step because it established the hardware queue model that remains fundamental to modern 
SmartNIC designs.

An important hardware design implication: Multiple queue pairs, queue isolation, interrupt management, RSS 
configuration, and scalable DMA become foundational SmartNIC capabilities rather than optional features.

### Generation 3: SR-IOV — Hardware virtualization of the NIC

The next major challenge was virtualization.

Consider a data center server hosting 20 virtual machines.

If every VM sends and receives packets through a single physical NIC driver and the host's networking stack, the 
hypervisor and host CPU can become bottlenecks.

The industry needed a way for multiple virtual machines to access NIC hardware directly while maintaining isolation.

This led to SR-IOV — Single Root I/O Virtualization.

SR-IOV is a PCI Express specification that allows one physical PCIe device to expose multiple virtualized PCIe 
functions.

It introduces two important concepts:

- PF (Physical Function): The fully featured PCIe function that manages and controls the device.
- VF (Virtual Function): A lightweight PCIe function that can be assigned to a virtual machine or another software 
entity.

A simplified architecture:


```mermaid
flowchart TD
    A["Physical Ethernet NIC"] --> B["PF - Physical Function"]

    B --> C["VF 0"]
    B --> D["VF 1"]
    B --> E["VF 2"]
    B --> F["VF N"]

    C --> G["Virtual Machine 0"]
    D --> H["Virtual Machine 1"]
    E --> I["Virtual Machine 2"]
    F --> J["Virtual Machine N"]

    B --> K["Host Management Driver"]
```

The critical architectural change is that each VF can have its own queues and DMA resources.

The VM can communicate directly with its assigned VF, avoiding much of the traditional software forwarding path.

#### PF responsibilities

The PF typically handles:

- Enabling and disabling VFs.
- Configuring VF resources.
- MAC address assignment.
- VLAN configuration.
- Queue allocation.
- Interrupt configuration.
- Rate limiting.
- Device-wide management.
- Hardware switching configuration.

The exact responsibilities depend on the NIC architecture.

#### VF responsibilities

The VF is the interface presented to a VM or another assigned environment.

It typically provides:

- RX/TX queues.
- DMA operations.
- Interrupts.
- Basic packet offloads.
- Independent PCIe function identification.
- Restricted configuration capabilities.

The VF should not have unrestricted control over the physical NIC.

#### Why SR-IOV matters to a SmartNIC IC design house

SR-IOV is no longer an optional virtualization feature for many data center NIC products.

It influences several silicon blocks:

- PCIe PF/VF configuration space.
- Function-level resource allocation.
- Queue and descriptor management.
- DMA address translation and protection.
- Interrupt virtualization.
- Per-function isolation.
- Hardware scheduling.
- Per-VF statistics.
- Management and recovery mechanisms.

It also introduces significant software requirements.

The Linux driver must manage the PF, create and configure VFs, and expose them to the virtualization infrastructure.

The hypervisor must be able to assign VFs to virtual machines.

Important distinction: SR-IOV creates multiple PCIe functions. It does not, by itself, define the complete 
packet-switching architecture between those functions.

That is where hardware switching and virtual switching enter the picture.

### Generation 4: Virtual switching — OVS and Linux networking

Once multiple VMs have their own virtual NICs, another problem appears.

How should packets move between:

- VM 1 and VM 2?
- A VM and the external network?
- Multiple virtual networks?
- Virtual machines on different physical servers?

A virtual switch provides this connectivity.

One of the most important technologies in this area is Open vSwitch (OVS).

OVS is a production-grade software virtual switch designed for virtualized environments.

It provides capabilities such as:

- Layer 2 switching.
- VLAN processing.
- MAC learning.
- OpenFlow-based control.
- Tunneling.
- VXLAN and Geneve support.
- Traffic filtering.
- Quality of Service.
- Connection tracking integration.
- Hardware offloading.

A simplified OVS deployment looks like this:


```mermaid
flowchart TD
    A["VM 1"] --> B["Virtual NIC"]
    C["VM 2"] --> D["Virtual NIC"]

    B --> E["OVS Virtual Switch"]
    D --> E

    E --> F["Physical NIC Driver"]
    F --> G["External Network"]

    H["OVS Control Plane"] --> E
```

OVS can run in the host kernel using the Linux kernel datapath, or use a user-space datapath such as DPDK.

For a conventional kernel-based deployment, the forwarding path can look like this:


```mermaid
flowchart TD
    A["VM Packet"] --> B["Virtual NIC"]
    B --> C["Linux Kernel"]
    C --> D["OVS Kernel Datapath"]
    D --> E["Physical NIC Driver"]
    E --> F["Network"]

    G["OVS User-Space Daemon"] --> H["Flow Management"]
    H --> D
```

The important point is that OVS separates the control plane from the packet forwarding path.

The control plane decides what should happen to packets.

The datapath performs packet forwarding.

This separation becomes extremely important when moving forwarding decisions into SmartNIC hardware.

### Generation 5: Hardware switching — Moving the virtual switch into the NIC

At 100G, 400G and 800G, performing every switching operation in the host CPU is increasingly undesirable.

A SmartNIC can include an embedded hardware switch that forwards packets without requiring the host CPU to process 
every packet.

For example:

- VM 1 sends a packet to VM 2.
- The packet enters the NIC through VF 1.
- The hardware switch identifies the destination.
- The packet is forwarded directly to VF 2.
- The host CPU does not need to handle the packet in the normal forwarding path.

This is known as hardware offloading.

A conceptual architecture:


```mermaid
flowchart TD
    A["VM 1"] --> B["VF 1"]
    C["VM 2"] --> D["VF 2"]

    B --> E["SmartNIC Hardware Switch"]
    D --> E

    E --> F["Physical Ethernet Port"]
    E --> G["VF-to-VF Forwarding"]

    H["Host CPU"] --> I["OVS Control Plane"]
    I --> J["NIC Driver / Firmware Interface"]
    J --> E
```

Here is the critical relationship:

OVS can remain the network control plane while the SmartNIC hardware becomes the packet forwarding datapath.

This is one of the most important architectural concepts for a SmartNIC vendor.

The customer may continue using familiar software such as OVS, while the NIC handles the actual forwarding in 
hardware.

## 3. Understanding the relationship between OVS, PF, VF and the hardware switch

These technologies are often discussed together, but they represent different responsibilities.

| Technology | Primary responsibility |
| --- | --- |
| PF | Physical device management |
| VF | Virtualized PCIe interface |
| SR-IOV | PCIe device virtualization |
| OVS | Virtual switching and network policy |
| Hardware switch | High-speed packet forwarding |
| NIC firmware | Hardware configuration and management |
| Linux driver | Host-to-device interface |
| Flow offloading | Moving forwarding rules into hardware |

A practical example:

Suppose a server has two VMs:

- VM A has VF 0.
- VM B has VF 1.
- Both VFs belong to the same physical SmartNIC.

The administrator configures OVS to connect these two VMs.

Without hardware offload:


```text
VM A
  |
VF 0
  |
NIC Driver
  |
Host CPU
  |
OVS Datapath
  |
Host CPU
  |
NIC Driver
  |
VF 1
  |
VM B
```

With hardware offload:


```text
VM A
  |
VF 0
  |
SmartNIC Hardware Switch
  |
VF 1
  |
VM B
```

The control plane still manages the network configuration, but packet forwarding is performed in the NIC.

This can dramatically reduce host CPU consumption and improve forwarding performance.

However, it introduces a new requirement: the hardware must be programmable through a well-defined software 
interface.

## 4. Linux networking: The foundation every SmartNIC vendor must understand

Before exploring DPDK, XDP, AF\_XDP and other technologies, it is important to understand how Linux handles packets.

A SmartNIC is not useful simply because its hardware can forward packets at 800G.

It must integrate into the Linux networking ecosystem.

The traditional Linux networking path looks like this:


```mermaid
flowchart TD
    A["Ethernet Port"] --> B["NIC RX Hardware"]
    B --> C["DMA to Host Memory"]
    C --> D["Linux NIC Driver"]
    D --> E["NAPI Polling"]
    E --> F["SKB - Socket Buffer"]
    F --> G["Linux Network Stack"]
    G --> H["IP Layer"]
    H --> I["TCP / UDP"]
    I --> J["Socket"]
    J --> K["Application"]
```

Some important Linux networking concepts:

### 4.1 Linux NIC driver

The NIC driver is the primary software interface between the Linux kernel and the physical NIC.

Typical responsibilities include:

- PCIe device initialization.
- Hardware resource allocation.
- RX/TX queue creation.
- DMA mapping.
- Interrupt configuration.
- NAPI integration.
- Packet transmission.
- Packet reception.
- Statistics.
- Link management.
- Device reset and recovery.
- Configuration of hardware offloads.

For a SmartNIC, the driver becomes much more complex because it may also need to manage:

- Multiple PFs and VFs.
- Embedded switching.
- Flow tables.
- Hardware counters.
- Firmware communication.
- Queue virtualization.
- Representor interfaces.
- Advanced packet offloads.

### 4.2 SKB — Linux Socket Buffer

SKB is the Linux kernel's central packet representation.

When a packet enters the normal Linux networking stack, it is generally represented by a `struct sk_buff`.

It contains information such as:

- Packet data references.
- Packet length.
- Protocol information.
- Network interface association.
- Header offsets.
- Checksum status.
- Routing metadata.
- VLAN information.

The SKB abstraction makes the Linux networking stack flexible, but packet processing through the kernel has CPU and 
memory-management overhead.

This becomes important at very high packet rates.

### 4.3 NAPI

NAPI is Linux's mechanism for efficient network packet processing.

Instead of generating an interrupt for every received packet, the NIC driver can schedule polling.

The kernel then processes multiple packets in a polling cycle, subject to a configured budget.

This reduces interrupt overhead under high traffic loads.

### 4.4 RSS

Receive Side Scaling distributes incoming packet processing across multiple hardware queues.

A hash is typically calculated using packet header fields such as:

- Source IP.
- Destination IP.
- Source port.
- Destination port.
- Protocol.

The resulting hash selects an RX queue.

This helps distribute traffic across multiple CPU cores.

For a SmartNIC, RSS is not just a feature checkbox. The design must consider:

- Number of queues.
- Hash algorithm.
- Indirection table size.
- Configurability.
- Queue-to-CPU mapping.
- Per-queue statistics.
- Flow affinity.

## 5. The Linux traffic control subsystem: Where `tc` fits

One important Linux subsystem that SmartNIC developers must understand is traffic control (`tc`).

`tc` is a Linux userspace utility that configures the kernel's traffic control subsystem.

It can be used for:

- Traffic shaping.
- Traffic scheduling.
- Rate limiting.
- Packet classification.
- Traffic policing.
- Filtering.
- Actions on packets.
- Hardware offloading.

For example, an administrator may want to limit a VF to 10 Gbps even though the physical NIC supports 400 Gbps.

Traffic control can configure such policies.

More importantly, `tc` supports programmable packet classification and actions using the `flower` classifier.

The flower classifier supports matching packet fields such as:

- Ethernet addresses.
- VLAN IDs.
- IP addresses.
- IP protocols.
- TCP/UDP ports.
- Tunnel information.

It can associate actions with matching packets.

For example:


```bash
tc qdisc add dev eth0 ingress

tc filter add dev eth0 ingress protocol ip \
    flower \
    ip_proto tcp \
    dst_port 443 \
    action drop
```

This example installs a rule to drop matching TCP traffic on ingress.

The important part for SmartNIC developers is that `tc` supports hardware offloading.

For example:


```bash
tc filter add dev eth0 ingress protocol ip \
    flower skip_sw \
    dst_ip 192.168.1.100 \
    action drop
```

The `skip_sw` option requests hardware offload rather than allowing the rule to be processed in software.

If the hardware cannot support the rule, installation should fail rather than silently falling back to software.

This is useful when validating actual hardware capabilities.

Before using `skip_sw`, hardware offload must be enabled on the netdev with `ethtool -K eth0 hw-tc-offload on`.
The complementary `skip_hw` flag forces software-only processing and is useful when validating fallback behaviour.

### 5.1 How `tc` connects Linux to SmartNIC hardware

The flow is conceptually:


```mermaid
flowchart TD
    A["Administrator"] --> B["tc Command"]
    B --> C["Linux Traffic Control"]
    C --> D["Flower Classifier"]
    D --> E["Linux NIC Driver"]
    E --> F["Firmware / Device Management"]
    F --> G["SmartNIC Hardware Flow Table"]
    G --> H["Hardware Packet Forwarding"]
```

This makes `tc` particularly important.

It provides a standard Linux mechanism for installing hardware forwarding and filtering rules.

A SmartNIC that supports `tc flower` offload becomes much easier to integrate into existing Linux networking 
infrastructure.

## 6. Representor interfaces: A critical concept in SmartNIC architecture

There is another concept that connects OVS, SR-IOV and hardware switching: the representor interface.

A representor is a Linux network interface that represents a hardware port or virtual function inside an embedded 
switch.

For example, a SmartNIC may expose:

- `eth0`: Physical Ethernet port.
- `pf0hpf`: PF host representor.
- `pf0vf0`: VF 0 representor.
- `pf0vf1`: VF 1 representor.

These names are illustrative; actual naming depends on the driver.

The key idea is that the host software can interact with a VF through its representor without directly processing 
all of that VF's traffic.

For example, OVS can connect VF representors to a virtual switch.

A modern variant of the VF is the **devlink subfunction (SF)**. SFs are created and destroyed dynamically by the host driver and carry their own representors. They give much higher function density than SR-IOV VFs, which matters for container and DPU-style service-function deployments. If the silicon can support SFs, expose them in the Hardware Capability Manifest; if it cannot, say so early because orchestration software will assume they exist.

This allows OVS to manage the forwarding configuration even though the actual traffic may be forwarded by the NIC 
hardware.

### Switchdev: The Linux hardware-switching model

Linux provides a framework called `switchdev` for integrating hardware switches into the Linux networking model.

It allows supported hardware to offload switching operations while retaining a Linux representation of the switch 
ports.

In a SmartNIC architecture, switchdev can expose:

- Physical port representors.
- VF representors.
- Bridge configuration.
- VLAN configuration.
- Forwarding database entries.
- Traffic filters.

The architecture becomes:


```mermaid
flowchart TD
    A["OVS / Linux Bridge"] --> B["Linux Networking"]
    B --> C["Representor Interfaces"]
    C --> D["Switchdev"]
    D --> E["NIC Driver"]
    E --> F["SmartNIC Firmware"]
    F --> G["Embedded Hardware Switch"]

    G --> H["Physical Ethernet"]
    G --> I["VF 0"]
    G --> J["VF 1"]
    G --> K["VF N"]
```

This is a major integration point for an IC design house.

Supporting switchdev and representors allows the SmartNIC to participate in the standard Linux switching ecosystem.

## 7. What does firmware actually do in a SmartNIC?

At this point, we have discussed PF, VF, OVS, `tc`, switchdev, and hardware switching.

But something needs to translate software configuration into actual hardware programming.

That is where firmware and device management come in.

A modern SmartNIC may contain:

- Embedded management processors.
- Packet-processing engines.
- Hardware switching tables.
- Classification engines.
- Queue schedulers.
- DMA engines.
- Traffic meters.
- Statistics counters.
- Flow aging mechanisms.

The firmware may be responsible for initializing, configuring and managing these resources.

Consider the following example.

An administrator executes:


```bash
tc filter add dev eth0 ingress protocol ip \
    flower dst_ip 10.10.10.20 \
    action drop
```

The high-level process is:

1. Linux receives the traffic control configuration.
2. The NIC driver interprets the requested rule.
3. The driver checks whether the requested match and action are supported.
4. The driver translates the configuration into a device-specific representation.
5. The driver communicates with firmware or hardware management interfaces.
6. The SmartNIC installs the rule into its hardware flow table.
7. Incoming packets are matched against the rule.
8. Matching packets are dropped by the hardware.

The exact implementation varies by device. Some drivers program hardware directly, some use firmware command 
interfaces, and some use a combination.

### The hardware flow table

A typical flow entry may contain:

| Field | Example |
| --- | --- |
| Source MAC | Any |
| Destination MAC | Any |
| Source IP | Any |
| Destination IP | 10.10.10.20 |
| IP protocol | Any |
| Source port | Any |
| Destination port | Any |
| Action | Drop |
| Counter | Enable |
| Priority | 100 |

The flow table is one of the most important hardware resources in a SmartNIC.

The silicon team must consider:

- Number of flow entries.
- Match-field flexibility.
- Exact match versus wildcard match.
- TCAM versus SRAM implementation.
- Flow priorities.
- Table partitioning.
- Counters.
- Aging.
- Atomic updates.
- Rule insertion and deletion rates.
- Resource exhaustion behavior.
- Firmware recovery.

A key product-design recommendation: Do not design the firmware flow-management interface as a collection of 
hardcoded commands for individual features. Build a coherent flow-management architecture that can support Linux 
`tc`, OVS offload, and future programmable packet-processing frameworks.

## 8. Putting Part 1 together: The modern SmartNIC architecture

We can now combine the technologies introduced so far.

```mermaid
flowchart TB
    subgraph HOST["Host Server"]
        VM1["Virtual Machine 1"]
        VM2["Virtual Machine 2"]

        OVS["OVS Control Plane"]
        TC["Linux tc / Switchdev"]
        DRV["Linux SmartNIC Driver"]

        VM1 --> VF0["VF 0"]
        VM2 --> VF1["VF 1"]

        OVS --> TC
        TC --> DRV
    end

    subgraph NIC["SmartNIC"]
        PF["PF Management"]
        FW["Firmware / Device Management"]
        SW["Hardware Switch"]
        FT["Hardware Flow Tables"]
        RXTX["RX / TX Queues"]
        DMA["DMA / PCIe"]
        ETH["Ethernet MAC / PHY"]

        PF --> FW
        FW --> FT
        FW --> SW
        SW --> FT
        FT --> RXTX
        RXTX --> DMA
        SW --> ETH
    end

    DRV --> PF
    VF0 --> SW
    VF1 --> SW
    SW --> ETH
```

The diagram illustrates the major functional relationships rather than a mandatory implementation topology.

The SmartNIC has three distinct but interconnected software responsibilities:

1. Device management: PF, VF, queues, DMA, interrupts, link and firmware management.
2. Network control and configuration: OVS, `tc`, switchdev, representors and hardware flow programming.
3. Packet processing: Hardware switching, classification, filtering, forwarding, scheduling and offloads.

This is the foundation upon which more advanced SmartNIC software capabilities are built.

## 9. What should an IC design house already have working at this stage?

If the silicon is approaching its final development stages, software planning should not start after silicon 
availability.

The software ecosystem needs to be developed in parallel.

The following is a useful first-stage readiness checklist.

| Area | Minimum expected capability |
| --- | --- |
| PCIe | Device enumeration and driver initialization |
| Linux driver | Basic upstream-compatible netdev driver |
| Ethernet | Link management and packet TX/RX |
| DMA | Reliable host-memory DMA |
| Queue management | Multiple RX/TX queues |
| Interrupts | MSI-X and NAPI |
| RSS | Configurable packet distribution |
| Offloads | Checksum and segmentation offloads |
| SR-IOV | PF and VF creation and management |
| Isolation | Per-function DMA and resource isolation |
| Firmware | Initialization, configuration and recovery |
| Statistics | Per-port, per-PF and per-VF counters |
| Flow management | Basic hardware rule insertion and deletion |
| Linux integration | ethtool, devlink and standard networking tools |

For a product targeting cloud and virtualization customers, I would add these as early software milestones:

- Switchdev support.
- VF representors.
- `tc flower` hardware offload.
- OVS hardware offload integration.
- Firmware management and update mechanism.
- Robust error reporting and reset recovery.

These capabilities form the bridge between a functional NIC and a production-ready SmartNIC.

## 10. Recommended software development sequence

For an IC design house, the order of software implementation matters. Trying to implement DPDK, OVS offload, RDMA, 
and eBPF simultaneously before the basic Linux driver is stable creates unnecessary complexity.

A more practical sequence is:

1. Stage 1 — Basic NIC functionality
   PCIe enumeration, Linux driver, Ethernet link, DMA, packet TX/RX, queue management and interrupts.
2. Stage 2 — High-performance NIC functionality
   Multiqueue, RSS, MSI-X, checksum offloads, TSO, GRO compatibility, statistics and performance tuning.
3. Stage 3 — Virtualization
   SR-IOV, PF/VF management, VF isolation, VF assignment to VMs and per-VF resource management.
4. Stage 4 — Hardware switching
   Embedded switch, representors, switchdev, VLAN support, forwarding database and hardware flow tables.
5. Stage 5 — Linux offload integration
   `tc flower`, hardware rule management, counters, OVS offload and flow aging.
6. Stage 6 — Advanced packet processing
   DPDK, XDP, AF\_XDP, VFIO, VPP, vDPA and RDMA.

This sequence establishes a usable product at each stage instead of waiting until all advanced functionality is 
implemented.

## 11. The most important architectural lesson

There is a fundamental distinction between building a high-speed NIC and building a SmartNIC platform.

A high-speed NIC is primarily concerned with moving packets efficiently.

A SmartNIC must additionally provide programmable packet-processing capabilities and integrate with the software 
infrastructure that manages them.

For example, consider three different customer environments:

| Customer environment | Expected software interface |
| --- | --- |
| Conventional Linux server | Linux netdev driver, ethtool, RSS |
| Virtualized data center | SR-IOV, PF/VF, OVS, switchdev, `tc` |
| High-performance networking application | DPDK, VFIO, XDP, AF\_XDP |
| Cloud storage infrastructure | RDMA, vDPA |
| Programmable networking platform | eBPF, XDP, hardware flow offload |

The same silicon may need to support all these environments.

This means the software architecture should be designed around reusable hardware resources and clearly defined 
interfaces rather than independent implementations for every framework.

## 12. Technical references for Part 1

These are useful starting points for the software team. I recommend reading the Linux kernel documentation rather 
than relying exclusively on vendor-specific SmartNIC guides.

1. Linux Network Function Representors — [Kernel 
documentation](https://origin.kernel.org/doc/html/latest/networking/representors.html). 
Particularly important for understanding SmartNIC virtual ports, representors and hardware switching.
2. Linux Networking Scaling — [RSS, RPS, RFS and 
XPS](https://docs.kernel.org/networking/scaling.html). Explains multiqueue networking and 
CPU scaling.
3. Linux NAPI — [NAPI 
documentation](https://www.kernel.org/doc/html/v6.4/networking/napi.html). Explains 
interrupt-driven and polling-based packet processing.
4. OVS TC Hardware Offload — [Open vSwitch 
documentation](https://docs.openvswitch.org/en/stable/howto/tc-offload/). Explains how OVS 
translates forwarding rules into Linux TC flower offload.

## Part 1 — Key takeaway

The most important concepts to understand before moving into advanced packet processing are:

- PF/VF and SR-IOV establish the virtualization foundation.
- OVS provides the software-defined virtual switching control plane.
- Representors and switchdev connect Linux networking to the SmartNIC's internal switch.
- `tc flower` provides a standard interface for programming hardware packet-processing rules.
- Firmware and hardware flow management translate software networking policies into hardware forwarding operations.

These technologies form the foundation of a modern SmartNIC software ecosystem.

Part 1 completed. Shall we proceed to Part 2?

Part 2 will cover the more advanced technologies, with particular emphasis on how they differ, how they fit 
together, and what an IC design house should implement.

It will include:

1. DPDK — User-space packet processing and poll-mode drivers.
2. VFIO — Safe PCIe device access from user space.
3. VPP — Vector Packet Processing and high-performance software forwarding.
4. eBPF and XDP — Programmable packet processing inside the Linux networking path.
5. AF\_XDP — High-performance packet exchange between kernel and user space.
6. vDPA — Hardware acceleration of virtio-based networking.
7. RDMA — Remote Direct Memory Access and its relationship to SmartNICs.
8. Hardware flow management and firmware architecture.
9. How all these technologies coexist in one SmartNIC.
10. A practical software development roadmap, including Linux driver, firmware, SDK, validation and interoperability 
milestones.

-=-=-=-=-=-=-=-=-=-=-=-

# SmartNIC Software Architecture — Part 2

## Advanced packet processing, acceleration frameworks, firmware architecture and product development roadmap

From a functioning SmartNIC to a programmable, high-performance networking platform

Part 1 established the foundation: PCIe, Linux drivers, PF/VF, SR-IOV, OVS, switchdev, representors, `tc`, and 
hardware switching.

Now we move into the technologies that make a SmartNIC particularly valuable in modern data centers.

The most important thing to understand is that DPDK, VPP, XDP, AF\_XDP, VFIO, vDPA and RDMA are not simply 
alternative ways to process packets. They solve different problems and operate at different architectural layers.

For an IC design house, the objective should be to build a hardware and firmware platform that can support multiple 
software ecosystems without redesigning the silicon interface for every framework.

## 1. The bigger picture: Where do all these technologies fit?

Before examining individual technologies, let's establish their relationships.

Consider the following simplified classification:

| Technology | Primary purpose | Where it operates |
| --- | --- | --- |
| DPDK | High-speed user-space packet processing | User space |
| VFIO | Safe device assignment and user-space PCIe access | Linux kernel interface |
| VPP | High-performance software packet forwarding | User space |
| eBPF | Programmable kernel processing | Linux kernel |
| XDP | Early packet processing | NIC RX / Linux driver path |
| AF\_XDP | High-performance packet delivery to user space | Kernel-user-space boundary |
| vDPA | Accelerated virtio networking | Hardware and kernel |
| RDMA | Direct remote memory access | NIC hardware and user-space/kernel APIs |
| OVS-DPDK | Software virtual switching using DPDK | User space |
| OVS hardware offload | Hardware-accelerated virtual switching | Linux control plane and NIC hardware |

There are two broad directions in modern networking:

1. Move packet processing out of the traditional kernel networking stack into user space.
2. Move packet processing into programmable NIC hardware, reducing CPU involvement.

DPDK and VPP are examples of the first direction.

XDP and eBPF provide programmable processing within the Linux networking architecture.

Hardware switching, flow offloading and RDMA represent different forms of hardware acceleration.

Understanding these distinctions is essential.

## 2. DPDK — Data Plane Development Kit

DPDK is one of the most important technologies for high-performance networking.

It was originally developed to address a fundamental limitation of traditional kernel-based packet processing: the 
overhead of processing very large numbers of packets through the conventional Linux networking stack.

### 2.1 Why was DPDK developed?

Consider a 100G Ethernet interface.

At maximum throughput, minimum-sized Ethernet frames can arrive at an extremely high packet rate.

For minimum Ethernet frames, including the inter-frame gap, the approximate packet rate is:

$$
PPS = \frac{100 \times 10^9}{84 \times 8}
$$

$$
PPS \approx 148.8 \text{ Mpps}
$$

This assumes minimum 64-byte Ethernet frames plus 20 bytes of preamble/SFD and inter-frame gap.

At 400G:

$$
PPS \approx 595.2 \text{ Mpps}
$$

At 800G:

$$
PPS \approx 1.19 \text{ Bpps}
$$

These are theoretical line-rate packet rates, not guaranteed application performance.

Processing more than one billion packets per second through conventional kernel networking would be an enormous 
challenge.

Traditional Linux networking involves several activities:

- Interrupt processing.
- NAPI polling.
- SKB allocation and management.
- Kernel networking stack traversal.
- Memory allocation and recycling.
- Socket processing.
- Context switching and synchronization.

These activities are useful for general-purpose networking, but can introduce substantial overhead in specialized 
high-performance applications.

DPDK takes a different approach.

### 2.2 How DPDK works

DPDK allows applications to process packets directly in user space.

Instead of delivering every packet through the conventional Linux socket stack, the application accesses NIC queues 
through a Poll Mode Driver (PMD).

The PMD continuously polls hardware descriptors to determine whether packets have arrived.

A simplified architecture:


```mermaid
flowchart TD
    A["Ethernet Network"] --> B["SmartNIC Hardware"]
    B --> C["RX Descriptor Ring"]
    C --> D["DPDK Poll Mode Driver"]
    D --> E["DPDK Application"]
    E --> F["Packet Processing"]
    F --> G["TX Descriptor Ring"]
    G --> B
```

The key difference is that the application does not need the traditional Linux networking stack for its packet data 
path.

### 2.3 Important DPDK concepts

A. Poll Mode Driver (PMD)

The PMD is the driver component responsible for managing NIC queues and packet descriptors.

It typically handles:

- RX queue initialization.
- TX queue initialization.
- Descriptor management.
- DMA buffer management.
- Packet reception.
- Packet transmission.
- Hardware offloads.
- Device statistics.

For a SmartNIC vendor, implementing a DPDK PMD is a major software deliverable.

It is how DPDK applications communicate with your NIC.

B. Hugepages

DPDK commonly uses hugepages to reduce memory-management overhead and improve memory access efficiency.

Instead of relying exclusively on conventional 4 KB memory pages, DPDK can use larger pages such as 2 MB or 1 GB, 
depending on platform support.

C. Mbuf

The DPDK packet buffer abstraction is called `rte_mbuf`.

It represents packet data and associated metadata.

This is conceptually similar to Linux SKB, but is designed for DPDK's user-space packet processing model.

D. Polling

DPDK applications typically run polling loops.

For example:


```c
while (running) {
    uint16_t nb_rx = rte_eth_rx_burst(
        port_id,
        queue_id,
        packets,
        MAX_BURST
    );

    for (int i = 0; i < nb_rx; i++) {
        process_packet(packets[i]);
    }

    rte_eth_tx_burst(
        port_id,
        queue_id,
        packets,
        nb_rx
    );
}
```

This is illustrative DPDK-style code.

The application repeatedly checks the RX queue, processes received packets, and transmits packets through the TX 
queue.

### 2.4 What does DPDK require from SmartNIC hardware?

This is where the IC design team needs to pay close attention.

| Hardware capability | Importance |
| --- | --- |
| Multiple RX/TX queues | Essential |
| DMA engines | Essential |
| Descriptor rings | Essential |
| Queue-to-core affinity | Important |
| MSI-X | Important for control and interrupt modes |
| Hugepage-compatible DMA | Important |
| RSS | Important |
| Checksum offload | Important |
| TSO/LRO support | Workload dependent |
| Hardware timestamping | Workload dependent |
| Flow steering | Highly valuable |
| Hardware counters | Highly valuable |
| SR-IOV | Important for virtualization |

One important clarification: DPDK does not require the NIC to use interrupts for its normal high-performance polling 
path.

The hardware and driver must support efficient queue-based operation.

### 2.5 What should the SmartNIC software team implement?

At minimum:

1. DPDK-compatible PMD.
2. RX/TX burst operations.
3. Queue setup and teardown.
4. DMA memory registration and mapping.
5. Device configuration.
6. Hardware offload capability reporting.
7. RSS configuration.
8. Statistics.
9. Device reset and recovery.
10. Integration testing with standard DPDK applications.

Recommendation: Treat DPDK PMD development as an independent software project, not simply an extension of the Linux 
netdev driver.

The two drivers can share hardware-management code, but their packet-processing interfaces and memory models are 
different.

### 2.6 SIMD in DPDK

SIMD appears inside several DPDK libraries rather than as a single top-level feature. The most visible examples are the hash library (`rte_hash`, CRC32C via SSE4.2 on x86), the ACL library (`rte_acl`, with AVX2/AVX-512 implementations), and the optimised checksum and memory routines used by `mbuf` and the IP helpers. These reduce cycles per packet for hashing, classification and header arithmetic without changing the PMD burst API.

For a SmartNIC vendor this matters for two reasons. First, the PMD should expose offload capabilities accurately: if checksum, RSS hashing or ACL classification are already implemented in the ASIC, the DPDK application should not pay for a SIMD fallback. Second, the PMD and any bundled libraries must select implementations at runtime. Use DPDK's CPU feature flags (for example `rte_cpu_get_flag_enabled()`) and always keep a scalar fallback for unsupported CPUs and for ARM targets using NEON/SVE instead of x86 intrinsics.

Do not treat SIMD as a substitute for a good descriptor and buffer model. At 400G/800G, DMA efficiency, queue affinity and memory bandwidth usually dominate; SIMD only helps once those fundamentals are correct.

## 3. VFIO — How user space gets access to PCIe hardware

DPDK needs a way to access hardware resources from user space.

This introduces VFIO.

VFIO originally stood for Virtual Function I/O, but it is now a general framework for safe user-space device access with IOMMU-backed DMA isolation.

It is a Linux kernel framework that provides a controlled interface for exposing devices to user space, with 
IOMMU-based DMA isolation where supported.

### 3.1 Why is VFIO required?

Normally, the Linux kernel owns the PCIe device.

The kernel driver controls:

- PCIe configuration.
- DMA.
- Interrupts.
- BAR mappings.
- Device initialization.

However, DPDK applications want direct access to device resources.

VFIO provides a mechanism to safely manage that access.

A simplified architecture:


```mermaid
flowchart TD
    A["DPDK Application"] --> B["VFIO User-Space Interface"]
    B --> C["Linux VFIO Framework"]
    C --> D["IOMMU"]
    C --> E["PCIe Device"]
    D --> F["DMA Isolation"]
    E --> G["NIC BAR / Registers"]
    E --> H["RX / TX Queues"]
```

### 3.2 Relationship between VFIO and SR-IOV

Consider a SmartNIC with one PF and 32 VFs.

The host can:

- Use the PF with a conventional Linux driver.
- Assign individual VFs to virtual machines.
- Bind a VF to a user-space DPDK application through an appropriate device-access framework.

This creates different usage models for the same silicon.

For example:

| Usage | Device interface |
| --- | --- |
| Conventional Linux networking | PF/VF Linux driver |
| DPDK application | VFIO-accessible PCIe function |
| Virtual machine direct assignment | VFIO-managed PCIe assignment |
| Hardware switching | PF/representors and firmware |

A critical security consideration is that VFIO is not merely a mechanism for mapping PCIe BARs into user space.

The DMA address space must be properly isolated.

Interrupt handling, reset behavior, device ownership and IOMMU configuration are also important.

SmartNIC design implication: Ensure that PFs and VFs can be independently managed, reset and assigned without 
compromising the security or availability of other functions.

## 4. VPP — Vector Packet Processing

VPP is a high-performance software packet-processing framework.

It is particularly interesting because it combines ideas from DPDK with a graph-based packet-processing architecture.

VPP is an open-source project associated with FD.io.

### 4.1 Why is it called Vector Packet Processing?

Traditional packet-processing code often processes one packet at a time.

VPP uses a vector-based model.

Instead of invoking processing logic separately for each packet, VPP processes batches of packets through processing 
nodes.

For example:


```text
Receive packets
       |
       v
Ethernet input node
       |
       v
IP lookup node
       |
       v
Routing node
       |
       v
ACL node
       |
       v
Transmit node
```

The processing graph allows packets to move through different nodes depending on their characteristics and 
processing requirements.

### 4.2 VPP architecture


```mermaid
flowchart TD
    A["SmartNIC RX Queues"] --> B["DPDK Interface"]
    B --> C["VPP Input Node"]
    C --> D["Ethernet Processing"]
    D --> E["IP Lookup"]
    E --> F["Routing"]
    F --> G["ACL / Firewall"]
    G --> H["NAT / Tunnel Processing"]
    H --> I["VPP Output Node"]
    I --> J["DPDK TX Interface"]
    J --> K["SmartNIC TX Queues"]
```

### 4.3 DPDK versus VPP

This is a common source of confusion.

DPDK and VPP are not direct competitors.

DPDK provides low-level infrastructure for high-performance packet I/O and processing.

VPP provides a higher-level packet-processing framework that can use DPDK for NIC access.

| Feature | DPDK | VPP |
| --- | --- | --- |
| Main purpose | Packet I/O and processing libraries | Complete packet-processing framework |
| Programming model | Application-defined | Graph and node based |
| Packet batching | Supported | Fundamental design concept |
| NIC access | PMDs | Often through DPDK |
| Routing | Application implements or integrates | Built-in capabilities |
| ACL | Application implements or integrates | Available through framework features |
| NAT | Application implements or integrates | Available |
| Tunneling | Application implements or integrates | Available |
| Best suited for | Custom packet-processing applications | Software routers, gateways and datapaths |

### 4.4 Why should a SmartNIC company care about VPP?

Because customers may want to use your SmartNIC as the high-performance I/O engine for a software router, firewall, 
gateway or network appliance.

A well-supported DPDK PMD provides a foundation for VPP integration.

The hardware can additionally accelerate:

- RSS.
- Checksum operations.
- Packet classification.
- Flow steering.
- Tunneling.
- Packet counters.

However, VPP does not automatically offload every processing node into the SmartNIC.

Hardware acceleration requires explicit driver and framework integration.

### 4.5 Vector batching versus SIMD

VPP's name refers to batching: a graph node is invoked once for a vector of packets (typically ~256), which amortises instruction-cache misses and branch prediction across the batch. That is different from SIMD, where one instruction operates on several data elements at once. The two techniques are complementary: batching gives the node enough work to make SIMD worthwhile, while SIMD speeds up the work inside selected nodes.
bash

In VPP, SIMD is an implementation detail of particular nodes and plugins — checksum calculation, ACL matching and crypto are common examples — not a property of the graph itself. A node that is scalar today may gain a SIMD implementation later without changing the graph or the plugin API. For a SmartNIC integration, the practical rule is: offload the node to hardware when the ASIC can do it; otherwise let VPP use the best available host implementation.

The kernel-side equivalent does not apply to XDP: eBPF has no vector instructions and its JITs are generally scalar. Programmability in XDP comes from the verifier and the hook position, not from SIMD.

## 5. eBPF — Programmable packet processing inside Linux

We now move from user-space packet processing back into the Linux kernel.

eBPF (extended Berkeley Packet Filter) is a technology that allows programs to be loaded and executed inside the 
Linux kernel under a verification and execution model.

Originally associated with packet filtering, eBPF has evolved into a general-purpose programmable kernel execution 
environment.

It is used for:

- Network packet filtering.
- Packet classification.
- Network observability.
- Traffic monitoring.
- Security enforcement.
- Load balancing.
- Container networking.
- Traffic redirection.
- Performance monitoring.

### 5.1 Why is eBPF important for SmartNICs?

Consider a server running thousands of containers.

Each container may have its own network policy, security requirements and traffic-routing rules.

Traditionally, implementing all these policies can involve multiple kernel networking components and potentially 
substantial packet-processing overhead.

With eBPF, developers can implement programmable logic that executes at specific points in the kernel.

For example:

- Drop packets from an unwanted source IP.
- Redirect packets to a particular interface.
- Identify traffic belonging to a particular application.
- Apply container-specific network policies.
- Collect packet-processing statistics.

The important advantage is programmability without having to write a conventional kernel driver for every new 
networking feature.

### 5.2 How does eBPF work?

A typical eBPF development process looks like this:


```mermaid
flowchart TD
    A["Developer writes eBPF program in C"] --> B["Compile to BPF bytecode"]
    B --> C["User-space Loader"]
    C --> D["BPF System Call"]
    D --> E["Kernel BPF Verifier"]
    E --> F["JIT Compiler"]
    F --> G["Kernel Execution"]
    G --> H["Maps / Helpers / Events"]
```

The verifier checks whether a program satisfies kernel safety requirements before it is accepted.

The JIT compiler can translate BPF bytecode into native machine instructions.

eBPF programs can also communicate through BPF maps, which provide data structures such as hash maps, arrays and 
specialized lookup tables.

### 5.3 eBPF and SmartNIC hardware offloading

This is particularly interesting for SmartNIC vendors.

eBPF programs can be executed in the Linux kernel, and selected eBPF program types can potentially be offloaded to 
compatible networking hardware.

However, hardware offloading is not automatic.

The NIC driver must support the relevant offload mechanism, and the hardware must be capable of representing the 
program's operations.

For a SmartNIC company, this introduces a potential future capability:

Allow developers to express programmable network policies using familiar eBPF interfaces while executing supported 
operations in the SmartNIC hardware.

There are different levels of eBPF support:

1. Execute the program in the Linux kernel.
2. Use eBPF to redirect traffic to a user-space application.
3. Translate supported eBPF operations into hardware rules.
4. Execute supported programs using a hardware-specific programmable engine.

These are not equivalent capabilities. A product should clearly document which ones it supports.

## 6. XDP — eXpress Data Path

Linux Networking: Packet processing with XDP & eBPF on Azure | by Rick Jen | Medium

[medium.com](https://medium.com/%40rickijen/linux-kernel-networking-packet-processing-with-xdp-ebpf-on-azure-
2990732f3f29)

XDP is one of the most important eBPF-related technologies for high-performance networking.

XDP stands for eXpress Data Path.

It provides a programmable packet-processing hook very early in the Linux network receive path.

The important distinction is that XDP operates before the normal SKB-based networking path in native driver mode.

This allows certain packet-processing decisions to be made before the kernel performs more expensive networking 
operations.

### 6.1 Traditional Linux receive path versus XDP

Without XDP:


```mermaid
flowchart TD
    A["Ethernet NIC"] --> B["DMA"]
    B --> C["Linux Driver"]
    C --> D["SKB Creation"]
    D --> E["Linux Network Stack"]
    E --> F["Firewall / Routing"]
    F --> G["Socket"]
```

With native XDP:


```mermaid
flowchart TD
    A["Ethernet NIC"] --> B["DMA"]
    B --> C["Linux Driver RX"]
    C --> D["XDP Program"]
    D --> E{"XDP Action"}
    E -->|XDP_PASS| F["SKB / Linux Stack"]
    E -->|XDP_DROP| G["Drop Packet"]
    E -->|XDP_TX| H["Transmit from Same Interface"]
    E -->|XDP_REDIRECT| I["Redirect to Another Target"]
```

The XDP program makes an early decision.

### 6.2 Five important XDP actions

| Action | Meaning |
| --- | --- |
| XDP\_PASS | Continue into the normal Linux networking stack |
| XDP\_DROP | Drop the packet |
| XDP\_TX | Transmit the packet back through the same interface |
| XDP\_REDIRECT | Redirect the packet to another supported destination |
| XDP\_ABORTED | Drop the packet and emit a tracepoint; mainly a debugging aid |

These actions allow developers to implement high-speed packet filtering and redirection.

### 6.3 Three XDP execution modes

This distinction is particularly important when designing a SmartNIC driver.

A. Native XDP / Driver mode

The XDP program executes in the NIC driver's receive processing path.

This is the preferred high-performance software XDP model.

The driver must implement the required XDP support.

B. Generic XDP / SKB mode

XDP runs using the generic networking path after an SKB has been created.

This provides broader device compatibility but generally does not offer the same performance advantages as native 
XDP.

C. Hardware-offloaded XDP

Some NICs support offloading compatible XDP programs into hardware.

In this mode, supported program logic can be executed by the NIC rather than the host CPU.

Hardware-offloaded XDP requires explicit hardware and driver support.

### 6.4 What must a SmartNIC driver implement for XDP?

For native XDP support, the driver needs to integrate XDP processing with its RX buffer management and packet 
ownership model.

Important requirements include:

- XDP buffer representation.
- RX buffer allocation and recycling.
- XDP program attachment.
- XDP action handling.
- XDP redirect support.
- XDP transmit support.
- Correct DMA synchronization.
- Queue and buffer lifecycle management.

For hardware offload, additional capabilities are required.

The hardware must support the relevant program operations, and the driver must implement the corresponding 
translation and management mechanisms.

Recommendation: Native XDP should be considered an important software milestone for a modern SmartNIC, even if 
hardware XDP offload is initially outside the product scope.

## 7. AF_XDP — Connecting XDP with user-space packet processing

Now we arrive at one of the most interesting technologies in the Linux networking ecosystem.

AF\_XDP combines the programmability of XDP with the flexibility of user-space packet processing.

AF\_XDP stands for Address Family eXpress Data Path.

It provides a socket-based interface through which XDP programs can redirect packets into user-space applications.

Why is this useful?

Because some applications need:

- High-speed packet reception.
- User-space protocol processing.
- Custom network stacks.
- Application-specific filtering.
- Low-latency packet handling.
- Selective kernel bypass.

AF\_XDP provides a way to accomplish this without requiring the application to take ownership of the entire PCIe NIC 
through a conventional DPDK-style setup.

### 7.1 AF_XDP architecture


```mermaid
flowchart TD
    A["Ethernet Network"] --> B["SmartNIC RX Queue"]
    B --> C["Linux NIC Driver"]
    C --> D["XDP Program"]
    D --> E["XSKMAP"]
    E --> F["AF_XDP Socket"]
    F --> G["User-Space Application"]
    G --> H["AF_XDP TX Ring"]
    H --> I["SmartNIC TX Queue"]
```

The XDP program determines whether a packet should continue through Linux or be redirected to an AF\_XDP socket.

### 7.2 Understanding UMEM

One of the most important AF\_XDP concepts is UMEM.

UMEM is a user-space memory region containing packet buffers that can be shared with the networking subsystem.

Instead of allocating a new packet buffer for every received packet, the application manages a pool of reusable 
packet buffers.

AF\_XDP uses four rings:

| Ring | Responsibility |
| --- | --- |
| FILL | User space provides available buffers for RX |
| RX | Kernel/driver makes received packets available to user space |
| TX | User space submits packets for transmission |
| COMPLETION | Kernel/driver returns buffers after transmission |

Conceptually:


```mermaid
flowchart TD
    A["User Space Application"] --> B["UMEM Buffer Pool"]

    B --> C["FILL Ring"]
    C --> D["NIC RX Processing"]

    D --> E["RX Ring"]
    E --> A

    A --> F["TX Ring"]
    F --> G["NIC TX Processing"]
    G --> H["COMPLETION Ring"]
    H --> A
```

These rings coordinate buffer ownership between the kernel and user space.

### 7.3 Copy mode versus zero-copy mode

AF\_XDP supports two important modes.

Copy mode

The packet is copied between kernel-managed packet memory and UMEM.

This can be easier to support but introduces memory-copy overhead.

Zero-copy mode

The driver and hardware use UMEM buffers directly for packet I/O, avoiding the normal packet-data copy.

This requires appropriate driver, DMA and memory-management support.

Zero-copy support is not guaranteed merely because a device supports AF\_XDP.

The driver must explicitly implement the required functionality.

### 7.4 AF_XDP versus DPDK

This is an important architectural comparison.

| Feature | DPDK | AF\_XDP |
| --- | --- | --- |
| Main interface | DPDK Ethernet APIs | Linux socket API |
| Kernel involvement | Device I/O usually bypasses normal netdev path | XDP and kernel-managed socket infrastructure 
|
| Driver support | DPDK PMD | Native XDP and AF\_XDP support |
| Memory | DPDK mempool and mbuf | UMEM |
| Packet I/O | Polling | Ring-based interface |
| Zero-copy | Supported by appropriate PMDs and memory models | Supported by appropriate drivers |
| Integration | Specialized user-space applications | Linux networking and user-space applications |
| Best suited for | Dedicated high-performance datapaths | Selective kernel-to-user-space packet delivery |

AF\_XDP is particularly interesting because it offers a bridge between conventional Linux networking and specialized 
user-space packet processing.

### 7.5 SmartNIC implementation implications

For an IC design house, AF\_XDP support should influence:

- RX buffer architecture.
- DMA address mapping.
- Buffer recycling.
- Queue ownership.
- Multi-buffer packet support.
- Zero-copy operation.
- RX/TX synchronization.
- Driver memory-management interfaces.

At 400G and 800G, buffer ownership and DMA efficiency are critical design considerations.

Official references: [Linux AF_XDP documentation](https://docs.kernel.org/networking/af_xdp.html).

## 8. vDPA — Virtio Data Path Acceleration

Now let's move back to virtualization.

We already discussed SR-IOV, where virtual machines can be assigned physical PCIe virtual functions.

However, SR-IOV is not always the preferred virtualization architecture.

Some cloud environments want to retain the flexibility of virtio while accelerating its data path in hardware.

This is where vDPA becomes important.

vDPA stands for virtio Data Path Acceleration.

It provides a framework for devices that implement a virtio-compatible data path with a device-specific control path.

### 8.1 First understand virtio

Virtio is a standardized virtualization interface.

A virtual machine sees a virtual network device.

The hypervisor provides the device backend.

Conceptually:


```mermaid
flowchart TD
    A["Virtual Machine"] --> B["Virtio Network Driver"]
    B --> C["Virtqueues"]
    C --> D["Hypervisor / Host Backend"]
    D --> E["Physical NIC"]
    E --> F["External Network"]
```

Virtio provides a common interface between the VM and its virtual device.

The problem is that conventional software backends can introduce host CPU overhead.

### 8.2 How vDPA changes the architecture

With vDPA, the virtio-compatible data path can be accelerated by hardware.


```mermaid
flowchart TD
    A["Virtual Machine"] --> B["Virtio Driver"]
    B --> C["Virtqueues"]
    C --> D["vDPA Device"]
    D --> E["SmartNIC Hardware"]
    E --> F["Ethernet Network"]

    G["Host Management"] --> H["vDPA Control Interface"]
    H --> D
```

The VM continues using a virtio-compatible interface.

The SmartNIC handles the accelerated data path.

#### 8.2.1 Two vDPA deployment models

- **QEMU + `vhost-vdpa`**: QEMU exposes an emulated virtio device to the guest and passes virtqueue setup to a `/dev/vhost-vdpa-N` descriptor. The NIC accelerates the datapath while QEMU owns the device model.
- **`virtio-vdpa`**: the guest kernel drives the vDPA device directly through the virtio-vdpa bus, with no QEMU datapath involvement.

The choice affects doorbell handling, interrupt injection and live-migration support, so it should be settled with the silicon and firmware teams early.

### 8.3 vDPA versus SR-IOV

| Feature | SR-IOV | vDPA |
| --- | --- | --- |
| Virtualization model | PCIe virtual functions | Virtio-compatible device |
| Guest interface | Physical-function-derived VF | Virtio |
| Guest driver | Hardware-specific VF driver | Virtio driver |
| Hardware acceleration | Direct VF access | Accelerated virtio data path |
| Portability | Depends on VF device and driver | Benefits from virtio standardization |
| Main use case | Direct device assignment | Hardware-accelerated paravirtual networking |

### 8.4 Why should a SmartNIC vendor support vDPA?

Because cloud providers and virtualization platforms may want hardware acceleration without exposing a 
vendor-specific PCIe device directly to every guest.

A vDPA-capable SmartNIC can provide:

- Virtio-compatible queues.
- Hardware-assisted packet movement.
- DMA acceleration.
- Queue management.
- Interrupt handling.
- Virtual machine isolation.
- Backend integration with supported virtualization platforms.

The silicon architecture should consider virtqueue-compatible descriptor handling and the required device-control 
mechanisms early enough to avoid expensive architectural changes later.

Important: vDPA is not simply another name for SR-IOV. They expose different virtualization interfaces and have 
different guest-driver requirements.

## 9. RDMA — Remote Direct Memory Access

RDMA deserves special attention.

It is not merely another packet-processing framework.

It is a different approach to moving data between systems.

RDMA stands for Remote Direct Memory Access.

It allows one system to access memory in another system with minimal CPU involvement in the data-transfer path.

It is widely used in:

- High-performance computing.
- AI and GPU clusters.
- Distributed storage.
- Database infrastructure.
- High-performance data centers.
- Low-latency communication systems.

### 9.1 Traditional TCP communication versus RDMA

Consider two servers transferring a large amount of data.

With traditional TCP:


```mermaid
flowchart TD
    A["Application A"] --> B["Socket API"]
    B --> C["TCP/IP Stack"]
    C --> D["NIC A"]
    D --> E["Network"]
    E --> F["NIC B"]
    F --> G["TCP/IP Stack"]
    G --> H["Socket API"]
    H --> I["Application B"]
```

The operating systems participate in the data path.

With RDMA:


```mermaid
flowchart LR
    A["Application A"] --> B["RDMA NIC A"]
    B --> C["Network"]
    C --> D["RDMA NIC B"]
    D --> E["Registered Memory B"]
```

The RDMA hardware performs the transfer using registered memory regions.

This can reduce CPU overhead and latency significantly.

### 9.2 Important RDMA concepts

There are several concepts the SmartNIC software and hardware teams must understand.

A. Queue Pair (QP)

A Queue Pair consists of:

- Send Queue (SQ).
- Receive Queue (RQ).

The application posts work requests to these queues.

The RDMA device processes them.

B. Completion Queue (CQ)

A Completion Queue contains completion events indicating that operations have completed.

C. Protection Domain (PD)

A Protection Domain groups RDMA resources and provides a security boundary for their use.

D. Memory Region (MR)

An application registers memory with the RDMA subsystem.

The NIC receives information allowing it to access the registered memory under the permitted access rules.

E. Work Request (WR)

A work request describes an operation to be performed by the RDMA hardware.

Common operations include:

- Send.
- Receive.
- RDMA Write.
- RDMA Read.
- Atomic operations, where supported.

### 9.3 RDMA architecture


```mermaid
flowchart TD
    subgraph HOST_A["Server A"]
        APP_A["Application A"]
        VERBS_A["libibverbs"]
        QP_A["Queue Pair"]
        MR_A["Registered Memory"]
        APP_A --> VERBS_A
        VERBS_A --> QP_A
        VERBS_A --> MR_A
    end

    subgraph NIC_A["SmartNIC A"]
        DMA_A["DMA / RDMA Engine"]
    end

    subgraph NIC_B["SmartNIC B"]
        DMA_B["DMA / RDMA Engine"]
    end

    subgraph HOST_B["Server B"]
        QP_B["Queue Pair"]
        MR_B["Registered Memory"]
        APP_B["Application B"]
    end

    QP_A --> DMA_A
    DMA_A -->|RDMA Network| DMA_B
    DMA_B --> QP_B
    QP_B --> MR_B
    MR_B --> APP_B
```

### 9.4 RoCE — RDMA over Converged Ethernet

A SmartNIC with Ethernet connectivity may implement RDMA over Ethernet.

One important technology is RoCE.

There are two commonly discussed versions:

- RoCEv1: A link-layer protocol.
- RoCEv2: Encapsulates RDMA transport over UDP/IP, allowing routing across IP networks.

RoCEv2 is particularly relevant to modern data centers.

RDMA hardware must handle much more than Ethernet packet transmission.

It needs:

- Queue Pair management.
- Completion Queue management.
- Memory registration.
- DMA protection.
- Packet sequencing.
- Reliable transport functionality, where applicable.
- Retry and error handling.
- Congestion management.
- Performance counters.

For RoCE deployments, congestion management is especially important.

Depending on the network design, mechanisms such as ECN, DCQCN and PFC may be relevant.

For GPU-centric clusters, also evaluate **GPUDirect RDMA**, which lets the NIC DMA directly into GPU memory and removes another host-memory copy.

A SmartNIC targeting AI and HPC clusters should consider RDMA a major product capability rather than an optional 
networking enhancement.

### 9.5 RDMA software ecosystem

The Linux RDMA ecosystem includes:

| Component | Purpose |
| --- | --- |
| `ib_core` | Common RDMA device infrastructure |
| `rdma-core` | User-space RDMA libraries and utilities |
| `libibverbs` | User-space verbs API |
| `librdmacm` | Connection management |
| `ib_uverbs` | Kernel-user-space interface |
| `rdma_cm` | Kernel RDMA connection management |
| Vendor provider | Device-specific userspace implementation |
| NIC driver | Kernel hardware management |

For the silicon vendor, supporting RDMA means developing both kernel and user-space components.

A standard Linux Ethernet driver alone is not sufficient.

The Linux kernel documentation describes the [user-space verbs 
interface](https://docs.kernel.org/5.15/infiniband/user_verbs.html) and the [RDMA kernel 
interfaces](https://docs.kernel.org/driver-api/infiniband.html).

## 10. How all these technologies coexist in one SmartNIC

We have now covered the major technologies.

The next question is perhaps the most important one:

Does a SmartNIC need to choose between DPDK, XDP, AF\_XDP, OVS, vDPA and RDMA?

No.

They are different software interfaces to different processing models.

A well-designed SmartNIC platform can support several of them simultaneously, subject to hardware resource 
availability and compatible device ownership models.

Consider the following consolidated architecture.


```mermaid
flowchart TB
    subgraph APPLICATIONS["Applications and Workloads"]
        VM["Virtual Machines"]
        APP["DPDK Applications"]
        VPP["VPP Router"]
        XAPP["AF_XDP Application"]
        RDMAAPP["RDMA Applications"]
        CONTAINER["Containers"]
    end

    subgraph SOFTWARE["Host Software Ecosystem"]
        OVS["OVS"]
        TC["tc / Switchdev"]
        LINUX["Linux Network Stack"]
        XDP["eBPF / XDP"]
        DPDK["DPDK PMD"]
        VFIO["VFIO"]
        VDPA["vDPA"]
        RDMA["RDMA Core / Verbs"]
    end

    subgraph DRIVER["Device Software"]
        PFDRV["PF / VF Driver"]
        FW["Firmware and Device Manager"]
        RDMA_DRV["RDMA Driver"]
    end

    subgraph HARDWARE["SmartNIC Silicon"]
        PCI["PCIe / DMA"]
        QUEUES["RX / TX Queues"]
        FLOW["Flow Classification"]
        SWITCH["Hardware Switch"]
        RDMA_HW["RDMA Engine"]
        MAC["Ethernet MAC / PHY"]
    end

    VM --> OVS
    VM --> VDPA
    CONTAINER --> LINUX
    LINUX --> XDP
    XAPP --> XDP
    APP --> DPDK
    VPP --> DPDK
    DPDK --> VFIO
    RDMAAPP --> RDMA

    OVS --> TC
    TC --> PFDRV
    XDP --> PFDRV
    DPDK --> PFDRV
    VDPA --> PFDRV
    RDMA --> RDMA_DRV

    PFDRV --> FW
    RDMA_DRV --> FW

    FW --> PCI
    FW --> FLOW
    FW --> SWITCH
    PCI --> QUEUES
    QUEUES --> MAC
    FLOW --> SWITCH
    RDMA_DRV --> RDMA_HW
    RDMA_HW --> MAC
    SWITCH --> MAC
```

This is a conceptual ecosystem map, not a prescription that every interface must use the same driver or that every 
path is simultaneously active.

In particular:

- A device bound to VFIO for DPDK normally cannot simultaneously be owned by the conventional kernel netdev driver 
as the same PCIe function.
- A hardware-offloaded flow may bypass the host CPU, while software-managed traffic continues through the Linux 
stack.
- RDMA has its own resource model and interfaces.
- vDPA has its own virtio device-control and data-path requirements.

The hardware and software must have a clear resource-ownership model.

## 11. The most important software architecture decision: Build a common hardware abstraction layer

For an IC design house, this is arguably the most important engineering recommendation in the entire article.

Imagine implementing all of the following independently:

- Linux driver.
- DPDK PMD.
- RDMA driver.
- vDPA driver.
- Firmware management utility.
- Hardware flow management.
- OVS integration.
- XDP support.

If every component has its own hardware initialization, queue management, firmware command handling and statistics 
implementation, the software becomes difficult to maintain.

A better approach is to create common device-management infrastructure.

### 11.1 Recommended software architecture


```mermaid
flowchart TB
    subgraph USER["User-Space Software"]
        DPDK["DPDK PMD"]
        OVS["OVS Integration"]
        MGMT["Management SDK / CLI"]
        RDMA_U["RDMA Userspace Provider"]
    end

    subgraph KERNEL["Linux Kernel"]
        NETDEV["Linux Netdev Driver"]
        TC["TC / Switchdev"]
        XDP["XDP / AF_XDP"]
        VFIO["VFIO Interface"]
        VDPA["vDPA Driver"]
        RDMA_K["RDMA Kernel Driver"]
    end

    subgraph COMMON["Common Device Software"]
        CORE["Device Core"]
        CMD["Command Interface"]
        QUEUE["Queue Manager"]
        DMA["DMA Manager"]
        FLOW["Flow Manager"]
        STATS["Statistics Manager"]
        FW["Firmware Manager"]
    end

    subgraph DEVICE["SmartNIC Hardware"]
        PCI["PCIe"]
        MAC["Ethernet MAC"]
        SW["Switch Engine"]
        Q["Queue Engine"]
        RDMA_HW["RDMA Engine"]
    end

    DPDK --> CORE
    OVS --> TC
    MGMT --> CMD
    RDMA_U --> RDMA_K

    NETDEV --> CORE
    TC --> FLOW
    XDP --> QUEUE
    VFIO --> CORE
    VDPA --> QUEUE
    RDMA_K --> RDMA_HW

    CORE --> CMD
    CORE --> QUEUE
    CORE --> DMA
    CORE --> FLOW
    CORE --> STATS
    CMD --> FW

    FW --> PCI
    QUEUE --> Q
    DMA --> PCI
    FLOW --> SW
    Q --> MAC
    SW --> MAC
    RDMA_HW --> MAC
```

This is a logical software decomposition. The actual implementation will depend on whether the firmware runs on an 
embedded processor, whether hardware resources are directly accessible, and how much device management is performed 
in the host driver.

### 11.2 What should the common device core provide?

I would divide the common device infrastructure into the following modules.

| Module | Responsibilities |
| --- | --- |
| Device Manager | Initialization, discovery, reset and shutdown |
| PCIe Manager | PF/VF enumeration and function management |
| Queue Manager | RX/TX queue allocation and lifecycle |
| DMA Manager | DMA mappings and memory management |
| Interrupt Manager | MSI-X and interrupt allocation |
| Flow Manager | Flow insertion, deletion, modification and counters |
| Switch Manager | Port, VLAN and forwarding configuration |
| Firmware Manager | Firmware loading, versioning and recovery |
| Statistics Manager | Port, queue, VF and flow counters |
| Resource Manager | Hardware resource allocation and isolation |
| Health Manager | Error detection, diagnostics and recovery |

A good common core prevents the DPDK PMD and Linux driver from independently reinventing the same 
hardware-management functionality.

### 11.3 Design the firmware command interface carefully

The firmware interface is especially important.

Rather than creating independent commands for OVS, DPDK, RDMA and Linux networking, expose reusable 
device-management operations.

For example, conceptually:


```text
DEVICE
  ├── INIT
  ├── RESET
  ├── GET_CAPABILITIES
  │
  ├── PORT
  │    ├── GET_STATUS
  │    ├── SET_CONFIG
  │    └── GET_STATS
  │
  ├── QUEUE
  │    ├── CREATE
  │    ├── DESTROY
  │    └── CONFIGURE
  │
  ├── FLOW
  │    ├── INSERT
  │    ├── MODIFY
  │    ├── DELETE
  │    └── QUERY_COUNTER
  │
  ├── VF
  │    ├── CREATE
  │    ├── CONFIGURE
  │    └── RESET
  │
  └── RESOURCE
       ├── ALLOCATE
       ├── RELEASE
       └── QUERY
```

This is an example of an API organization, not a proposed standard command format.

The actual interface could use mailbox commands, shared memory, PCIe doorbells or another transport.

The important principles are:

- Versioned commands.
- Capability discovery.
- Explicit error codes.
- Resource ownership.
- Atomicity where necessary.
- Timeout and recovery mechanisms.
- Compatibility across firmware versions.
- Clear security boundaries between PFs and VFs.

Do not make the host driver depend on undocumented firmware internals.

### 11.4 Device lifecycle management with devlink

`devlink` is the kernel interface for managing the whole device, not just a port. A production SmartNIC driver should expose:

| devlink area | Typical command | Purpose |
| --- | --- | --- |
| Discovery | `devlink dev info` | FW version, board model, capability bits |
| Reload | `devlink dev reload` | Driver re-init, firmware activation, full reset |
| Flash | `devlink dev flash` | Safe firmware update with dual/golden images |
| Ports | `devlink port add` | Representors and dynamically created functions |
| Resources | `devlink resource show` | TCAM/table sizes and partitioning |
| Regions | `devlink region dump`, `devlink region read` | Crash dumps and internal table snapshots |
| Health | `devlink health show/diagnose/recover` | Per-block error reporters and recovery callbacks |

## 12. What should be designed into the silicon for software flexibility?

An IC design team approaching tape-out should turn the following into a single **Hardware Capability Manifest** — the contract reviewed by RTL, firmware, Linux driver, DPDK PMD and orchestration teams. It is not a marketing datasheet; it states exactly what software can rely on.

### 12.1 Packet I/O architecture

- Sufficient RX/TX queue count.
- Flexible queue-to-function mapping.
- Descriptor formats suitable for Linux and DPDK.
- Efficient DMA engines.
- Support for scatter/gather.
- Multi-segment packet handling.
- Configurable interrupt moderation.
- Efficient buffer recycling.
- RSS and flow steering.

### 12.2 Hardware switching

- PF-to-VF forwarding.
- VF-to-VF forwarding.
- VF-to-physical-port forwarding.
- Physical-port-to-VF forwarding.
- VLAN insertion and removal.
- MAC address filtering.
- Layer 2 forwarding.
- Layer 3 classification, if required.
- Tunnel parsing.
- Flow counters.
- Rule aging.
- Priority and resource partitioning.

### 12.3 Programmability

- Flexible match/action tables.
- Configurable parser.
- Programmable packet metadata.
- Multiple flow-table stages.
- Counters and meters.
- Rule insertion and deletion.
- Hardware resource reporting.
- Clear failure handling when a requested offload is unsupported.

### 12.4 Virtualization

- Multiple PFs.
- Sufficient VF count.
- Per-VF DMA isolation.
- Per-VF queue allocation.
- Per-VF rate control.
- Per-VF statistics.
- Function-level reset.
- Interrupt isolation.
- Resource quotas.

### 12.5 Advanced acceleration

For products targeting advanced data-center applications:

- XDP-compatible RX buffer architecture.
- AF\_XDP zero-copy support.
- DPDK-friendly descriptor architecture.
- Virtio queue support for vDPA.
- RDMA queue pairs and completion processing.
- Memory registration and protection.
- Hardware timestamps.
- Congestion management.
- Embedded core ISA and crypto extensions (NEON / SVE / AES / SHA) where applicable.

### 12.6 Programmable pipelines and P4/P4Runtime

If the pipeline is programmable, the team needs a `p4c` compiler backend, a P4Runtime server (typically on embedded ARM cores) and a table model that maps P4 tables to hardware tables. If the pipeline is fixed-function, a P4Runtime-compatible control surface can still be exposed so orchestration tools use a uniform API. P4 is a pipeline description language, not a software layer by itself: it requires a compiler, a runtime and explicit table lifecycle semantics.

A critical point: Not all features need to be implemented in the first silicon revision. However, the hardware 
resource model should avoid unnecessarily preventing future firmware and driver support.

### 12.7 SIMD and embedded cores

If the SmartNIC carries embedded ARM cores, assume NEON today and SVE where the core supports it, plus optional AES/SHA cryptographic extensions. These are useful for slow-path packet work, control-plane processing, flow-table management and lightweight crypto — not for the line-rate ASIC datapath. The ASIC already achieves parallelism through multiple match-action lanes and threads; that is not SIMD in the instruction-set sense, and there is no reason to put custom SIMD logic in the RTL for this purpose.

The software implication is to keep host and on-NIC implementations behind a common capability interface. Report the embedded ISA and crypto extensions in the Hardware Capability Manifest alongside the usual queue and flow-table capabilities, and build with runtime dispatch so the same source can run on scalar, NEON and SVE targets.

## 13. A practical development roadmap for the IC design house

I would divide the software effort into four major product milestones.

Suggested engineering sequence, not a fixed schedule. Actual duration depends on silicon maturity, team size, 
architecture and software reuse.

### Milestone A — First silicon bring-up

Foundation — Goal: Demonstrate that the hardware is functional.

Deliverables:

- PCIe enumeration.
- Basic Linux driver.
- Firmware initialization.
- Ethernet link establishment.
- Basic RX/TX.
- DMA validation.
- Interrupt handling.
- Basic ethtool support.
- Hardware counters.
- Reset and recovery.

Test environment:

- Linux server.
- Standard Ethernet switch.
- Packet generator.
- Traffic analyzer.
- PCIe diagnostics.

At this stage, the goal is correctness and stability rather than maximum throughput.

### Milestone B — Production NIC functionality

Performance and virtualization — Goal: Make the product usable as a conventional high-speed Ethernet adapter.

Deliverables:

- Multiple queues.
- RSS.
- MSI-X.
- Checksum offload.
- TSO.
- SR-IOV.
- PF/VF management.
- Per-VF statistics.
- DMA isolation.
- Firmware upgrade.
- DPDK PMD.
- Performance benchmarking.

At this stage, you should be able to demonstrate stable line-rate performance under realistic workloads.

### Milestone C — SmartNIC functionality

Programmable networking — Goal: Introduce programmable hardware packet processing.

Deliverables:

- Embedded hardware switch.
- VF representors.
- Switchdev.
- `tc flower` offload.
- OVS integration.
- Flow management.
- Hardware counters.
- Flow aging.
- VLAN offload.
- XDP native mode.
- AF\_XDP support.

This is where the product begins to differentiate itself from conventional NICs.

### Milestone D — Advanced data-center acceleration

Advanced capabilities — Goal: Address specialized cloud, storage and AI networking workloads.

Deliverables:

- AF\_XDP zero-copy.
- Advanced DPDK offloads.
- VPP integration.
- vDPA.
- RDMA / RoCEv2.
- Advanced congestion management.
- Hardware timestamping.
- Advanced telemetry.
- Programmable flow acceleration.

The priority of these features depends on the target market.

For example, a SmartNIC targeting cloud virtualization may prioritize OVS, SR-IOV and vDPA.

A SmartNIC targeting AI infrastructure may prioritize RDMA, RoCEv2 and congestion management.

## 14. Validation strategy: What does the software team need to prove?

A common mistake in SmartNIC development is to focus primarily on throughput.

An 800G NIC that achieves 800G under one simple forwarding test is not necessarily a production-ready product.

You need a broader validation strategy.

| Validation category | What to test |
| --- | --- |
| Basic functionality | PCIe, link, DMA, packet TX/RX |
| Throughput | 100G/200G/400G/800G as applicable |
| Packet rate | Minimum-size packets and mixed sizes |
| Latency | Average, median and tail latency |
| Queue scaling | Performance with increasing queue counts |
| RSS | Distribution and flow affinity |
| SR-IOV | VF creation, assignment and isolation |
| OVS | VM-to-VM and VM-to-network forwarding |
| `tc` | Flow insertion, deletion and offload |
| DPDK | RX/TX, multi-core and NUMA performance |
| SIMD / scalar fallback | SIMD path vs scalar path, CPU-feature dispatch, alignment and tail handling, perf/watt |
| XDP | PASS, DROP, TX and REDIRECT |
| AF\_XDP | Copy and zero-copy modes |
| vDPA | Virtio functionality and VM networking |
| RDMA | Read, write, send, receive and latency |
| Reliability | Reset, firmware recovery and error injection |
| Security | DMA isolation and function separation |

Use concrete tools at each gate: `testpmd` and TRex/Moongen for DPDK and pps, `ovs-dpctl dump-flows` with `in_hw` for OVS offload, `bpftool`/`xdpdump` for XDP, `xdpsock` for AF_XDP copy and zero-copy, `perftest` (`ib_read_bw`, `ib_write_lat`) for RDMA, and `devlink health` for recovery. Two KPIs that are easy to miss are **flow-install rate (flows/sec)** and **power per bit (pJ/bit)**; both become decisive at 800G. For user-space datapaths, also compare SIMD and scalar builds under the same workload and record perf/watt — AVX-512 can lower core frequency.

### 14.1 Particularly important: Benchmark different packet sizes

For an 800G adapter, testing only large packets is insufficient.

Consider these approximate line-rate packet rates:

| Ethernet speed | Minimum frame | 1500-byte frame | 9000-byte frame |
| --- | --- | --- | --- |
| 100G | 148.8 Mpps | 8.13 Mpps | 1.39 Mpps |
| 400G | 595.2 Mpps | 32.5 Mpps | 5.56 Mpps |
| 800G | 1.19 Bpps | 65.0 Mpps | 11.1 Mpps |

Approximate Ethernet line-rate packet rates. The 1500-byte row assumes a 1500-byte MTU, i.e. 1538 bytes on the wire (14-byte MAC header + 4-byte FCS + 20-byte preamble/SFD). The minimum-frame row uses the conventional 84-byte wire size (64-byte frame + 20-byte preamble/SFD); inter-frame gap is not included in either figure.

These numbers illustrate why packet processing at 800G is not simply a matter of increasing the link bandwidth.

Minimum-sized packet processing creates a substantially different hardware and software challenge from large-packet 
throughput.

### 14.2 Performance metrics to capture

I recommend that the team establish a common benchmark framework that records:

- Throughput in Gbps.
- Packet rate in Mpps.
- Packets per second per CPU core.
- CPU utilization.
- Memory bandwidth.
- PCIe bandwidth utilization.
- Packet loss.
- Latency percentiles.
- Queue occupancy.
- DMA efficiency.
- Interrupt rate.
- Hardware flow-table utilization.

Every benchmark should identify the exact configuration: packet size, queue count, number of CPU cores, NUMA 
placement, offloads, firmware version and driver version.

## 15. Which software should the IC design house prioritize?

This is where product strategy becomes important.

Not every SmartNIC needs to implement every framework on day one.

I would prioritize the following capabilities for a general-purpose data-center SmartNIC.

Priority 1 — Essential platform capabilities

Must have — Linux kernel driver.
- PF/VF and SR-IOV.
- Firmware management.
- Multiqueue and RSS.
- DPDK PMD.
- ethtool and devlink integration.
- Hardware statistics and diagnostics.

Priority 2 — SmartNIC differentiation

Strongly recommended — Hardware switching.
- Representors and switchdev.
- `tc flower` offload.
- OVS hardware offload.
- Native XDP.
- AF\_XDP.
- Flexible flow management.

Priority 3 — Workload-specific acceleration

Based on target market — VPP integration.
- vDPA.
- RDMA / RoCEv2.
- AF\_XDP zero-copy.
- Advanced hardware flow processing.
- Advanced telemetry and congestion management.

There is one additional recommendation: upstream Linux integration should be treated as a product requirement, not a 
final-stage activity.

Customers need long-term kernel compatibility, maintainability, security updates and predictable driver behavior.

A vendor-specific driver can be useful for early development, but an upstream-oriented architecture reduces 
long-term integration costs.

## 16. Suggested software team organization

A SmartNIC development program should not have only a generic Linux driver team.

The technologies involved span multiple engineering disciplines.

I would organize the software development effort into these groups:

| Team | Main responsibilities |
| --- | --- |
| Firmware team | Device initialization, hardware control, flow management |
| Linux driver team | PCIe, netdev, queues, DMA, SR-IOV |
| DPDK team | PMD, user-space packet I/O |
| Virtualization team | OVS, representors, switchdev, vDPA |
| eBPF team | XDP, AF\_XDP, hardware offload integration |
| RDMA team | RDMA core, verbs, RoCEv2 |
| Validation team | Performance, interoperability, stress and recovery |
| SDK/tools team | CLI, APIs, diagnostics and management |

These do not necessarily need to be separate departments. In a smaller organization, individuals may cover multiple 
areas.

However, each technical responsibility needs a clearly identified owner.

### Suggested deliverable ownership


```mermaid
flowchart TD
    A["SmartNIC Software Program"]

    A --> B["Firmware"]
    A --> C["Linux Driver"]
    A --> D["User-Space SDK"]
    A --> E["Networking Integration"]
    A --> F["Validation"]

    B --> B1["Device Manager"]
    B --> B2["Flow Manager"]
    B --> B3["Resource Manager"]

    C --> C1["Netdev / SR-IOV"]
    C --> C2["Switchdev / TC"]
    C --> C3["XDP / AF_XDP"]

    D --> D1["DPDK PMD"]
    D --> D2["Management CLI"]
    D --> D3["RDMA Provider"]

    E --> E1["OVS"]
    E --> E2["VPP"]
    E --> E3["vDPA"]

    F --> F1["Functional Testing"]
    F --> F2["Performance Testing"]
    F --> F3["Interoperability"]
```

## 17. Final comparison: A SmartNIC software capability matrix

This table is useful when preparing the product feature specification and software release plan.

| Capability | Linux driver | DPDK | OVS / TC | XDP / AF\_XDP | vDPA | RDMA |
| --- | --- | --- | --- | --- | --- | --- |
| Basic packet I/O | Yes | Yes | Via datapath | Yes | Virtio I/O | RDMA operations |
| User-space processing | No, normal kernel path | Yes | OVS-DPDK | Yes, AF\_XDP | Guest application | Yes, verbs |
| Kernel integration | Native | Device-specific | Native | Native | Native framework | Native framework |
| Hardware switching | Driver support | PMD support | Offload integration | Driver dependent | Device dependent | 
Not its primary purpose |
| SR-IOV | Yes | Can use PF/VF | Can manage representors | Interface dependent | Not required | Can coexist |
| DMA | Yes | Yes | Through driver | Yes | Yes | Yes |
| Hardware flow offload | Driver support | PMD support | TC/OVS integration | Device dependent | Not its primary 
purpose | Not its primary purpose |

One important distinction: this is a capability relationship, not a claim that each framework independently 
implements the same hardware functionality.

For example, OVS hardware offload normally relies on Linux driver and TC/switchdev integration. DPDK hardware flow 
offload uses DPDK's own flow APIs and PMD capabilities.

## 18. Recommended reading and development resources

The following documentation should become part of the SmartNIC software team's technical reference library.

DPDK

- [DPDK Ethernet Device and PMD 
architecture](https://doc.dpdk.org/guides/prog_guide/ethdev/ethdev.html?highlight=generate+packet)
- [DPDK Linux driver and device 
binding](https://doc.dpdk.org/guides/linux_gsg/linux_drivers.html)
- [DPDK Programmer and Developer Guides](https://doc.dpdk.org/guides/)

eBPF, XDP and AF\_XDP

- [Linux AF\_XDP documentation](https://docs.kernel.org/networking/af_xdp.html)
- [Running BPF programs from userspace](https://docs.kernel.org/bpf/bpf_prog_run.html)
- [Linux BPF documentation](https://docs.kernel.org/bpf/)

VPP

- [FD.io VPP documentation](https://docs.fd.io/vpp/)
- [VPP source code](https://github.com/FDio/vpp)

SIMD and vectorised packet processing

- [Intel Intrinsics Guide](https://www.intel.com/content/www/us/en/docs/intrinsics-guide/)
- [DPDK ACL library](https://doc.dpdk.org/guides/prog_guide/acl.html) and [DPDK Hash library](https://doc.dpdk.org/guides/prog_guide/hash_lib.html)
- [ARM NEON documentation](https://developer.arm.com/Architectures/Neon) and [Scalable Vector Extension](https://developer.arm.com/Architectures/Scalable%20Vector%20Extension)

vDPA and virtio

- [Linux VDUSE documentation](https://docs.kernel.org/userspace-api/vduse.html)
- [Linux virtio driver 
development](https://docs.kernel.org/driver-api/virtio/writing_virtio_drivers.html)

RDMA

- [Linux userspace verbs 
documentation](https://docs.kernel.org/5.15/infiniband/user_verbs.html)
- [Linux RDMA kernel interfaces](https://docs.kernel.org/driver-api/infiniband.html)
- [RDMA Core source code](https://github.com/linux-rdma/rdma-core)

## 19. Conclusion — What should the IC design house actually build?

The most important takeaway from both parts of this article is that SmartNIC development is now a combined silicon, 
firmware, driver and networking software engineering exercise.

The hardware team may deliver an excellent 800G Ethernet architecture, but customers will evaluate the product based 
on much more than Ethernet throughput.

They will ask:

- Does it work with standard Linux distributions?
- Can I use SR-IOV?
- Can I assign VFs to virtual machines?
- Does OVS work?
- Can I offload OVS flows into hardware?
- Does `tc flower` work?
- Is there a DPDK PMD?
- Can I run VPP?
- Does XDP work?
- Is AF\_XDP zero-copy supported?
- Can I use vDPA?
- Is RDMA supported?
- Can I manage and upgrade the firmware?
- Can I monitor hardware resources?
- Can the driver recover from errors without rebooting the server?

These questions define whether the SmartNIC is a usable commercial product or simply a high-speed networking chip.

### My recommended strategic direction

I would approach the development program in three layers:

### Layer 1 — A reliable NIC platform

Build first

Linux driver, PCIe, DMA, queues, RSS, PF/VF, SR-IOV, firmware management and DPDK.

### Layer 2 — A programmable SmartNIC

Differentiate the product

Embedded switch, representors, switchdev, OVS, TC flower, hardware flow management, XDP and AF\_XDP.

### Layer 3 — A data-center acceleration platform

Expand into specialized markets

VPP, vDPA, RDMA/RoCEv2, congestion management and advanced telemetry.

The software architecture should be modular enough to support these capabilities through shared device-management 
infrastructure.

My strongest recommendation: Start developing the Linux driver, firmware management interface, DPDK PMD and hardware 
flow-management API before silicon is available. These four components will expose many hardware/software integration 
problems early enough to address them.

An 800G SmartNIC should not be designed as an 800G Ethernet controller with software added afterward. It should be 
designed as a programmable networking platform from the beginning.

### Suggested next engineering exercise

The natural next step after understanding this ecosystem is to create a concrete reference architecture for your 
SmartNIC.

I would suggest developing these four engineering documents:

1. SmartNIC Hardware Capability Specification — What the silicon must expose to software.
2. Firmware and Driver Architecture — PF/VF, queues, DMA, mailbox, flow tables and resource management.
3. Linux Software Integration Architecture — Netdev, SR-IOV, switchdev, OVS, TC, DPDK, XDP and RDMA.
4. Software Bring-up and Validation Plan — From first silicon to production-ready 800G networking.

These documents can serve as a common engineering contract between the IC design, firmware, Linux driver, SDK and 
validation teams.


