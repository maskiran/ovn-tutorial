# 10. Advanced · Stateful ACLs and port security

[Contents](../README.md) · [← Previous advanced lab](09-manual-tunnels.md) · [Next advanced lab →](11-provider-nat.md)

**Prerequisite** · Complete [lesson 6](06-policy.md) and verify Alice can reach Carol. Run the commands from the Mac with `lab.sh` sourced.

![Alice’s port identity is checked on blue and Carol’s traffic is filtered on green](../images/stateful-policy.svg)

*Figure 10A. Port security and a stateful ACL.*

**Goal** · Permit one tested application and see how policy differs from a workload's identity check. In Figure 10A, a `to-lport` ACL acts as traffic leaves green toward a workload. The `allow-related` action uses connection tracking so replies belonging to the permitted connection can pass. Port security separately enforces Alice's declared MAC and IP.

### Start two identical services

Install curl on h1 and check that Python is available on h3.

```bash
vm ovn-h1 sudo apt-get install -y curl
vm ovn-h3 python3 --version
vm ovn-h3 sudo mkdir -p /var/empty
```

In two additional Mac terminals, source `lab.sh` and run one server per terminal.

```bash
vm ovn-h3 sudo ip netns exec carol python3 -m http.server 8080 --bind 10.10.2.13 --directory /var/empty
```

```bash
vm ovn-h3 sudo ip netns exec carol python3 -m http.server 8081 --bind 10.10.2.13 --directory /var/empty
```

Both servers use the same directory. In the first terminal, verify both are reachable before changing the policy.

```bash
vm ovn-h1 sudo ip netns exec alice curl -fsS -o /dev/null --connect-timeout 3 http://10.10.2.13:8080/
vm ovn-h1 sudo ip netns exec alice curl -fsS -o /dev/null --connect-timeout 3 http://10.10.2.13:8081/
```

### Apply and observe the stateful rule

```bash
from_blue='ip4.src == 10.10.1.0/24 && ip4.dst == 10.10.2.0/24'
allow_http="$from_blue && tcp.dst == 8080"

nb acl-add green to-lport 1000 "$from_blue" drop
nb acl-add green to-lport 1100 "$allow_http" allow-related
nb --timeout=20 --wait=hv sync
nb acl-list green

vm ovn-h1 sudo ip netns exec alice curl -fsS -o /dev/null --connect-timeout 3 http://10.10.2.13:8080/
vm ovn-h1 sudo ip netns exec alice curl -fsS -o /dev/null --connect-timeout 3 http://10.10.2.13:8081/
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 1 10.10.2.13
vm ovn-h3 sudo ovs-appctl dpctl/dump-conntrack
```

Figure 10A predicts that 8080 succeeds, 8081 times out, and ICMP times out. Run the connection-tracking dump soon after the request and look for the address pair and TCP port 8080.

Try a logical trace and then change its destination port to 8081. Follow the green egress ACL stage. `--ct=new` supplies simulated connection state.

```bash
vm ovn-central sudo ovn-trace --ct=new blue \
    'inport == "alice-lsp" && eth.src == 02:00:00:00:01:11 && eth.dst == 02:00:00:00:01:01 && ip4.src == 10.10.1.11 && ip4.dst == 10.10.2.13 && ip.ttl == 64 && tcp.src == 40000 && tcp.dst == 8080'
```

### Test port security and restore the lab

Test with Bob on blue so the green ACL cannot explain the result. Alice's real MAC is `02:00:00:00:01:11`. Temporarily replace it with a synthetic MAC, then restore it.

```bash
vm ovn-h1 sudo ip -netns alice link set eth0 down
vm ovn-h1 sudo ip -netns alice link set eth0 address 02:00:00:ff:ff:01
vm ovn-h1 sudo ip -netns alice link set eth0 up
vm ovn-h1 sudo ip -netns alice neigh flush dev eth0
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 1 10.10.1.12

vm ovn-h1 sudo ip -netns alice link set eth0 down
vm ovn-h1 sudo ip -netns alice link set eth0 address 02:00:00:00:01:11
vm ovn-h1 sudo ip -netns alice link set eth0 up
vm ovn-h1 sudo ip -netns alice neigh flush dev eth0
vm ovn-h1 sudo ip netns exec alice ping -c 3 -W 2 10.10.1.12

nb acl-del green to-lport 1100 "$allow_http"
nb acl-del green to-lport 1000 "$from_blue"
nb --timeout=20 --wait=hv sync
vm ovn-h1 sudo ip netns exec alice ping -c 2 -W 2 10.10.2.13
```

Stop both HTTP servers with Ctrl-C. **Checkpoint** · You verified both application ports before applying policy, saw one blocked by the ACL, and recovered the original ping behavior after restoring the MAC and removing the two rules.
