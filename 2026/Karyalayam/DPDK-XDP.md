# DPDK an d XDP:

> **Standard DPDK and XDP do not run on the same interface at the same time.**
> But they are not conceptually incompatible — they just operate in different models.

---

## Where XDP Runs

XDP runs:

* Inside the **Linux kernel**
* In the NIC driver's RX path
* Before `sk_buff` allocation
* As part of the normal `net_device` model

It requires:

* A kernel driver (e.g. `igc`, `e1000e`, `r8169`, `mlx5`)
* The interface to be managed by Linux

---

## Where DPDK Runs

DPDK:

* Bypasses the Linux networking stack
* Uses user-space drivers
* Uses polling (PMD – Poll Mode Drivers)
* Binds NIC to `vfio-pci` or `uio`
* Removes the NIC from the kernel

So when DPDK owns the NIC:

* The kernel driver is detached
* No `net_device`
* No *XDP*
* No *TC*
* No `netfilter`
* No `iptables`

The NIC is now fully controlled from user space.

---

## So Can XDP Work With DPDK?

### Standard DPDK Mode (NIC bound to vfio/uio)

No.

Because:

* XDP requires a kernel driver
* DPDK removes the kernel driver

So they cannot attach to the same interface simultaneously.

---

## But There Are Interesting Edge Cases

### 1. AF_XDP (This Is Important)

There is a hybrid approach:

**AF_XDP sockets**

This allows:

* XDP program in kernel
* Zero-copy packet delivery
* User space processing
* High performance
* No full driver bypass

AF_XDP is essentially:

* Kernel XDP filtering
* User-space packet handling
* Similar performance goals as DPDK
* But still integrated with kernel

This is often considered the “modern alternative” to DPDK for many use cases.

---

### 2. DPDK With Kernel Driver (Not Poll Mode)

DPDK can run in a special mode using:

* Kernel drivers
* `mlx5` PMD with kernel assistance

But this is more advanced and hardware-specific.

- Conceptual Difference

| Feature                 | XDP                 | DPDK |
| ----------------------- | ------------------- | ---- |
| Runs in kernel          | Yes                 | No   |
| Uses polling            | No (interrupt/NAPI) | Yes  |
| Uses batch processing   | Limited             | Yes  |
| Requires kernel driver  | Yes                 | No   |
| Can coexist on same NIC | No (normally)       | No   |

---


You should pick one model:

### Model A: XDP / AF_XDP

* Kernel-integrated
* Clean architecture
* Modern Linux networking
* Easier academic explanation

### Model B: DPDK

* Full user-space networking
* Poll-mode drivers
* More complex
* Different design philosophy

Trying to combine them on the same interface usually defeats the purpose.

---

## Important Insight

People often compare:

* **XDP vs DPDK**
* Not “XDP + DPDK”

They solve similar performance problems but using different architectures:

* XDP = kernel fast path
* DPDK = user-space bypass path

---

## One More Subtle Point

DPDK batches packets heavily.

XDP:

* Processes packet-by-packet
* But runs before skbuff
* Can still hit millions of packets per second

On 1G / 2.5G:

* XDP is more than sufficient
* DPDK is often overkill

---

#  Final Answer

> So XDP will also not work with DPDK?

Correct — not in the normal DPDK poll-mode setup where the NIC is detached from the kernel.

But:

* You can use AF_XDP for high-performance user-space processing
* Or choose pure DPDK
* Or choose pure XDP

Just not both controlling the same NIC at the same time.

--------------

# Implementation Overview:

PMD: Poll Mode Driver 

1. Initialize DPDK 
2. Configure NIC 
3. Poll Packets in Loop.

## Initalize Environment 

- Initalize DPDK environment ( EAL, Memory, ports )
- Prepare DPDK `mbuf` pools 
- Configure a DPDK port and queue
- Send TCP messages using an external library ( like `mTCP` or `F-Stack`)
    - These allows to handle the TCP-IP stack in user-space.
- Example Receive UDP packets directly from DPDK and parse them manually. 
    - Generally in HFT, the market data is sent out by the exchange ( generally the exchanges send packets
      in more then one stream, such that if the application misses a packet from a stream it can get it from
      the other stream, this handles the UDP unreliable acknowledgement )


### Step 1: 
- Simple example for receiving and sending messages 

