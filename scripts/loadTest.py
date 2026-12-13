#!/usr/bin/env python3
# loadTest.py
# Purpose: Send requests to the load balancer and count which backend server answered each one.
#          Each Apache server shows its own private IP on the web page, so the script
#          finds that address in the HTML and counts it.
#
# Usage: ./loadTest.py <router-public-ip> [number-of-requests]
# Example: ./loadTest.py 203.0.113.10 60
#
# Written by: Avraham Abel

import re
import sys
import time
import urllib.request

# Backend servers and the private IP each one shows on its page
SERVERS = {
    "www": "10.3.45.11",
    "www-slave1": "10.3.45.21",
    "www-slave2": "10.3.45.22",
    "www-slave3": "10.3.45.23",
}

if len(sys.argv) < 2:
    print("Usage: loadTest.py <router-public-ip> [number-of-requests]", file=sys.stderr)
    sys.exit(2)

url = "http://" + sys.argv[1] + "/"
total = int(sys.argv[2]) if len(sys.argv) > 2 else 60

hits = {name: 0 for name in SERVERS}
unknown = 0
failed = 0
start = time.time()

for _ in range(total):
    try:
        # A new connection for every request, so iptables picks a server each time
        with urllib.request.urlopen(url, timeout=5) as page:
            body = page.read().decode("utf-8", errors="replace")
    except OSError:
        failed += 1
        continue

    found = re.search(r"10\.3\.45\.\d+", body)
    for name, ip in SERVERS.items():
        if found and found.group(0) == ip:
            hits[name] += 1
            break
    else:
        unknown += 1

for name in SERVERS:
    print("Hits on " + name + ": " + str(hits[name]))
print("Unknown responses: " + str(unknown) + ", failed requests: " + str(failed))
print("Time: " + format(time.time() - start, ".1f") + " s")

# Exit 1 if a server got no hits or any request failed (handy for scripts)
sys.exit(0 if failed == 0 and all(hits.values()) else 1)
