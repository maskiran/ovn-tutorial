# 12. Advanced · Failure drills and packet-path capstone

[Contents](../README.md) · [← Previous advanced lab](11-provider-nat.md) · [Next →](13-dhcp.md)

**Prerequisite** · Complete [lesson 7](07-troubleshooting.md). For the fourth capstone path, keep the [provider extension](11-provider-nat.md) active. Use the Mac terminal with `lab.sh` sourced.

![Troubleshooting checks at each layer from the guest to the datapath](../images/troubleshooting.svg)

*Figure 12A. Troubleshooting from the workload to the datapath.*

**Goal** · Predict a failure, find evidence at the right layer in Figure 12A, and restore the working configuration.

### Trace the same packet at two layers

Repeat the `ovn-trace` from [lesson 7](07-troubleshooting.md#simulate-the-logical-decision). The command below simulates the corresponding packet at its actual ingress port on h1.

```bash
alice_port=$(vm ovn-h1 sudo ovs-vsctl get Interface veth-alice ofport)
vm ovn-h1 sudo ovs-appctl ofproto/trace br-int \
    "in_port=$alice_port,icmp,dl_src=02:00:00:00:01:11,dl_dst=02:00:00:00:01:01,nw_src=10.10.1.11,nw_dst=10.10.2.13,nw_ttl=64,icmp_type=8,icmp_code=0"
```

Compare the selected logical output with the concrete flow actions. A synthetic trace with missing dynamic state can produce a different result from a live packet. Warm the path with a ping, then capture traffic on the veth or tunnel to check your interpretation.

### Give Alice an incorrect gateway

```bash
vm ovn-h1 sudo ip -netns alice route replace default via 10.10.1.99
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 1 10.10.2.13
vm ovn-h1 sudo ip -netns alice route get 10.10.2.13
vm ovn-h1 sudo ip -netns alice neigh show dev eth0

vm ovn-h1 sudo ip -netns alice route replace default via 10.10.1.1
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

At the workload layer in Figure 12A, the destination is correct and the next hop is wrong. Alice should have an unresolved neighbor entry for `10.10.1.99`, possibly shown as `INCOMPLETE` or `FAILED`. The logical network itself can still forward a correctly formed packet.

### Test the local MTU boundary

```bash
vm ovn-h1 sudo ip netns exec alice ping -M do -s 1372 -c 2 -W 2 10.10.1.12
vm ovn-h1 sudo ip netns exec alice ping -M do -s 1400 -c 2 -W 2 10.10.1.12
```

With standard IPv4 and ICMP headers, 1372 bytes of payload plus 28 bytes of headers fits the namespace's 1400-byte MTU. A 1400-byte payload exceeds that MTU, so the second test should report a local error. If the first also fails, verify small pings and the tunnel's underlay path before changing the workload MTU.

### Interrupt the control plane briefly

This drill interrupts only the lab's `ovn-central` service. First warm Alice-to-Bob traffic. Then stop central, check the controller, and see whether the existing ping path survives. Start central again even if the ping fails. Use a second terminal for the start command if a connection check needs to be interrupted.

```bash
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.1.12
vm ovn-central sudo systemctl stop ovn-central
vm ovn-h1 sudo ovn-appctl -t ovn-controller connection-status
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.1.12
vm ovn-central sudo systemctl start ovn-central
nb --timeout=20 --wait=hv sync
sb show
```

If the connection initially appears live, give the controller time to detect the outage. Compare your observation to [Figure 8B](08-next-steps.md#what-fails-when-central-goes-down). The point is to distinguish the state needed to install flows from the flows already available for forwarding.

### Capstone · Explain four packet paths

For a same-host comparison, add a temporary neighbor named Dana to blue on h1.

```bash
nb lsp-add blue dana-lsp
nb lsp-set-addresses dana-lsp "02:00:00:00:01:14 10.10.1.14"
nb lsp-set-port-security dana-lsp "02:00:00:00:01:14 10.10.1.14"
endpoint ovn-h1 dana veth-dana 02:00:00:00:01:14 10.10.1.14/24 dana-lsp
nb lsp-get-up dana-lsp
```

Sketch what happens before running these tests. Record source and destination MACs and IPs, next hop, TTL change, tunnel endpoints when applicable, and any policy or NAT action.

| Path | Test | What to explain |
|---|---|---|
| Same switch and chassis | Alice pings Dana at `10.10.1.14` | Where local OVS delivers the frame |
| Same switch across chassis | Alice pings Bob at `10.10.1.12` | Where Geneve begins and ends |
| Different switches | Alice pings Carol at `10.10.2.13` | Where the gateway rewrites Ethernet headers |
| Provider path, if installed | Bob pings ext at `172.31.250.254`, then ext pings Alice's floating IP `172.31.250.100` | Which address changes at h3 in each direction |

On h1, compare `udp port 6081` captures for Alice-to-Dana and Alice-to-Bob. Focus on the unicast echo after neighbor resolution. An ARP broadcast can still involve remote ports. At the routed destination capture and compare the MACs with [lesson 5](05-routing.md). For the provider path, repeat [lesson 11's captures](11-provider-nat.md#inbound--try-a-floating-ip).

Remove Dana after the comparison.

```bash
vm ovn-h1 sudo ovs-vsctl del-port br-int veth-dana
vm ovn-h1 sudo ip netns del dana
nb lsp-del dana-lsp
```

**Checkpoint** · Explain which packet path you can diagnose with a neighbor table, a logical trace, an OVS trace, or a packet capture. Clean up the [provider extension](11-provider-nat.md#remove-the-provider-extension) when done, then [pause or delete the lab](08-next-steps.md#stop-for-the-day).
