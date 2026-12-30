# Source this file from a macOS zsh or Bash session in the repository.
vm() {
    limactl shell "$1" -- "${@:2}"
}

nb() {
    vm ovn-central sudo ovn-nbctl "$@"
}

sb() {
    vm ovn-central sudo ovn-sbctl "$@"
}

underlay_ip() {
    vm "$1" ip -o -4 addr show scope global |
        awk -v prefix="${OVN_LAB_PREFIX:-192.168.104}." '
            $3 == "inet" && index($4, prefix) == 1 {
                split($4, address, "/")
                result = address[1]
                count++
            }
            END {
                if (count != 1) exit 1
                print result
            }
        '
}

# Usage: endpoint HOST NAMESPACE ROOT_VETH MAC ADDRESS/CIDR LOGICAL_PORT
endpoint() {
    vm "$1" sudo bash -se -- "$2" "$3" "$4" "$5" "$6" <<'GUEST'
namespace=$1 root_end=$2 mac=$3 address=$4 logical_port=$5
ip netns add "$namespace"
ip link add "$root_end" type veth peer name eth0 netns "$namespace"
ip -netns "$namespace" link set lo up
ip -netns "$namespace" link set eth0 address "$mac" mtu 1400 up
ip -netns "$namespace" addr add "$address" dev eth0
ip link set "$root_end" mtu 1400 up
ovs-vsctl add-port br-int "$root_end" -- set Interface "$root_end" external_ids:iface-id="$logical_port"
GUEST
}
