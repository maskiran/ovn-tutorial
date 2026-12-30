# 13. Optional · Configure DHCP for workloads

[Contents](../README.md) · [← Previous](12-failure-drills.md)

**Prerequisite** · Complete [lesson 5](05-routing.md). You can do this lab without the advanced lessons. Run the commands from the Mac with `lab.sh` sourced.

**Goal** · Start each workload with no IPv4 address, then have it obtain its IP address and default gateway from OVN.

```text
Figure 13A. A DHCP exchange inside each logical switch

 Workload eth0                  OVN DHCP on its local chassis
      |                                       |
      | --- Discover: who can give me an IP?  |
      | <-- Offer: here is your IP and route  |
      | --- Request: I want this address      |
      | <-- ACK: the lease is yours           |
      v
 Client applies the address and default route

 blue: Alice 10.10.1.11/24, Bob 10.10.1.12/24 → gateway 10.10.1.1
 green: Carol 10.10.2.13/24                   → gateway 10.10.2.1
```

In the earlier lessons, we set the IPv4 addresses inside the namespaces ourselves. In Figure 13A, each workload gets its settings from OVN when it asks. OVN offers the address already declared on that workload’s logical port, so Alice, Bob, and Carol keep the same IPs. We share one set of DHCP options per subnet for the gateway, mask, and lease time.

### Configure DHCP in Northbound

```bash
blue_dhcp=$(nb create DHCP_Options cidr=10.10.1.0/24 \
    options:server_id=10.10.1.1 options:server_mac=02:00:00:00:01:01 \
    options:lease_time=3600 options:netmask=255.255.255.0 options:router=10.10.1.1) &&
green_dhcp=$(nb create DHCP_Options cidr=10.10.2.0/24 \
    options:server_id=10.10.2.1 options:server_mac=02:00:00:00:02:01 \
    options:lease_time=3600 options:netmask=255.255.255.0 options:router=10.10.2.1) &&
nb lsp-set-dhcpv4-options alice-lsp "$blue_dhcp" &&
nb lsp-set-dhcpv4-options bob-lsp "$blue_dhcp" &&
nb lsp-set-dhcpv4-options carol-lsp "$green_dhcp" &&
nb --timeout=20 --wait=hv sync
```

In Figure 13A, Alice and Bob use the same options but receive different addresses. Carol uses green’s options. Each chassis answers in the overlay using the rules OVN programmed.

### Install a client and its lease script

Use BusyBox’s `udhcpc` as a one-shot DHCP client. When it receives a lease, it runs the script below inside the workload namespace. The script applies the leased IPv4 address and default gateway to `eth0`. It uses `/24` because both lab networks use that mask. Keeping the script limited to interface and route changes avoids touching the Lima VM’s shared resolver files. [Ubuntu udhcpc package](https://packages.ubuntu.com/resolute/udhcpc).

```bash
for host in ovn-h1 ovn-h2 ovn-h3; do
    vm "$host" sudo apt-get install -y udhcpc || break
    vm "$host" sudo bash -se <<'GUEST' || break
cat > /run/ovn-lab-dhcp-apply <<'LEASE'
#!/bin/sh
set -eu
case "$1" in
    bound|renew)
        ip -4 addr replace "$ip/24" dev "$interface"
        ip -4 route replace default via "${router%% *}" dev "$interface"
        ;;
esac
LEASE
chmod 755 /run/ovn-lab-dhcp-apply
GUEST
done
```

### Let the workloads get their settings

For each workload, remove the IPv4 address on its `eth0`, then start DHCP. The `-n` flag makes the client fail if it cannot obtain a lease. The `-q` flag makes it exit once it has applied a lease. To watch Figure 13A on the wire, start the capture below in a separate Mac terminal before running the loop.

```bash
source ./lab.sh
vm ovn-h3 sudo timeout 30 tcpdump -ni veth-carol 'udp port 67 or 68'
```

```bash
for entry in ovn-h1:alice ovn-h2:bob ovn-h3:carol; do
    host=${entry%:*}
    ns=${entry#*:}
    vm "$host" sudo ip -netns "$ns" -4 addr flush dev eth0 scope global &&
    vm "$host" sudo ip netns exec "$ns" busybox udhcpc -n -q -i eth0 -s /run/ovn-lab-dhcp-apply &&
    vm "$host" sudo ip -netns "$ns" -br -4 addr show dev eth0 &&
    vm "$host" sudo ip -netns "$ns" -4 route show default || break
done

vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

**Checkpoint** · Each client reports a lease, each namespace shows the address and gateway from Figure 13A, and Alice can still ping Carol. If a lease is missing, check the logical port’s DHCP options with `nb lsp-get-dhcpv4-options PORT` and check for a discover and offer in the capture.

### Restore the manual configuration

If you want to return to the earlier lab state or recover from a failed lease, run the commands below. The clients have already exited. Run this in the Mac terminal where you created the options so `blue_dhcp` and `green_dhcp` are still set.

```bash
vm ovn-h1 sudo ip -netns alice addr replace 10.10.1.11/24 dev eth0
vm ovn-h2 sudo ip -netns bob addr replace 10.10.1.12/24 dev eth0
vm ovn-h3 sudo ip -netns carol addr replace 10.10.2.13/24 dev eth0

vm ovn-h1 sudo ip -netns alice route replace default via 10.10.1.1
vm ovn-h2 sudo ip -netns bob route replace default via 10.10.1.1
vm ovn-h3 sudo ip -netns carol route replace default via 10.10.2.1

for port in alice-lsp bob-lsp carol-lsp; do
    nb clear Logical_Switch_Port "$port" dhcpv4_options
done
nb destroy DHCP_Options "$blue_dhcp" "$green_dhcp"

vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

[OVN DHCP options reference](https://www.ovn.org/support/dist-docs/ovn-nb.5.html).