```c++
#include <rte_eal.h>       // DPDK env abstraction layer 
#include <rte_ethdev.h>    // DPDK Ethernet device API 
#include <rte_mbuf.h>      // DPDK packet buffer (mbuf) handling 
#include <stdio.h>
#include <stdint.h>


// Assuming we are using external TCP stack like `mTCP` here:
#include <mtcp_api.h>      // External TCP stack built on top of DPDK 

#define NUM_MBUFS 8191    // Defined for DPDK to reserve a set of cache mem (L3) for quick CPU use to send packets 
                          // Number of packets the mamory can hold. 
#define MBUF_CACHE_SIZE 250 
#define BURST_SIZE 32

// This struct is defined in DPDK lib, for configuration of ports 
static const struct rte_eth_conf_port_config_default = {
    .rxmode = { .max_rx_pkt_len = RTE_ETHER_MAX_LEN }
};

struct rte_mempool *mbuf_pool; // `rte_mempool` is also defined by DPDK ( global and long living obj )


// Step 1: Initalize DPDK env:
int dpdk_init(int argc, char *argv[]) {
    int ret = rte_eal_init(argc, argv); // Init's DPDK env and servers fof memory in the CPU, 
    if (ret < 0) rte_exit(EXIT_FAILURE, "Error with EAL initialization")
    return ret;
}

int main(int argc, char *argv[]) {
    int ret;
    uint16_t portid = 0; // Assuming single port 0.

    ret = dpdk_init(argc, argv);

    // Create memory pool 
    mbuf_pool = rte_pktbuf_pool_create("MBUF_POOL", NUM_MBUFS, 
                                    MBUF_CACHE_SIZE, 0,
                                    RTE_MBUF_DEFAULT_BUF_SIZE,
                                    rte_socket_id());

    if (mbuf_pool == NULL) rte_exit( EXIT_FAILURE, "Can not create mbuf pool\n ")

    port_init(port_id);

    // Send TCP packet ( as client ) to 192.168.1.100:8080 
    send_tcp_message("192.168.1.100", 8080);

    //Receive UDP packets 
    receive_udp_packets(port_id);

    return 0;
}
```
- The above code initalized DPDK library so that the application can establish communication with DPDK. 
- We also set the memory pool, for the Cache sizes we have to use  for single packet  size we have to use.
- `rte_pktbuf_pool_create` this is a dpdk function , it does all the under-lying communication with the NIC
  which returns NULL on failure.  
- Followed by initializing the port, on which port the NIC will send the data.  
- Next `send_tcp_message` and `receive_udp_packets` will send a packet to the network and receives a udp
  packet using the receive buffer.

 
### Step 2: Configure Ethernet ports 

This is required as we do not have TCP-IP stack.
```cpp
void port_init(uint_16_t port) {
    struct rte_eth_conf port_conf = port_conf_default;
    const uint16_t rx_rings = 1, tx_rings = 1;
    int retval;

    struct rte_eth_dev_info_dev_info;
    rte_eth_dev_info_get(port, &drv_info);

    // Configure the port 
    retval = rte_eth_dev_configure(port, rx_rings, tx_rings, &port_conf);
    if (retval < 0 ) rte_exit(EXIT_FAILURE, "Can not configure port\n");

    // Allocate and setup 1 RX queue per port 
    retval = rte_eth_rx_queue_setup(port, 0, 128, rte_eth_dev_socket_id(port), NULL, mbuf_pool);
    if (retval < 0 ) rte_exit(EXIT_FAILURE, "RX queue setup failure\n");

    // Allocate and setup 1 TX queue per port 
    retval = rte_eth_tx_queue_setup(port, 0, 128, rte_eth_dev_socket_id(port), NULL);
    if (retval < 0 ) rte_exit(EXIT_FAILURE, "TX queue setup failure\n");

    // Start the port 
    retval = rte_eth_drv_start(port); 
    if (retval < 0 ) rte_exit(EXIT_FAILURE, "Port start failed\n");

    rte_eth_promiscuous_enable(port);
}
```
- the last function `rte_eth_promiscuous_enable` this is for testing purpose, this function send packets
  from other ports over to port setup here .

### Step 3: Sending message using "mtcp stack"

```cpp 

void send_tcp_message (const char* server_ip, uint16_t server_port) {
    int sockfd; 
    struct sockaddr_t addr; 

    // Initialize the TCP library ( assuming m-TCP like interface)
    mtcp_init("mtcp.conf");

    int core = 0; // Core ID 0 
    mtcx_t mctx = mtcp_create_context(core);

    sockfd = mtcp_socket(mctx, AF_INET, SOCK_STREM, 0);
    if (sockfd < 0) {
        perror("Socket creation failed");
        return;
    }
    addr.sin_family = AF_INET; 
    addr.sin_port = htons(server_port);
    inet_pton(AF_INET, server_ip, &addr.sin_addr);

    if (mtcp_connect(mctx, sockfd, (struct sockaddr *)&addr, sizeof(addr)) < 0){
        perror("Connect failed");
        return;
    }

    const char * message = "Hellow from DPDK tcp testing app";
    mtcp_write(mctx, sockfd, message, str_len(message));
}
```

- each core runs its own mtcp stack for performance reason.

