# 11. Advanced · Provider networks, gateway chassis and NAT

[Contents](../README.md) · [← Previous advanced lab](10-stateful-policy.md) · [Next advanced lab →](12-failure-drills.md)

**Prerequisite** · Complete [lesson 5](05-routing.md). If you ran lesson 10, remove its ACLs first. Run from the Mac with `lab.sh` sourced.

![r1 reaches an external namespace through a provider bridge on h3](../images/provider-nat.svg)

*Figure 11A. An isolated provider network and NAT on h3.*

**Goal** · Send traffic between the overlay and a simulated external network, then observe the address changes in each direction.

### Build the simulated provider segment

In Figure 11A, the external network is a namespace attached to `br-ex` on h3. OVN uses the bridge mapping `lab-ex:br-ex` to patch its integration bridge into that segment. Only the simulated external workload plugs into `br-ex`. The Lima interface stays on the underlay.

```bash
vm ovn-h3 sudo bash -se <<'GUEST'
ovs-vsctl add-br br-ex
ovs-vsctl set-fail-mode br-ex standalone
ovs-vsctl set Open_vSwitch . external_ids:ovn-bridge-mappings=lab-ex:br-ex
ip netns add ext
ip link add v-ext type veth peer name eth0 netns ext
ip link set v-ext up
ip -netns ext link set lo up
ip -netns ext link set eth0 up
ip -netns ext addr add 172.31.250.254/24 dev eth0
ovs-vsctl add-port br-ex v-ext
GUEST

nb ls-add external
nb lsp-add external provider
nb lsp-set-type provider localnet
nb lsp-set-addresses provider unknown
nb lsp-set-options provider network_name=lab-ex

nb lrp-add r1 r1-ex 02:00:00:00:30:01 172.31.250.1/24
nb lsp-add external external-to-r1
nb lsp-set-type external-to-r1 router
nb lsp-set-addresses external-to-r1 router
nb lsp-set-options external-to-r1 router-port=r1-ex
```

Choose the registered chassis **name** for h3. The OVS system ID is usually a UUID. It should match the `name` in the Southbound row below. Check that the row appears before applying the gateway setting.

```bash
gateway_chassis=$(vm ovn-h3 sudo ovs-vsctl get Open_vSwitch . external_ids:system-id | tr -d '"')
sb --columns=name,hostname find Chassis "name=$gateway_chassis"
```

```bash
nb lrp-set-gateway-chassis r1-ex "$gateway_chassis" 100
nb --timeout=20 --wait=hv sync
nb lrp-get-gateway-chassis r1-ex
vm ovn-h3 sudo ovs-vsctl show
vm ovn-h3 sudo ip netns exec ext ping -c 3 -W 2 172.31.250.1
```

**Checkpoint** · The gateway is registered, OVS shows patch ports between `br-int` and `br-ex`, and ext can ping r1's external address. If any check fails, compare the localnet port's `network_name` with the bridge mapping and the gateway chassis value with the actual SB chassis name.

### Outbound · Observe SNAT

Ext has only its connected route. SNAT changes an overlay workload's source address to `172.31.250.1`, which ext can reply to directly. In Figure 11A, the translation happens at the gateway on h3.

```bash
nb lr-nat-add r1 snat 172.31.250.1 10.10.1.0/24
nb lr-nat-add r1 snat 172.31.250.1 10.10.2.0/24
nb --timeout=20 --wait=hv sync
nb lr-nat-list r1
```

In a second Mac terminal, source `lab.sh` and start the capture. Repeat the ping in the first terminal while it runs.

```bash
vm ovn-h3 sudo ip netns exec ext timeout 20 tcpdump -eni eth0 -c 4 icmp
```

```bash
vm ovn-h2 sudo ip netns exec bob ping -c 3 -W 2 172.31.250.254
```

**Checkpoint** · The echo request reaches ext with source `172.31.250.1`, and Bob receives the replies. The external subnet is directly connected to r1, so this exercise requires neither an upstream default route nor a real uplink.

### Inbound · Try a floating IP

A floating IP here is a stable external address mapped to Alice's private IP. With `dnat_and_snat`, OVN translates the external destination to Alice's address and translates the corresponding replies back.

```bash
nb lr-nat-add r1 dnat_and_snat 172.31.250.100 10.10.1.11
nb --timeout=20 --wait=hv sync
nb lr-nat-list r1
vm ovn-h3 sudo ip netns exec ext ping -c 3 -W 2 172.31.250.100
```

Run packet captures on ext's `eth0` and on h1's `veth-alice` while repeating the ping. Figure 11A predicts that the request targets `172.31.250.100` at ext and `10.10.1.11` at Alice.

```bash
vm ovn-h1 sudo timeout 20 tcpdump -eni veth-alice -c 4 icmp
```

For a TCP check, start a temporary HTTP service in Alice. Create an empty directory first and install curl on h3 if needed.

```bash
vm ovn-h1 sudo mkdir -p /var/empty
vm ovn-h1 sudo ip netns exec alice python3 -m http.server 8080 --bind 10.10.1.11 --directory /var/empty
```

From another Mac terminal with the helpers sourced:

```bash
vm ovn-h3 sudo apt-get install -y curl
vm ovn-h3 sudo ip netns exec ext curl -fsS -o /dev/null --connect-timeout 3 http://172.31.250.100:8080/
```

**Checkpoint** · Ext can reach Alice through the floating IP. Stop the HTTP server with Ctrl-C.

### Remove the provider extension

You can leave this extension running for the capstone's fourth packet path. Run these commands once finished to return to the two internal switches.

```bash
nb lr-nat-del r1 dnat_and_snat 172.31.250.100
nb lr-nat-del r1 snat 10.10.1.0/24
nb lr-nat-del r1 snat 10.10.2.0/24
nb lrp-del r1-ex
nb ls-del external
nb --timeout=20 --wait=hv sync

vm ovn-h3 sudo ovs-vsctl remove Open_vSwitch . external_ids ovn-bridge-mappings
vm ovn-h3 sudo ovs-vsctl del-br br-ex
vm ovn-h3 sudo ip netns del ext
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

[OVN gateway and NAT command reference](https://www.ovn.org/support/dist-docs/ovn-nbctl.8.html).
