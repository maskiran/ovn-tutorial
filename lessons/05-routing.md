# 5. Route between logical switches

[← Previous](04-logical-switch.md) · [Contents](../README.md) · [Next →](06-policy.md)

**Goal** · Add Carol on the third host and make a logical router forward across the two overlay subnets.

```text
Figure 5A. Two networks joined by a logical router

 Alice .11 ---+                                    +--- Carol .13
              |                                    |
 Bob .12 -----+--- blue -- blue-to-r1  green-to-r1 -- green
                           |               |
                          lr-blue       lr-green
                       10.10.1.1/24   10.10.2.1/24
                           +------ r1 -----+

 Alice on h1, Bob on h2, Carol on h3
 blue is 10.10.1.0/24 and green is 10.10.2.0/24
```

Figure 5A shows two links to `r1`. Each has a switch-facing logical port of type `router` and a router-facing port with a gateway MAC and IP. OVN programs the router behavior on the chassis so east-west traffic can be routed without a hop through `ovn-central`.

### Build green and prove the gateway is needed

Run from the **Mac**.

```bash
nb ls-add green
nb lsp-add green carol-lsp
nb lsp-set-addresses carol-lsp "02:00:00:00:02:13 10.10.2.13"
nb lsp-set-port-security carol-lsp "02:00:00:00:02:13 10.10.2.13"
endpoint ovn-h3 carol veth-carol 02:00:00:00:02:13 10.10.2.13/24 carol-lsp

vm ovn-h1 sudo ip -netns alice route get 10.10.2.13
```

The last command should say the network is unreachable. Alice has a route to her own subnet, and Figure 5A's gateway is still missing.

### Connect both router legs

```bash
nb lr-add r1
nb lrp-add r1 lr-blue 02:00:00:00:01:01 10.10.1.1/24
nb lrp-add r1 lr-green 02:00:00:00:02:01 10.10.2.1/24

nb lsp-add blue blue-to-r1
nb lsp-set-type blue-to-r1 router
nb lsp-set-addresses blue-to-r1 router
nb lsp-set-options blue-to-r1 router-port=lr-blue

nb lsp-add green green-to-r1
nb lsp-set-type green-to-r1 router
nb lsp-set-addresses green-to-r1 router
nb lsp-set-options green-to-r1 router-port=lr-green

vm ovn-h1 sudo ip -netns alice route replace default via 10.10.1.1
vm ovn-h2 sudo ip -netns bob route replace default via 10.10.1.1
vm ovn-h3 sudo ip -netns carol route replace default via 10.10.2.1
```

OVN gets connected routes from the router interface prefixes. The workloads need their own routes because each namespace makes its own next-hop decision.

```bash
nb show
vm ovn-h1 sudo ip -netns alice route get 10.10.2.13
vm ovn-h1 sudo ip netns exec alice ping -c 3 -W 2 10.10.2.13
vm ovn-h1 sudo ip -netns alice neigh show
vm ovn-h3 sudo ip netns exec carol ping -c 3 -W 2 10.10.1.12
```

Use Figure 5A to explain why Alice learns a neighbor entry for `10.10.1.1` when reaching Carol. To see the router's MAC rewrite, run these captures in different **Mac** terminals while repeating the Alice-to-Carol ping. Compare the same echo request in both captures.

```bash
vm ovn-h1 sudo timeout 20 tcpdump -eni veth-alice -c 2 icmp
```

```bash
vm ovn-h3 sudo timeout 20 tcpdump -eni veth-carol -c 2 icmp
```

**Checkpoint** · Both routed pings work. The request has Alice and Carol's IPs at both ends. Its Ethernet destination starts as the blue gateway MAC and finishes as Carol's MAC.
