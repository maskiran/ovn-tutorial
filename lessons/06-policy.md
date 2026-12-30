# 6. Apply an OVN traffic policy

[← Previous](05-routing.md) · [Contents](../README.md) · [Next →](07-troubleshooting.md)

**Goal** · Use an access control list (ACL) to block one path and verify that other traffic still passes.

### Drop one request path

```text
Figure 6A. An ACL on ingress to blue

 Alice -> alice-lsp -> [ blue ACL ] -- request to Carol --> DROP
                                   -- request to Bob ----> forward
 Bob   -> bob-lsp   -> [ blue ACL ] -- request to Carol --> forward via r1
```

The `from-lport` direction in Figure 6A means the packet arrives **from** a logical port into the switch. A higher numerical priority wins among matching ACLs in the same stage and tier. This rule matches only Alice's IPv4 ICMP echo requests destined for Carol. ARP can still succeed. Run on the **Mac**.

```bash
nb --wait=hv acl-add blue from-lport 1000 \
    'inport == "alice-lsp" && ip4.dst == 10.10.2.13 && icmp4.type == 8' drop
nb acl-list blue

vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.1.12
vm ovn-h2 sudo ip netns exec bob ping -c 2 -W 2 10.10.2.13
```

Look for the outcome in Figure 6A. The first ping should fail. The next two should succeed. `--wait=hv` waits for the chassis to process the change. If a command hangs, interrupt it, check chassis connectivity, and run `nb acl-list blue` before retrying.

```bash
nb --wait=hv acl-del blue from-lport 1000 \
    'inport == "alice-lsp" && ip4.dst == 10.10.2.13 && icmp4.type == 8'
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

A stateful ACL can use `allow-related` so connection tracking remembers permitted flows and handles associated return traffic. Our drop rule is an example of matching an individual packet. [OVN Northbound schema and ACL reference](https://www.ovn.org/support/dist-docs/ovn-nb.5.html).

**Checkpoint** · The ACL blocked Alice’s ping to Carol. Removing it restored the ping.
