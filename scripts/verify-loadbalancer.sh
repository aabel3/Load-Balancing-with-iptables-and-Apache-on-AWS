#!/bin/bash
# verify-loadbalancer.sh
# AWS iptables load balancing lab: client-side verification
#
# Run on any computer that can reach the router's public IP. Checks:
#   1. The router answers on TCP port 80
#   2. The site answers with HTTP 200
#   3. Which backend servers answered (each page shows its own private IP)
#   4. All four servers answered and each got a fair share of the requests
#
# Usage:   ./verify-loadbalancer.sh <router-ip-or-name> [requests]
# Example: ./verify-loadbalancer.sh 203.0.113.10 80
#
# Each request opens a new connection, because iptables chooses a server per connection.
#
# Written by: Avraham Abel

if [ -z "$1" ]
then
 echo "Usage: $0 <router-ip-or-name> [requests]" >&2
 exit 2
fi

target="$1"
requests="${2:-80}"
pass=0
fail=0

# Function: check
# Prints [ OK ] or [FAIL] for a test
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

# Welcome splash screen
printf '#%.0s' {1..50}
printf "\n"
echo "  iptables Load Balancer - Verification"
echo "  Target:   ${target}"
echo "  Requests: ${requests}"
printf '#%.0s' {1..50}
printf "\n"

# 1. TCP connectivity
echo ""
echo "1. TCP connectivity on port 80"
# target may be "host" or "host:port"
host="${target%%:*}"
port=80
[[ "$target" == *:* ]] && port="${target##*:}"
timeout 5 bash -c "exec 3<>/dev/tcp/${host}/${port}" 2>/dev/null
check "TCP ${port} reachable on ${host}" $?

# 2. HTTP response
echo ""
echo "2. HTTP response"
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${target}/")
[ "$code" = "200" ]
check "HTTP GET returns 200 (got ${code})" $?

# 3. Send the requests (one new connection each) and keep the private IP found on each page
echo ""
echo "3. Sending ${requests} requests"
results=$(for ((i = 0; i < requests; i++))
do
 curl -s --max-time 5 "http://${target}/" | grep -oE '10\.3\.45\.[0-9]+' | head -n1
done)

declare -A counts
declare -A names=( [10.3.45.11]="www" [10.3.45.21]="www-slave1" [10.3.45.22]="www-slave2" [10.3.45.23]="www-slave3" )
for ip in 10.3.45.11 10.3.45.21 10.3.45.22 10.3.45.23
do
 count=$(grep -c -x "$ip" <<< "$results")
 printf "   %-12s %-12s %s responses\n" "${names[$ip]}" "$ip" "$count"
 counts[$ip]=$count
done

# 4. Each server should get about requests/4; allow a wide margin for random variation
echo ""
echo "4. Server coverage and fair share"
expected=$((requests / 4))
low=$((expected * 2 / 5))
high=$((expected * 8 / 5))
answered=0
fair=0
for ip in 10.3.45.11 10.3.45.21 10.3.45.22 10.3.45.23
do
 [ "${counts[$ip]}" -gt 0 ] && answered=$((answered + 1))
 { [ "${counts[$ip]}" -ge "$low" ] && [ "${counts[$ip]}" -le "$high" ]; } && fair=$((fair + 1))
done
[ "$answered" -eq 4 ]
check "All four servers answered" $?
[ "$fair" -eq 4 ]
check "Every server got a fair share (${low}-${high} of ${requests})" $?

echo ""
echo "Result: ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
