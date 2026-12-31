# 9. Advanced · Build VXLAN and Geneve tunnels by hand

[Contents](../README.md) · [Next advanced lab →](10-stateful-policy.md)

**Prerequisite** · Complete [lesson 2](02-ovs.md). You can also run this after the OVN lessons. Use the Mac terminal and source `lab.sh`.

![Three hosts connected by two manually configured tunnels](../images/manual-overlay.svg)

*Figure 9A. Manual OVS tunnel tree with h1 as the hub.*

**Goal** · Connect three namespaces to the same Ethernet segment using only manually configured OVS tunnels. Figure 9A shows two links, with h1 relaying traffic between h2 and h3. A third link would close a Layer 2 loop under ordinary learning-switch forwarding.

### Create a separate bridge and endpoint on each host

```bash
for entry in ovn-h1:a:11 ovn-h2:b:12 ovn-h3:c:13; do
    host=${entry%%:*}
    rest=${entry#*:}
    ns=tun-${rest%:*}
    address=172.22.100.${rest#*:}/24
    vm "$host" sudo bash -se -- "$ns" "$address" <<'GUEST' || break
ns=$1 address=$2
ovs-vsctl add-br br-tunnel
ovs-vsctl set-fail-mode br-tunnel standalone
ip netns add "$ns"
ip link add "v-$ns" type veth peer name eth0 netns "$ns"
ip link set "v-$ns" mtu 1400 up
ip -netns "$ns" link set lo up
ip -netns "$ns" link set eth0 mtu 1400 up
ip -netns "$ns" addr add "$address" dev eth0
ovs-vsctl add-port br-tunnel "v-$ns"
GUEST
done

vm ovn-h2 sudo ip netns exec tun-b ping -c 2 -W 1 172.22.100.13
```

The ping should fail until the tunnels join the bridges. The 1400-byte workload MTU leaves space for the encapsulation shown in Figure 9A.

### Connect the bridges with VXLAN

A VXLAN endpoint wraps Ethernet frames in UDP/IP. The 24-bit key in Figure 9A becomes the VXLAN network identifier (VNI), which lets a receiver identify the tunnel traffic. The outer IPs are the Lima guest addresses. The inner IPs are the namespace addresses.

```bash
h1_ip=$(underlay_ip ovn-h1) &&
h2_ip=$(underlay_ip ovn-h2) &&
h3_ip=$(underlay_ip ovn-h3) &&
vm ovn-h1 sudo ovs-vsctl add-port br-tunnel t-h2 -- set Interface t-h2 type=vxlan "options:local_ip=$h1_ip" "options:remote_ip=$h2_ip" options:key=100 &&
vm ovn-h2 sudo ovs-vsctl add-port br-tunnel t-h1 -- set Interface t-h1 type=vxlan "options:local_ip=$h2_ip" "options:remote_ip=$h1_ip" options:key=100 &&
vm ovn-h1 sudo ovs-vsctl add-port br-tunnel t-h3 -- set Interface t-h3 type=vxlan "options:local_ip=$h1_ip" "options:remote_ip=$h3_ip" options:key=100 &&
vm ovn-h3 sudo ovs-vsctl add-port br-tunnel t-h1 -- set Interface t-h1 type=vxlan "options:local_ip=$h3_ip" "options:remote_ip=$h1_ip" options:key=100

vm ovn-h2 sudo ip netns exec tun-b ping -c 3 -W 2 172.22.100.13
```

In a second Mac terminal, source `lab.sh` and start the capture below while repeating the ping. Use Figure 9A to identify the two tunnel legs from their IPs.

```bash
vm ovn-h1 sudo timeout 20 tcpdump -nvei any -c 8 'udp dst port 4789'
```

### Convert both links to Geneve and test a mismatch

Geneve can carry extensible metadata. OVN uses that capability with flow-programmed tunnels. This manual lab uses a fixed key and UDP port 16081 so it can also run alongside the managed OVN Geneve traffic on UDP 6081.

```bash
vm ovn-h1 sudo ovs-vsctl set Interface t-h2 type=geneve options:dst_port=16081
vm ovn-h1 sudo ovs-vsctl set Interface t-h3 type=geneve options:dst_port=16081
vm ovn-h2 sudo ovs-vsctl set Interface t-h1 type=geneve options:dst_port=16081
vm ovn-h3 sudo ovs-vsctl set Interface t-h1 type=geneve options:dst_port=16081

vm ovn-h2 sudo ip netns exec tun-b ping -c 2 -W 2 172.22.100.13
vm ovn-h2 sudo ovs-vsctl set Interface t-h1 options:key=200
vm ovn-h2 sudo ip netns exec tun-b ping -c 2 -W 1 172.22.100.13
vm ovn-h2 sudo ovs-vsctl set Interface t-h1 options:key=100
vm ovn-h2 sudo ip netns exec tun-b ping -c 2 -W 2 172.22.100.13
```

**Checkpoint** · Geneve succeeds with matching keys and fails with mismatched keys. Capture on h1 with the filter `udp dst port 16081` to verify the Geneve traffic uses the custom port. If either tunnel type fails, compare captures on sender and receiver and inspect the OVS interface's `ofport` and `error` fields.

### Clean up the manual overlay

```bash
vm ovn-h1 sudo ovs-vsctl del-br br-tunnel
vm ovn-h2 sudo ovs-vsctl del-br br-tunnel
vm ovn-h3 sudo ovs-vsctl del-br br-tunnel
vm ovn-h1 sudo ip netns del tun-a
vm ovn-h2 sudo ip netns del tun-b
vm ovn-h3 sudo ip netns del tun-c
```

[OVS tunnel options](https://www.openvswitch.org/support/dist-docs/ovs-vswitchd.conf.db.5.html).
