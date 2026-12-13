# Verification

Run these checks after the build is complete. The scripted versions are [`scripts/verify-router.sh`](../scripts/verify-router.sh) (on the router) and [`scripts/verify-loadbalancer.sh`](../scripts/verify-loadbalancer.sh) (from a client).

## Checklist

| # | Check | How | Expected |
|---|-------|-----|----------|
| 1 | Instances and names | Console → EC2 → Instances | `router`, `www`, `www-slave1`, `www-slave2`, `www-slave3` running with the private IPs in [topology.md](topology.md) |
| 2 | AMIs | EC2 → AMIs | `<prefix>-www-ami` and `<prefix>-slave1-ami` are **Available** |
| 3 | Volumes | EC2 → Volumes | `www-data-slave1`, `-slave2`, `-slave3` exist |
| 4 | SSH keys | From a slave: `ssh -i ~/.ssh/id_rsa_wwwsync <user>@10.3.45.11` | logs in with no password |
| 5 | rsync | Create a file on `www`, wait 5 minutes | the file appears on every slave |
| 6 | Cron | `crontab -l` on a slave | two `*/5` rsync lines |
| 7 | iptables rules | `sudo iptables -t nat -L PREROUTING -n -v` on the router | four port 80 rules (0.25, 0.33333, 0.5, none) |
| 8 | Traffic split | refresh the browser or run the load test | all four servers answer, about 25% each |

## Test 1: Router rules

On the router:

```
sudo ./verify-router.sh

##################################################
  iptables Load Balancer - Router Check
##################################################

1. Port 80 load balancing rules
[ OK ]   Four port 80 DNAT rules (found 4)
[ OK ]   10.3.45.11 gets probability 0.25
[ OK ]   10.3.45.21 gets probability 0.33333
[ OK ]   10.3.45.22 gets probability 0.5
[ OK ]   10.3.45.23 takes the remaining traffic (no probability)

2. SSH port forwarding
[ OK ]   Port 2211 forwards to 10.3.45.11:22
[ OK ]   Port 2221 forwards to 10.3.45.21:22
[ OK ]   Port 2222 forwards to 10.3.45.22:22
[ OK ]   Port 2223 forwards to 10.3.45.23:22

3. Return traffic
[ OK ]   POSTROUTING masquerades the traffic

4. Saved rules
[ OK ]   Port 80 rules are saved in /etc/sysconfig/iptables

Result: 11 passed, 0 failed
```

## Test 2: Browser and logs

1. Open `http://<router-ip>/` and refresh the same tab. The private IP on the page changes between the four servers.
2. If one server seems to be stuck, the browser is reusing one connection. Wait a few seconds, or press `Ctrl+F5`. iptables picks a server per connection, not per request.
3. Run `sudo tail -f /var/log/httpd/access_log` on all four servers while refreshing. Requests appear on all four.

## Test 3: Scripted client check

From any computer that can reach the router:

```
./verify-loadbalancer.sh <router-ip> 80

##################################################
  iptables Load Balancer - Verification
  Target:   <router-ip>
  Requests: 80
##################################################

1. TCP connectivity on port 80
[ OK ]   TCP 80 reachable on <router-ip>

2. HTTP response
[ OK ]   HTTP GET returns 200 (got 200)

3. Sending 80 requests
   www          10.3.45.11   21 responses
   www-slave1   10.3.45.21   19 responses
   www-slave2   10.3.45.22   18 responses
   www-slave3   10.3.45.23   22 responses

4. Server coverage and fair share
[ OK ]   All four servers answered
[ OK ]   Every server got a fair share (8-32 of 80)

Result: 4 passed, 0 failed
```

The accepted range is wide on purpose, because the split is random.

## Test 4: Load test

```
./loadTest.py <router-ip> 60

Hits on www: 14
Hits on www-slave1: 16
Hits on www-slave2: 15
Hits on www-slave3: 15
Unknown responses: 0, failed requests: 0
Time: 12.4 s
```

## Evidence

The finished lab is documented with the nine screenshots in [../screenshots](../screenshots), listed in the README.

## What to show when you present it

- Who you are, and the lab account signed in
- The instances with their names and private IPs, the AMIs and the data volumes
- The security groups with the port numbers visible
- `iptables -L -n -t nat` on the router
- A terminal logged in to a server by SSH key with no password, and the rsync tests
- `crontab -l` on a slave
- The browser (or four log windows) showing requests on every server
- The load test output
