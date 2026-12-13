# Setup Guide

Full AWS Console walkthrough, in build order. Replace `<prefix>` with your name or user id, `<user>` with your Linux user, `<key>.pem` with your EC2 key file and `<router-ip>` with the router's public Elastic IP. Use only your lab AWS account and give every resource your prefix. Console labels change from time to time, so match on the setting names.

| Part | Topic |
|---|---|
| 1 | [Starting point: network, router and www](#part-1-starting-point-network-router-and-www) |
| 2 | [AMI and the first slave](#part-2-ami-and-the-first-slave) |
| 3 | [SSH access and passwordless keys](#part-3-ssh-access-and-passwordless-keys) |
| 4 | [rsync and cron](#part-4-rsync-and-cron) |
| 5 | [Load balancing with two servers](#part-5-load-balancing-with-two-servers) |
| 6 | [Two more slaves and the four-way split](#part-6-two-more-slaves-and-the-four-way-split) |
| 7 | [Load test](#part-7-load-test) |
| 8 | [Testing](#part-8-testing) |

Steps that have a script show it as an optional alternative to typing the commands.

---

## Part 1: Starting point: network, router and www

This project starts from a working web server, built in an earlier lab. Check that you have:

| Item | Value |
|---|---|
| VPC and subnet | `<prefix>-vpc` with `<prefix>-subnet` `10.3.45.0/25` in one availability zone |
| Router | instance `router`, private IP `10.3.45.10`, public Elastic IP, iptables installed |
| Web server | instance `www`, private IP `10.3.45.11`, Apache (`httpd`) running, a second EBS volume for the web content |
| Router security group | `<prefix>-router-sg`: SSH (22) from your IP, HTTP (80) from anywhere |
| Web server security group | `<prefix>-web-sg`: the inbound rules `www` already uses |
| Port 80 on the router | one DNAT rule forwarding port 80 to `10.3.45.11:80` |
| Return traffic | a `MASQUERADE` rule in the router's `POSTROUTING` chain, so answers come back through the router |
| SSH to www | router port `2211` forwarded to `10.3.45.11:22` |

Open `http://<router-ip>/` in a browser. It must show the `www` page, and the page must print the private IP of the server that answers it (`10.3.45.11`), because the load test reads it later. Because rsync copies the web content to every server, the page has to generate the address dynamically (for example with PHP) instead of containing it as fixed text.

> The first four addresses of an AWS subnet are reserved, so the first usable address is `10.3.45.4`.

---

## Part 2: AMI and the First Slave

1. In **EC2 → Instances**, select `www`, then **Actions → Image and templates → Create image**. Name it `<prefix>-www-ami` and wait until it is **Available** under **Images → AMIs**. The image holds the operating system, the Apache configuration and the installed packages.
2. Select the AMI and choose **Launch instance from AMI**:

| Setting | Value |
|---|---|
| Name | `www-slave1` |
| Instance type | same as `www` |
| Key pair | the same key pair as `www` |
| VPC / subnet | `<prefix>-vpc` / `<prefix>-subnet` |
| Primary private IP | `10.3.45.21` |
| Auto-assign public IP | Disable |
| Security group | `<prefix>-web-sg` |
| Storage | root volume and a second data volume |

3. After it starts, open **Volumes** and rename the second volume to `www-data-slave1`.

> Keep the host name as it is on the AMI. The slaves are meant to look like `www`.

---

## Part 3: SSH Access and Passwordless Keys

The slave has no public IP, so SSH goes through the router.

1. **Forward a router port to the slave.** On the router:

```
sudo iptables -t nat -A PREROUTING -p tcp --dport 2221 -j DNAT --to-destination 10.3.45.21:22
sudo iptables -A FORWARD -p tcp -d 10.3.45.21 --dport 22 -j ACCEPT
sudo iptables-save | sudo tee /etc/sysconfig/iptables
```

2. In the **router** security group add an inbound rule for TCP port `2221` from your own IP.
3. Test from your computer:

```
ssh -i <key>.pem <user>@<router-ip> -p 2221
ip addr show | grep "inet 10"
```

The address shown must be `10.3.45.21`.

4. **Let the servers talk to each other.** In the web server security group allow SSH (22) and ICMP (all ICMP, IPv4) from the subnet range `10.3.45.0/24`.
5. **Create the sync key on `www-slave1`:**

```
ssh-keygen -t rsa -f ~/.ssh/id_rsa_wwwsync -N ""
cat ~/.ssh/id_rsa_wwwsync.pub
```

6. On `www`, open `~/.ssh/authorized_keys` and paste the public key as a **new line** at the end.
7. Test from the slave. It must log in without asking for a password:

```
ssh -i ~/.ssh/id_rsa_wwwsync <user>@10.3.45.11
```

---

## Part 4: rsync and cron

1. **Test rsync from www to the slave.** On `www` create a test file in `/var/www/html`, then on the slave pull it (`-a` archive, `-u` skip files that are newer at the destination):

```
rsync -e "ssh -i ~/.ssh/id_rsa_wwwsync" -au --exclude="nextcloud" <user>@10.3.45.11:/var/www/html/* /var/www/html/
```

2. **Test rsync from the slave to www.** Create a test file on the slave and push it:

```
rsync -e "ssh -i ~/.ssh/id_rsa_wwwsync" -au --exclude="nextcloud" /var/www/html/* <user>@10.3.45.11:/var/www/html/
```

3. **Install cron.** The servers have no internet access. Attach a temporary Elastic IP to the instance, connect to it directly and run:

```
sudo dnf install -y cronie
sudo systemctl enable --now crond
```

Then detach and release the Elastic IP. Do this on `www-slave1` and on `www`. Check with `systemctl status crond`.

4. **Schedule the sync on `www-slave1`** with `crontab -e`, using the two lines in [configs/crontab.example](../configs/crontab.example), and check them with `crontab -l`. `*/5 * * * *` means every 5 minutes.

Optional alternative: [scripts/sync-www.sh](../scripts/sync-www.sh) does the same two rsync commands with a lock (so two runs never overlap) and a log file. Cron then needs one line: `*/5 * * * * /home/<user>/sync-www.sh`.

5. Create a file on `www`, wait more than 5 minutes and confirm it appears on the slave.

---

## Part 5: Load Balancing with Two Servers

On the router:

1. Back up the rules:

```
sudo cp /etc/sysconfig/iptables /root/iptables-before-lb
```

2. Find the current port 80 rule (it sends all traffic to `www`):

```
sudo iptables -t nat -L PREROUTING -n --line-numbers
```

3. Delete it, replacing `<n>` with its line number, and add a 50/50 split:

```
sudo iptables -t nat -D PREROUTING <n>
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.5 -j DNAT --to-destination 10.3.45.11:80
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -j DNAT --to-destination 10.3.45.21:80
sudo iptables-save | sudo tee /etc/sysconfig/iptables
```

The first rule takes half of the connections at random. The second rule takes everything the first one left.

4. Open `http://<router-ip>/` and refresh. After a few requests the page switches between `10.3.45.11` and `10.3.45.21`. You can also run `sudo tail -f /var/log/httpd/access_log` on both servers.

---

## Part 6: Two More Slaves and the Four-Way Split

1. **Create an AMI of `www-slave1`** called `<prefix>-slave1-ami`. Use the slave, not `www`, because it already has the sync key, the rsync test files and the cron job.
2. **Launch `www-slave2` and `www-slave3`** from it with the same settings as `www-slave1`, except:

| Instance | Private IP | Data volume name |
|---|---|---|
| `www-slave2` | `10.3.45.22` | `www-data-slave2` |
| `www-slave3` | `10.3.45.23` | `www-data-slave3` |

3. **Forward SSH to them** and open the ports in the router security group:

```
sudo iptables -t nat -A PREROUTING -p tcp --dport 2222 -j DNAT --to-destination 10.3.45.22:22
sudo iptables -A FORWARD -p tcp -d 10.3.45.22 --dport 22 -j ACCEPT
sudo iptables -t nat -A PREROUTING -p tcp --dport 2223 -j DNAT --to-destination 10.3.45.23:22
sudo iptables -A FORWARD -p tcp -d 10.3.45.23 --dport 22 -j ACCEPT
```

4. **Replace the two port 80 rules with four.** List them with `sudo iptables -t nat -L PREROUTING -n --line-numbers` and delete **both** old port 80 rules from Part 5, the higher line number first. If the old unconditional rule to `10.3.45.21` stays above the new ones, it takes all the remaining traffic and `www-slave2` and `www-slave3` never get a request. Then add:

```
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.25 -j DNAT --to-destination 10.3.45.11:80
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.33333 -j DNAT --to-destination 10.3.45.21:80
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -m statistic --mode random --probability 0.5 -j DNAT --to-destination 10.3.45.22:80
sudo iptables -t nat -A PREROUTING -p tcp -m tcp --dport 80 -j DNAT --to-destination 10.3.45.23:80
sudo iptables-save | sudo tee /etc/sysconfig/iptables
```

Optional alternative: [scripts/router-lb-rules.sh](../scripts/router-lb-rules.sh) does steps 3 and 4 and the SSH forwards for `www`. Preview it with `DRY_RUN=1 ./router-lb-rules.sh` first. It is safe to run again.

5. Watch the logs on all four servers (four SSH sessions to ports 2211, 2221, 2222 and 2223, each running `sudo tail -f /var/log/httpd/access_log`) and refresh the page. Requests should appear on every server.

---

## Part 7: Load Test

[scripts/loadTest.py](../scripts/loadTest.py) sends requests to the router and counts which server answered each one:

```
./loadTest.py <router-ip> 60
```

Expected: about 15 hits on each server (give or take 3 to 5, because the choice is random).

---

## Part 8: Testing

1. Open `http://<router-ip>/` in one browser tab and refresh. You should see all four private IPs over time.
2. Run the router check on the router and the scripted check from your computer:

```
sudo ./verify-router.sh
./verify-loadbalancer.sh <router-ip> 80
```

3. Optional failure test: stop `www-slave3`, refresh about 20 times, and note that roughly a quarter of the requests fail, because iptables does not check server health. Start it again afterwards.

Then complete the checklist in [verification.md](verification.md).
