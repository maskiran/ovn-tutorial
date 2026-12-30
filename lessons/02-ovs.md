# 2. Switch packets with OVS

[← Previous](01-lima.md) · [Contents](../README.md) · [Next →](03-control-plane.md)

**Goal** · Build an Ethernet switch inside one guest and see where it learns MAC addresses.

`red` and `yellow` are names for two temporary Linux network namespaces inside `ovn-h1`. Think of them as two guest VMs on the same host. Each has its own `eth0` and IPv4 address. We use them to test whether a single OVS bridge can carry traffic between two local workloads. The names are just labels.

```text
Figure 2A. Two workloads connected to one OVS bridge on ovn-h1

 [ red namespace ]                                    [ yellow namespace ]
 [ 172.20.1.11   ]                                    [ 172.20.1.12      ]
        eth0 ==== veth-red -- [ br-ovs ] -- veth-yellow ==== eth0
             veth pair          OVS bridge              veth pair
```

The two veth pairs in Figure 2A connect separate network stacks. OVS sees `veth-red` and `veth-yellow` as interfaces attached to bridge ports. Linux gives each workload its own `eth0`. Both IPs are in one /24, so they can exchange frames without a gateway.

### Build Figure 2A

From the **Mac**, install OVS on all three chassis. Capture tools will also be used later.

```bash
for host in ovn-h1 ovn-h2 ovn-h3; do
    vm "$host" sudo apt-get update &&
    vm "$host" sudo apt-get install -y openvswitch-switch tcpdump &&
    vm "$host" sudo systemctl enable --now openvswitch-switch || break
done
limactl shell ovn-h1
```

Inside **ovn-h1**, run:

Use `ip netns add` and `ip netns del` to create and remove namespaces. To inspect addresses inside `red`, use `sudo ip -netns red addr show` (equivalent to `sudo ip netns exec red ip addr show`). The examples use `ip -netns` for `ip` operations and `ip netns exec` for other programs such as `ping`.

```bash
sudo ovs-vsctl add-br br-ovs
sudo ovs-vsctl set-fail-mode br-ovs standalone

sudo ip netns add red
sudo ip link add veth-red type veth peer name eth0 netns red
sudo ip link set veth-red up
sudo ip -netns red link set lo up
sudo ip -netns red link set eth0 up
sudo ip -netns red addr add 172.20.1.11/24 dev eth0

sudo ip netns add yellow
sudo ip link add veth-yellow type veth peer name eth0 netns yellow
sudo ip link set veth-yellow up
sudo ip -netns yellow link set lo up
sudo ip -netns yellow link set eth0 up
sudo ip -netns yellow addr add 172.20.1.12/24 dev eth0
```

### Optional warm-up with a Linux bridge

![Figure 2E. The same veth pairs attached to a Linux bridge](../images/linux-bridge.svg)

Figure 2E shows the built-in Linux bridge doing the same basic Layer 2 job as OVS in Figure 2A. Try pinging before joining the veth ends, then add the bridge and try again.

```bash
# Expected to fail because the two veth pairs are still disconnected.
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12
sudo ip link add br-linux type bridge
# master br-linux attaches the host-side veth interfaces as bridge ports.
sudo ip link set veth-red master br-linux
sudo ip link set veth-yellow master br-linux
sudo ip link set br-linux up
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12
sudo bridge fdb show br br-linux
sudo ip -netns red neigh show
sudo ip link delete br-linux
```

The second ping should work. Deleting the Linux bridge frees the two host-side veth interfaces so you can plug them into OVS.

### Connect the ports to OVS

Continue inside **ovn-h1**, whether or not you ran the warm-up.

```bash
sudo ovs-vsctl add-port br-ovs veth-red
sudo ovs-vsctl add-port br-ovs veth-yellow
sudo ip netns exec red ping -c 3 -W 2 172.20.1.12
sudo ip -netns red neigh show
sudo ovs-vsctl show
sudo ovs-ofctl show br-ovs
sudo ovs-ofctl dump-flows br-ovs
sudo ovs-appctl fdb/show br-ovs
```

### Read the results

```text
Figure 2B. Three views of the same switch
ovs-vsctl       -> OVSDB configuration -> which interfaces belong to br-ovs?
ovs-ofctl       -> OpenFlow rules      -> what actions can br-ovs apply?
ovs-appctl fdb  -> learned MAC table   -> which port leads to each source MAC?
```

Use Figure 2B to distinguish configuration, forwarding rules and learned state. The `NORMAL` action handles ordinary switching in this example. When an ARP request arrives, OVS learns its source MAC on that ingress port and floods the broadcast. The reply lets the switch learn yellow's source MAC. Later traffic to a learned MAC can be sent to just its port. Compare the port numbers from `ovs-ofctl show` with the MAC table. `ip neigh` shows red's own IP-to-MAC cache.

