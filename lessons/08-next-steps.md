# 8. Beyond the lab and cleanup

[← Previous](07-troubleshooting.md) · [Contents](../README.md)

**Goal** · Map this lab to a larger deployment and decide how to preserve or remove the lab.

### Where an external network fits

```text
Figure 8A. Conceptual path to an external network

 workload -> overlay switch -> logical router -> external logical switch
                                                        |
                                                    localnet port
                                                        |
                                              mapped OVS provider bridge
                                                        |
                                                  external network
```

The connections in Figure 8A extend the router from [Figure 5A](05-routing.md#5-route-between-logical-switches). A logical **localnet** port links a logical switch to an external Layer 2 network. A chassis maps the localnet's network name to an OVS provider bridge using `ovn-bridge-mappings`. An uplink on that bridge provides access to the external network.

A **gateway chassis** can host the external-facing side of a distributed router. **SNAT** can replace an outbound workload's source address with an address reachable from outside. **DNAT** can translate an inbound destination address to an internal workload address. Figure 8A shows where these features fit when a network needs external connectivity. The lab's `r1` has only its two internal router ports and cannot route workloads to the internet. [OVN architecture manual](https://www.ovn.org/support/dist-docs/ovn-architecture.7.html).

### What fails when central goes down

```text
Figure 8B. Two separate dependencies

 Configuration:  NB + SB + northd -> controllers -> new rules and bindings
 Forwarding:     workload -> local OVS -> tunnel -> peer OVS -> workload
```

In Figure 8B, the chassis forward directly using installed rules. An interruption of central services can leave existing traffic working while updates and new bindings stall. A production design typically uses clustered databases, protected control connections, and gateway redundancy where external connectivity needs it.

**Review checkpoint** · Explain where you would look for a requested switch, a chassis binding, a programmed OpenFlow rule and a real packet. Use [Figure 3A](03-control-plane.md#3-bring-up-the-ovn-control-plane) and [Figure 7A](07-troubleshooting.md#7-trace-and-troubleshoot) to check your answers.

If you want to build Figure 8A, continue with [provider networks and NAT](11-provider-nat.md). To test Figure 8B, use the [advanced failure drills](12-failure-drills.md).

### Stop for the day

From the **Mac**, stop only the four lab guests.

```bash
for host in ovn-h1 ovn-h2 ovn-h3 ovn-central; do
    limactl stop "$host"
done
```

Guest disks, installed packages, and NB/SB configuration persist. Namespace interfaces and routes are runtime Linux state. To resume, start the four guests with `limactl start NAME`, source `lab.sh`, and repeat the address check in lesson 1. If addresses changed, repeat the listener and chassis external-ID configuration in lesson 3. Then delete any stale OVS port records from the rebuilt hosts and recreate the endpoints. Leave the logical switches and router in place.

```bash
vm ovn-h1 sudo ovs-vsctl --if-exists del-port br-int veth-alice
vm ovn-h2 sudo ovs-vsctl --if-exists del-port br-int veth-bob
vm ovn-h3 sudo ovs-vsctl --if-exists del-port br-int veth-carol

endpoint ovn-h1 alice veth-alice 02:00:00:00:01:11 10.10.1.11/24 alice-lsp
endpoint ovn-h2 bob   veth-bob   02:00:00:00:01:12 10.10.1.12/24 bob-lsp
endpoint ovn-h3 carol veth-carol 02:00:00:00:02:13 10.10.2.13/24 carol-lsp

vm ovn-h1 sudo ip -netns alice route replace default via 10.10.1.1
vm ovn-h2 sudo ip -netns bob route replace default via 10.10.1.1
vm ovn-h3 sudo ip -netns carol route replace default via 10.10.2.1
vm ovn-h1 sudo ip netns exec alice ping -c 3 -W 2 10.10.2.13
```

If you stopped midway through the course, recreate only the endpoints and routes from the lessons you completed.

### Delete the lab when you are finished

These commands permanently remove the four lab disks and their configuration. Run them only after you have stopped the lab and decided to discard it.

```bash
limactl delete ovn-h1 ovn-h2 ovn-h3 ovn-central
limactl list
```
