#!/bin/bash
# verify-router.sh
# AWS iptables load balancing lab: router-side verification
#
# Run on the router. Checks the NAT rules that make the load balancer and the SSH forwarding.
#
# Usage: sudo ./verify-router.sh
#
# Written by: Avraham Abel

# Welcome splash screen
printf '#%.0s' {1..50}
printf "\n"
echo "  iptables Load Balancer - Router Check"
printf '#%.0s' {1..50}
printf "\n"

if [ "$EUID" -ne 0 ]
then
 echo "Error! You must run this script with root privileges. Please use sudo!" >&2
 exit 1
fi

pass=0
fail=0

# Function: check
# $1 = description, $2 = 0 for pass (anything else = fail)
check () {
 if [ "$2" -eq 0 ]
 then
  echo "[ OK ]   $1"
  pass=$((pass + 1))
 else
  echo "[FAIL]   $1"
  fail=$((fail + 1))
 fi
}

rules=$(iptables -t nat -S PREROUTING)

# 1. Port 80 rules: exactly four, with the probabilities 0.25, 0.33333, 0.5 and none
echo ""
echo "1. Port 80 load balancing rules"
count=$(grep -c -- "--dport 80 " <<< "$rules")
[ "$count" -eq 4 ]
check "Four port 80 DNAT rules (found ${count})" $?

for entry in "10.3.45.11:0.25" "10.3.45.21:0.33333" "10.3.45.22:0.5"
do
 ip="${entry%%:*}"
 prob="${entry#*:}"
 grep -- "--dport 80 " <<< "$rules" | grep -- "--probability ${prob}" | grep -q -- "--to-destination ${ip}:80"
 check "${ip} gets probability ${prob}" $?
done

grep -- "--dport 80 " <<< "$rules" | grep -v -- "statistic" | grep -q -- "--to-destination 10.3.45.23:80"
check "10.3.45.23 takes the remaining traffic (no probability)" $?

# 2. SSH forwarding
echo ""
echo "2. SSH port forwarding"
for entry in "2211:10.3.45.11" "2221:10.3.45.21" "2222:10.3.45.22" "2223:10.3.45.23"
do
 port="${entry%%:*}"
 ip="${entry#*:}"
 grep -q -- "--dport ${port} .*--to-destination ${ip}:22" <<< "$rules"
 check "Port ${port} forwards to ${ip}:22" $?
done

# 3. Return traffic: replies must come back through the router
echo ""
echo "3. Return traffic"
iptables -t nat -S POSTROUTING | grep -q -- "-j MASQUERADE"
check "POSTROUTING masquerades the traffic" $?

# 4. Rules survive a reboot
echo ""
echo "4. Saved rules"
grep -q -- "--dport 80" /etc/sysconfig/iptables 2>/dev/null
check "Port 80 rules are saved in /etc/sysconfig/iptables" $?

echo ""
echo "Result: ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