**Checkpoint** · The ping succeeds and both endpoints appear in the MAC table shortly afterward. If it fails, check `sudo ip -netns red -br addr` and `sudo ovs-vsctl list Interface veth-red`. The interface should have a positive `ofport` and no error.

### Optional lab: isolate the ports with VLANs

```text
Figure 2C. Two VLANs on the same bridge

 red/eth0    == veth-red    (access VLAN 10) --+
                                              +-- br-ovs
 yellow/eth0 == veth-yellow (access VLAN 20) --+
```

In Figure 2C, both namespaces still have addresses in `172.20.1.0/24`. OVS puts each port into a different Layer 2 broadcast domain, so red's ARP broadcast cannot reach yellow. The namespace sends ordinary untagged Ethernet frames. The access port assigns the VLAN inside OVS. To carry multiple VLANs between switches, you would use a **trunk**, which can carry frames with 802.1Q VLAN tags.

Inside **ovn-h1**, try the first ping with separate VLANs, then move yellow onto red's VLAN:

```bash
sudo ovs-vsctl set Port veth-red tag=10
sudo ovs-vsctl set Port veth-yellow tag=20
sudo ip -netns red neigh flush dev eth0
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12

sudo ovs-vsctl set Port veth-yellow tag=10
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12
sudo ovs-appctl fdb/show br-ovs
sudo ovs-vsctl clear Port veth-red tag -- clear Port veth-yellow tag
```

**Checkpoint** · The first ping times out. The second succeeds with the original IP addresses. The MAC table shows the VLAN under which OVS learned the addresses.

### Optional lab: drop a ping and trace the OVS decision

So far, `br-ovs` has been forwarding frames as a learning switch. An **OpenFlow rule** lets you tell OVS what to do with a particular kind of packet. A rule has a **match**, which describes the packets it applies to, and an **action**, which tells OVS what to do with them. When multiple rules in the same table match, OVS uses the one with the highest priority.

```text
Figure 2D. Why red can learn yellow's MAC but cannot ping it

 red/eth0              br-ovs, OpenFlow table 0             yellow/eth0
 172.20.1.11                ingress: veth-red              172.20.1.12
      |                            |                              |
      +-- ARP: who has .12? -----> priority 100: no match         |
                                   priority   0: NORMAL --------> |
      <-------------------- ARP reply with yellow's MAC ----------+
      |                                                           |
      +-- ICMP echo request -----> priority 100: DROP        no packet
                                   priority   0: not used
```

In Figure 2D, `NORMAL` means ordinary learning-switch behavior. The priority-0 rule matches everything, so it handles ARP. The priority-100 rule matches IPv4 ICMP traffic only when it enters through `veth-red`. Both rules match red's ping request, so the priority-100 rule wins and yellow never receives it.

Run inside **ovn-h1**, with both VLAN tags cleared if you ran the previous lab. First look up `veth-red`'s OpenFlow port number. The rule uses that number in `in_port`.

```bash
red_port=$(sudo ovs-vsctl get Interface veth-red ofport)
sudo ovs-ofctl add-flow br-ovs 'table=0,priority=0,actions=NORMAL'
sudo ovs-ofctl add-flow br-ovs "table=0,priority=100,in_port=$red_port,icmp,actions=drop"
```

Clear red's cached neighbor entry so the next ping has to resolve yellow's MAC again. The ping should time out, but `neigh show` should still show yellow's MAC. In `dump-flows`, look for the priority-100 rule and its `n_packets` counter. That counter comes from actual traffic.

```bash
sudo ip -netns red neigh flush dev eth0
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12
sudo ip -netns red neigh show
sudo ovs-ofctl dump-flows br-ovs
```

Now give OVS a simulated echo request with red's source IP, yellow's destination IP and red's ingress port. The trace shows which rule matches and the resulting drop. It does not send a packet to yellow.

```bash
sudo ovs-appctl ofproto/trace br-ovs \
    "in_port=$red_port,icmp,nw_src=172.20.1.11,nw_dst=172.20.1.12,icmp_type=8,icmp_code=0"
```

Remove the specific drop rule and try the ping again. The priority-0 `NORMAL` rule can now handle it.

```bash
sudo ovs-ofctl --strict del-flows br-ovs "table=0,priority=100,in_port=$red_port,icmp"
sudo ip netns exec red ping -c 2 -W 1 172.20.1.12
```

**Checkpoint** · The first ping fails even though red learns yellow's MAC. The flow counter and synthetic OVS trace both point to the higher-priority drop. Removing the rule restores the ping. Compare this with the OVN-generated rules and logical trace in [lesson 7](07-troubleshooting.md).

Clean up this exercise inside **ovn-h1**, then return to the Mac.

```bash
sudo ovs-vsctl del-br br-ovs
sudo ip netns del red
sudo ip netns del yellow
exit
```

[Open vSwitch documentation](https://docs.openvswitch.org/en/latest/).
