# 4. Build a cross-host logical switch

[← Previous](03-control-plane.md) · [Contents](../README.md) · [Next →](05-routing.md)

**Goal** · Put Alice and Bob on a shared logical Ethernet segment and watch a ping cross the underlay.

![Alice and Bob share the blue logical switch while their workloads run on separate Lima hosts joined by a Geneve tunnel](../images/ovn-logical-switch.svg)

*Figure 4A. One logical switch, two physical locations.*

The top of Figure 4A is what we define in **Northbound**. We create a Layer 2 switch called `blue` and give it two named logical switch ports (LSPs), `alice-lsp` and `bob-lsp`. At this stage, the ports are reserved for the workloads. OVN creates corresponding records in Southbound so the host controllers can find them.

The bottom of the figure is where we plug in the workloads. On `ovn-h1`, Alice’s `eth0` connects through a veth pair to `veth-alice`, which we attach to `br-int`. We set `iface-id=alice-lsp` on `veth-alice` to tell OVN which logical port goes with that interface. The controller matches the two names and records in Southbound that `alice-lsp` is attached on `ovn-h1`. That association is the **port binding**. Bob’s port is bound the same way on `ovn-h2`.

### Describe the network in Northbound

Run these commands from the **Mac** with `lab.sh` sourced. The `nb` helper runs `sudo ovn-nbctl` inside `ovn-central`. `ovn-nbctl` reads and changes the Northbound database. For example, `nb ls-add blue` runs `vm ovn-central sudo ovn-nbctl ls-add blue` and creates the logical switch `blue`.

```bash
nb ls-add blue
nb lsp-add blue alice-lsp
nb lsp-set-addresses alice-lsp "02:00:00:00:01:11 10.10.1.11"
nb lsp-set-port-security alice-lsp "02:00:00:00:01:11 10.10.1.11"

nb lsp-add blue bob-lsp
nb lsp-set-addresses bob-lsp "02:00:00:00:01:12 10.10.1.12"
nb lsp-set-port-security bob-lsp "02:00:00:00:01:12 10.10.1.12"

nb show
```

The address declaration tells OVN which MAC and IP belong to each logical port. Port security restricts the addresses the workload can use. Linux generates a MAC for each end of a veth pair. In this lab, we choose the workload MAC in Northbound first, then set the namespace’s `eth0` to that same MAC so it matches the port security rule. You could also read the generated `eth0` MAC and use it in the Northbound definition. The host-side veth keeps its generated MAC.

### Plug in the workloads

The logical ports `alice-lsp` and `bob-lsp` already exist in OVN. Now we build the Linux interfaces that will connect to them. Follow Alice’s path in Figure 4A as the `endpoint` helper runs these steps on `ovn-h1`.

1. Create the `alice` network namespace and a veth pair, just as in [lesson 2](02-ovs.md). Name the namespace end `eth0` and the host end `veth-alice`.
2. Bring up loopback and both ends of the veth pair. Give Alice’s `eth0` the MAC `02:00:00:00:01:11` and IP `10.10.1.11/24` that match the addresses declared for `alice-lsp`. Set the veth MTU to 1400 bytes to leave room for Geneve headers.
3. Plug `veth-alice` into the local OVS bridge `br-int` and set `external_ids:iface-id=alice-lsp` on the OVS interface. `ovn-controller` sees that this identifier matches Alice’s logical port and binds it to `ovn-h1` in Southbound.

The second call does the same for Bob on `ovn-h2`. Each call takes the host, namespace name, host-side veth name, MAC address, IP address with prefix, and logical port name, in that order.

```bash
endpoint ovn-h1 alice veth-alice 02:00:00:00:01:11 10.10.1.11/24 alice-lsp
endpoint ovn-h2 bob   veth-bob   02:00:00:00:01:12 10.10.1.12/24 bob-lsp

sb --columns=logical_port,chassis list Port_Binding
nb lsp-get-up alice-lsp
nb lsp-get-up bob-lsp
vm ovn-h1 sudo ovs-vsctl get Interface veth-alice external_ids
vm ovn-h1 sudo ip netns exec alice ping -c 3 -W 2 10.10.1.12
```

In SB, the chassis field should be populated for both workloads. Wait a few seconds and recheck if the ports initially show down.

### Observe the two packets on the wire

```text
Figure 4B. The h1-to-h2 Geneve wire view
[ outer IP: h1 -> h2 ][ UDP dst 6081 ][ Geneve ][ inner Ethernet + IP + ICMP ]
```

In a second **Mac** terminal, source the helpers and start a capture. While it runs, repeat the Alice ping in the first terminal.

```bash
source ./lab.sh
vm ovn-h1 sudo timeout 20 tcpdump -ni any -c 4 'udp port 6081'
```

Compare the outer IPs in Figure 4B with lesson 1's addresses. The tunnels transport frames between chassis, so the central VM is outside the ping path. On a local workload interface you can see the inner ping directly with `vm ovn-h1 sudo timeout 20 tcpdump -ni veth-alice -c 2 icmp`. Repeat the ping during that capture.

**Checkpoint** · Both logical ports are up, Alice can ping Bob, and you can see UDP/6081 between the chassis plus plain ICMP on `veth-alice`. If ports are up and the ping still fails, compare Geneve captures on both hosts. A send on h1 with no receive on h2 points to the underlay or a firewall. See [lesson 7](07-troubleshooting.md).
