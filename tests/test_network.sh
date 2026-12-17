#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== network parsing (fixtures)"
export SX_PROC_NET=$TESTS_DIR/fixtures/proc_net SX_PIDMAP_FILE=$TESTS_DIR/fixtures/pidmap.txt
collect_sockets
S=$(cat "$SX_SOCK_FILE")
assert_contains "$S" $'tcp\t127.0.0.1\t8080\t0.0.0.0\t0\tLISTEN' "IPv4 loopback listener decoded"
assert_contains "$S" $'tcp\t0.0.0.0\t4444' "wildcard listener on 4444"
assert_contains "$S" $'tcp\t::1\t631' "IPv6 loopback decoded"
assert_contains "$S" $'tcp\t2001:db8::1\t9000' "IPv6 address compressed"
assert_contains "$S" $'tcp\t10.0.2.15\t50000\t34.216.184.93\t443\tESTABLISHED' "established connection decoded"
assert_contains "$S" $'tcp\t10.0.2.15\t40000\t34.216.184.93\t443' "IPv4-mapped IPv6 shown as IPv4"
assert_contains "$S" $'external' "external scope classified"
assert_contains "$S" $'\t1001\t111\tpython3\t' "pid/process joined by inode"
assert_contains "$S" $'udp\t0.0.0.0\t68' "UDP socket parsed"
L=$(sock_listeners)
assert_contains "$L" $'tcp\t22\t0.0.0.0' "sock_listeners has ssh port"
assert_contains "$L" $'udp\t68' "sock_listeners includes bound UDP"
assert_not_contains "$L" $'\t443\t' "established sockets are not listeners"
G=$(net_group_remotes)
assert_contains "$G" "34.216.184.93" "remote hosts grouped"
assert_contains "$G" "203.0.113.9" "inbound remote grouped"
default_gateway; assert_equal "192.168.1.1" "$GATEWAY" "default gateway decoded from /proc/net/route"
primary_iface;   assert_equal "eth0" "$PRIMARY_IF" "primary interface from route table"
collect_net
assert_true "interfaces parsed" test ${#NET_IF[@]} -eq 2
assert_equal "1048576" "${NET_RXB[1]}" "rx bytes parsed"
assert_equal "0" "${NET_RXRATE[1]}" "first sample has zero rate"
# counter reset handling: smaller counter => rate 0, no negative values
_NET_PREV_RX[eth0]=999999999; sleep 0.1; collect_net
assert_equal "0" "${NET_RXRATE[1]}" "counter reset yields zero rate"
# missing files: clean failure, no crash
export SX_PROC_NET=$T_TMP/nonexistent; assert_false "missing /proc/net handled" collect_net
t_summary
