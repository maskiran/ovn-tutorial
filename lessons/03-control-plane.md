# 3. Bring up the OVN control plane

[← Previous](02-ovs.md) · [Contents](../README.md) · [Next →](04-logical-switch.md)

**Goal** · See all three chassis register in the Southbound database.

```text
Figure 3A. From requested network to forwarding rules

 Mac -> ovn-nbctl -> [ NB database ] -> ovn-northd -> [ SB database ]
                      desired topology                logical flows,
                                                      chassis and bindings
                                                    ^          |
                            registration and status |          | read
                                                    |          v
                                             ovn-controller on each chassis
                                                          |
                                                          v
                                                 local OVS / br-int
```

Follow Figure 3A from left to right. **Northbound (NB)** holds the network you describe. **ovn-northd** converts those objects into logical flows in **Southbound (SB)**. **ovn-controller** on each chassis reads SB, reports local information back to it, and programs that chassis's OVS. A **chassis** is a host participating in OVN. `br-int` is the local integration bridge where workloads and tunnels meet.

### Install central services

Run from the **Mac**. The central VM's NB database is accessed locally through its Unix socket by the `nb` helper. Only the Southbound database gets a TCP listener, bound to the lab address. The three controllers connect to that listener.

```bash
vm ovn-central sudo apt-get update &&
vm ovn-central sudo apt-get install -y ovn-central &&
vm ovn-central sudo systemctl enable --now ovn-central

central_ip=$(underlay_ip ovn-central) &&
sb set-connection "ptcp:6642:$central_ip"

# Verify local access to the Northbound DB. The topology is still empty.
nb show
# Show the TCP listener configured in the Southbound DB.
sb get-connection
# Verify that Linux is actually listening on TCP port 6642 at the user-v2 address.
vm ovn-central sudo ss -lntp 'sport = :6642'
```

An empty `nb show` is normal. The listener should be on the discovered user-v2 address of `ovn-central` on port `6642`. Here `ptcp` means listen for TCP connections. Keep this listener on the user-v2 interface.

### Install and configure the chassis

Run from the **Mac**.

```bash
central_ip=$(underlay_ip ovn-central) &&
for host in ovn-h1 ovn-h2 ovn-h3; do
    encap_ip=$(underlay_ip "$host") &&
    vm "$host" sudo apt-get install -y ovn-host &&
    vm "$host" sudo ovs-vsctl set Open_vSwitch . \
        "external_ids:ovn-remote=tcp:$central_ip:6642" \
        external_ids:ovn-encap-type=geneve \
        "external_ids:ovn-encap-ip=$encap_ip" &&
    vm "$host" sudo systemctl enable --now ovn-controller || break
done
```

The `ovn-remote` value connects the lower half of Figure 3A to SB. `ovn-encap-ip` is the VM’s IP address that other chassis use to send it Geneve traffic.

```bash
sb --columns=name,hostname,encaps list Chassis
sb --columns=type,ip,chassis_name list Encap
vm ovn-h1 sudo ovs-vsctl show
vm ovn-h1 sudo ovn-appctl -t ovn-controller connection-status
```

**Checkpoint** · After convergence, SB lists three distinct chassis and three Geneve encapsulation IPs. The local OVS shows `br-int` and the controller reports `connected`. Chassis names are typically IDs, so use the hostname or encapsulation IP to identify each. If registration is missing, inspect `vm ovn-h1 sudo journalctl -u ovn-controller -n 40 --no-pager` and recheck the listener and IPs.

[OVN Debian and Ubuntu packaging](https://docs.ovn.org/en/latest/intro/install/debian.html) · [OVN command manuals](https://www.ovn.org/support/dist-docs/).
