#!/bin/bash
# router-lb-rules.sh
# Purpose: Configure the router so HTTP (port 80) is load balanced across the four web
#          servers with iptables DNAT, and SSH is forwarded to each server (2211-2223)
#
# Usage: sudo ./router-lb-rules.sh            (apply the rules)
#        DRY_RUN=1 ./router-lb-rules.sh       (only print the iptables commands)
#
# Run it on the router. Re-running it is safe: old port 80 rules are removed first.
# It does not touch the MASQUERADE rule in POSTROUTING that the earlier lab already set up.
#
# Written by: Avraham Abel

# Welcome splash screen
echo "iptables load balancer setup"
printf '#%.0s' {1..50}
printf "\n"

# Servers (override with environment variables if your addresses differ)
WWW="${WWW:-10.3.45.11}"
SLAVE1="${SLAVE1:-10.3.45.21}"
SLAVE2="${SLAVE2:-10.3.45.22}"
SLAVE3="${SLAVE3:-10.3.45.23}"
SAVE_FILE="/etc/sysconfig/iptables"
DRY_RUN="${DRY_RUN:-0}"

# Checking user if they are in sudo/root or not (not needed for a dry run)
if [ "$DRY_RUN" != "1" ] && [ "$EUID" -ne 0 ]
then
 echo "Error! You must run this script with root privileges. Please use sudo!" >&2
 exit 1
fi

# Function: run
# Runs a command, or only prints it when DRY_RUN=1
run () {
 if [ "$DRY_RUN" = "1" ]
 then
  echo "[dry-run] $*"
 else
  "$@"
 fi
}

# Back up the current rules once, before the first change
if [ "$DRY_RUN" != "1" ] && [ -f "$SAVE_FILE" ] && [ ! -f /root/iptables-before-lb ]
then
 cp "$SAVE_FILE" /root/iptables-before-lb
 echo "Backup saved: /root/iptables-before-lb"
fi

# Remove every existing port 80 DNAT rule from PREROUTING (turns "-A" lines into "-D")
echo "Removing old port 80 rules"
while read -r rule
do
 # shellcheck disable=SC2086
 run iptables -t nat ${rule/-A/-D}
done < <(iptables -t nat -S PREROUTING 2>/dev/null | grep -- "--dport 80 ")

# Load balancing rules. Each rule only sees what the rules above it did not take:
#   1st: 1/4 of all traffic -> www
#   2nd: 1/3 of the remaining 3/4 = 1/4 of all traffic -> slave1
#   3rd: 1/2 of the remaining 1/2 = 1/4 of all traffic -> slave2
#   4th: everything left (1/4) -> slave3
echo "Adding load balancing rules"
run iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.25 -j DNAT --to-destination "${WWW}:80"
run iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.33333 -j DNAT --to-destination "${SLAVE1}:80"
run iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.5 -j DNAT --to-destination "${SLAVE2}:80"
run iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -j DNAT --to-destination "${SLAVE3}:80"

# SSH port forwarding: router port -> server port 22 (added only if it is not there yet)
echo "Adding SSH port forwarding"
for entry in "2211:${WWW}" "2221:${SLAVE1}" "2222:${SLAVE2}" "2223:${SLAVE3}"
do
 port="${entry%%:*}"
 ip="${entry#*:}"
 if ! iptables -t nat -C PREROUTING -p tcp --dport "$port" -j DNAT --to-destination "${ip}:22" 2>/dev/null
 then
  run iptables -t nat -A PREROUTING -p tcp --dport "$port" -j DNAT --to-destination "${ip}:22"
 fi
 if ! iptables -C FORWARD -p tcp -d "$ip" --dport 22 -j ACCEPT 2>/dev/null
 then
  run iptables -A FORWARD -p tcp -d "$ip" --dport 22 -j ACCEPT
 fi
done

# Save the rules so they survive a reboot
if [ "$DRY_RUN" != "1" ]
then
 iptables-save > "$SAVE_FILE"
 echo "Rules saved to $SAVE_FILE"
fi

echo "Done. Check with: sudo iptables -t nat -L PREROUTING -n -v --line-numbers"
