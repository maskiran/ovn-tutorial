# 1. Set up the Lima VMs

[Contents](../README.md) · [Next →](02-ovs.md)

**Goal** · Start four Ubuntu VMs and verify connectivity between them.

![Four Lima VMs connected to user-v2. ovn-central runs the OVN control plane, and ovn-h1 through ovn-h3 run OVS and workloads.](../images/lab-topology.svg)

(In a real deployment, the Lima compute VMs represent physical host machines, and each network namespace represents a guest VM running on one of those hosts.)

All four Lima VMs attach to Lima’s built-in `user-v2` network so they can reach each other. Select it with `--network=lima:user-v2`. In the diagram, `ovn-central` is the Lima VM for the OVN control plane, and `ovn-h1`, `ovn-h2`, and `ovn-h3` are the Lima VMs that will run OVS and host the workloads. [Lima user-v2 documentation](https://lima-vm.io/docs/config/network/user-v2/).

### Create and start the VMs

Run the commands on your **Mac** from the tutorial directory. Start with `limactl list` to see whether any of the four names are already in use. If you already created these VMs with an earlier version of the tutorial, check their network configuration before reusing them.

```bash
limactl list

for host in ovn-central ovn-h1 ovn-h2 ovn-h3; do
    limactl create -y --name="$host" --vm-type=vz --network=lima:user-v2 \
        --cpus=2 --memory=2 --disk=12 --mount-none --containerd=none \
        template:ubuntu-26.04 || break
    limactl start -y "$host" || break
done
limactl list
```

The first image download may take a few minutes. If the loop stops, use `limactl list` to find where it stopped. For an existing lab VM that uses `user-v2`, start it with `limactl start -y NAME`. To resume creating missing VMs, rerun the two commands with `host` set to each missing name.

### Check connectivity

`source ./lab.sh` loads the `vm` helper. `vm NAME COMMAND` is shorthand for `limactl shell NAME -- COMMAND`.

```bash
source ./lab.sh

for host in ovn-central ovn-h1 ovn-h2 ovn-h3; do
    printf '\n%s\n' "$host"
    vm "$host" ip -br -4 addr
    underlay_ip "$host"
done
```

The `underlay_ip` helper reads the VM’s IP on the default `user-v2` subnet, `192.168.104.0/24`. If it shows no address, check the guest’s interface list and run `limactl network list` on the Mac. If you changed the `user-v2` subnet to another /24, set `OVN_LAB_PREFIX` to its first three octets in each Mac terminal where you use the helper.

```bash
central_ip=$(underlay_ip ovn-central) &&
h2_ip=$(underlay_ip ovn-h2) &&
h3_ip=$(underlay_ip ovn-h3) &&
vm ovn-h1 ping -c 2 -W 2 "$central_ip" &&
vm ovn-h1 ping -c 2 -W 2 "$h2_ip" &&
vm ovn-h1 ping -c 2 -W 2 "$h3_ip" &&
vm ovn-h2 ping -c 2 -W 2 "$central_ip" &&
vm ovn-h2 ping -c 2 -W 2 "$h3_ip" &&
vm ovn-h3 ping -c 2 -W 2 "$central_ip"
```

**Checkpoint** · All four VMs have distinct `user-v2` addresses and the pings succeed. If h1 cannot ping h2, run `vm ovn-h1 ip route get "$h2_ip"` and check which interface the route uses.

**New terminal tip** · Run `source ./lab.sh` from the tutorial directory in each Mac terminal you use. Enter a guest interactively with `limactl shell ovn-h1`, then use `exit` to return.
