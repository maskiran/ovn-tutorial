# Learn OVS and OVN on a Mac

Build a four-VM lab, send a packet across it, and learn to explain each forwarding decision. Three Ubuntu VMs run Open vSwitch (OVS) and act as OVN chassis. A fourth runs the OVN control plane. Linux network namespaces play the role of small workloads inside the chassis.

Start at lesson 1 and work in order. Commands marked **Mac** go in your macOS terminal. Commands marked with a guest name go inside that VM. Every lesson has a checkpoint so you can tell when it is safe to move on. The setup diagram and other illustrated figures are included as SVGs.

## Core lessons

| Lesson | What you build or observe |
|---|---|
| [1. Set up the Lima VMs](lessons/01-lima.md) | Four Ubuntu guests and verified guest-to-guest connectivity |
| [2. Switch packets with OVS](lessons/02-ovs.md) | A bridge, two namespace endpoints, MAC learning, and optional VLAN and OpenFlow labs |
| [3. Bring up the OVN control plane](lessons/03-control-plane.md) | Northbound and Southbound databases, northd and three chassis |
| [4. Build a cross-host logical switch](lessons/04-logical-switch.md) | Port binding, Geneve, and a packet capture between two chassis |
| [5. Route between logical switches](lessons/05-routing.md) | A second subnet, a distributed router and a third workload |
| [6. Apply an OVN traffic policy](lessons/06-policy.md) | An ACL that blocks one path |
| [7. Trace and troubleshoot](lessons/07-troubleshooting.md) | Logical trace, real packets and a reversible binding failure |
| [8. Beyond the lab and cleanup](lessons/08-next-steps.md) | Provider networks, gateways, NAT, HA, and how to stop or rebuild |

## Advanced labs

Run these when you want to go deeper. Each lesson lists its prerequisites and how to undo its changes. Keep the guests running through the labs you plan to complete.

| Lesson | What you build or observe |
|---|---|
| [9. Manual VXLAN and Geneve](lessons/09-manual-tunnels.md) | A three-host tunnel tree and a deliberate key mismatch |
| [10. Stateful ACLs and port security](lessons/10-stateful-policy.md) | An HTTP allow rule, connection tracking and workload MAC enforcement |
| [11. Provider networks and NAT](lessons/11-provider-nat.md) | An isolated external segment, an h3 gateway, SNAT and a floating IP |
| [12. Failure drills and capstone](lessons/12-failure-drills.md) | Gateway, MTU and control-plane failures, plus four packet paths |

## Final optional lab

[13. Configure DHCP for workloads](lessons/13-dhcp.md) shows Alice, Bob, and Carol getting their IPv4 addresses and gateways from OVN.

Allow 8 GiB of configured guest RAM in total, plus memory for macOS, and space for four sparse guest disks (12 GiB virtual capacity each). The lessons target Lima 2.3.x and Ubuntu 26.04 LTS. Workloads use IPv4. The four VMs connect over Lima’s built-in `user-v2` network.

All figures and helpers live in this repository. Open this file in a Markdown preview for the illustrated figures.

The command helpers live in [lab.sh](lab.sh). Start with [lesson 1](lessons/01-lima.md).
