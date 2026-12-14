# Load Balancing with iptables and Apache on Amazon Web Services (AWS)

A hands-on **Amazon Web Services (AWS)** project that spreads website traffic across four **Apache** web servers with nothing but **iptables**. A router instance with a public Elastic IP uses **DNAT** rules with the **statistic** module to send each new connection to one of four servers (`www` and three slaves cloned from **AMIs**). **rsync over SSH**, scheduled by **cron**, keeps the web content identical on every server, and a **Python** load test proves the split.

![Platform](https://img.shields.io/badge/Platform-Amazon%20Web%20Services-FF9900)
![Compute](https://img.shields.io/badge/Compute-EC2%20and%20Amazon%20Linux%202023-232F3E)
![Networking](https://img.shields.io/badge/Networking-iptables%20DNAT%20Load%20Balancer-2E7D32)

**Last updated:** December 13, 2026

---

## 📚 Project Objectives

- Create AMIs from an existing server and launch new servers from them
- Use SSH keys, rsync and cron to keep data on several servers in sync
- Use iptables as an Apache load balancer by sending each connection to a random server
- Split traffic first between two servers (50/50), then between four (25% each)
- Forward SSH through the router so every private server can be reached
- Prove the split with server logs and a load test script

---

## 🗺️ Network Topology

[![Network topology](docs/images/topology.svg)](docs/images/topology.svg)

---

## 📂 Repository Layout

```
Load-Balancing-with-iptables-and-Apache-on-AWS/
├── README.md
├── .gitignore
├── configs/
│   ├── crontab.example              # rsync cron lines for the slaves
│   └── iptables-nat.example         # the router's NAT table when finished
├── demo/
│   └── demo-script.md               # what to show in the recording; place the video here
├── docs/
│   ├── images/topology.svg
│   ├── topology.md                  # instances, addressing, security groups, iptables rules
│   ├── setup.md                     # full console walkthrough (Parts 1-8)
│   ├── verification.md              # tests and final checklist
│   └── troubleshooting.md
├── screenshots/                     # 9 redacted screenshots of the finished lab
└── scripts/
    ├── router-lb-rules.sh           # load balancing + SSH forwarding rules (run on the router)
    ├── sync-www.sh                  # rsync pull/push with locking (run from cron on the slaves)
    ├── loadTest.py                  # counts which server answered each request
    ├── verify-router.sh             # router-side check of the iptables rules
    └── verify-loadbalancer.sh       # client-side check of the traffic split
```

---

## 🧰 Requirements

- An AWS account (or lab account) with permission to create EC2 instances, AMIs, Elastic IPs and security groups
- A VPC with one subnet (the docs use `10.3.45.0/25`) and a working `www` Apache server from an earlier lab, reachable through the router
- A `router` instance with a public Elastic IP and iptables
- Amazon Linux 2023 (the commands use `dnf`, `httpd` and `/etc/sysconfig/iptables`)
- An EC2 key pair and an SSH client on your computer
- Python 3 and `curl` on the computer used for the tests

---

## ⚙️ Setup

The full click-by-click walkthrough is in [docs/setup.md](docs/setup.md). The build order is:

1. **Starting point:** check the VPC, the router (`10.3.45.10` with an Elastic IP), `www` (`10.3.45.11`) and the security groups.
2. **AMI and first slave:** create an AMI of `www` and launch `www-slave1` (`10.3.45.21`) with a second data volume.
3. **SSH and keys:** forward router port `2221` to the slave, then create a passwordless sync key and add it to `www`.
4. **rsync and cron:** test rsync both ways, install `cronie`, and schedule the sync every 5 minutes.
5. **Two-server split:** replace the router's port 80 rule with two rules, 50% to `www` and the rest to `www-slave1`.
6. **More slaves:** create an AMI of `www-slave1`, launch `www-slave2` and `www-slave3`, and switch to the four-way split:

   ```
   sudo ./router-lb-rules.sh
   ```

7. **Load test:** run `loadTest.py` against the router.
8. **Test:** refresh the site, watch the logs, and run the verification scripts.

---

## 🖥️ Configuration

Key settings (the complete tables are in [docs/topology.md](docs/topology.md)):

| Host | Private IP | Role | SSH from outside |
|---|---|---|---|
| `router` | `10.3.45.10` + Elastic IP | iptables load balancer | port 22 |
| `www` | `10.3.45.11` | Apache, main server | router port 2211 |
| `www-slave1` | `10.3.45.21` | Apache, from AMI of `www` | router port 2221 |
| `www-slave2` | `10.3.45.22` | Apache, from AMI of `www-slave1` | router port 2222 |
| `www-slave3` | `10.3.45.23` | Apache, from AMI of `www-slave1` | router port 2223 |

| Item | Value |
|---|---|
| Load balancing | `PREROUTING` DNAT rules on TCP 80 with probabilities 0.25, 0.33333, 0.5 and none |
| Sync | `rsync -au` over SSH with key `~/.ssh/id_rsa_wwwsync`, cron every 5 minutes |
| Sync folder | `/var/www/html` (the `nextcloud` folder is excluded) |
| Rules file | `/etc/sysconfig/iptables` (backup in `/root/iptables-before-lb`) |

---

## ✅ Usage & Verification

**In a browser:** open `http://<router-ip>/` and refresh the same tab. The private IP shown on the page changes between the four servers.

Or run the scripted checks:

```
sudo ./verify-router.sh
Result: 11 passed, 0 failed
```

```
./verify-loadbalancer.sh <router-ip> 80
Result: 4 passed, 0 failed
```

```
./loadTest.py <router-ip> 60
Hits on www: 14
Hits on www-slave1: 16
Hits on www-slave2: 15
Hits on www-slave3: 15
```

Each server should receive about a quarter of the requests (15 of 60, give or take a few). The full checklist is in [docs/verification.md](docs/verification.md).

---

## 🖼️ Screenshots

| # | Screenshot | File |
|---|---|---|
| 1 | AMIs created from `www` and from `www-slave1` | [01-amis.png](screenshots/01-amis.png) |
| 2 | EBS volumes: root volumes and the data volume of each slave | [02-ebs-volumes.png](screenshots/02-ebs-volumes.png) |
| 3 | Router security group with the SSH, 2211, 2221 (`www-slave1`) and HTTP rules | [03-router-security-group.png](screenshots/03-router-security-group.png) |
| 4 | The router's NAT table: SSH forwards, port 80 DNAT rules and `MASQUERADE` | [04-iptables-rules.png](screenshots/04-iptables-rules.png) |
| 5 | Three terminals logged in to the servers by SSH through the router | [05-ssh-keys.png](screenshots/05-ssh-keys.png) |
| 6 | Web folder contents and the rsync test between the servers | [06-rsync-files.png](screenshots/06-rsync-files.png) |
| 7 | `crontab -l` with the two `*/5` rsync lines | [07-crontab.png](screenshots/07-crontab.png) |
| 8 | The website in the browser and the hit counts from a test run | [08-browser.png](screenshots/08-browser.png) |
| 9 | Load test script and its output | [09-load-test.png](screenshots/09-load-test.png) |

Account IDs, public IP addresses, key paths and course details are blanked out.

---

## 🔍 How It Works

1. **Load balancing** – rules in the `PREROUTING` chain of the `nat` table are checked from top to bottom. Each rule only sees what the rules above it did not take: 1/4 of all traffic goes to `www`, then 1/3 of the remaining 3/4 goes to `www-slave1`, then 1/2 of the remaining half goes to `www-slave2`, and the last rule takes the rest. Every server ends up with 1/4.
2. **Per connection** – the random choice is made once per TCP connection, so a browser that keeps its connection open stays on one server for several requests. Many separate connections average out to an even split.
3. **Sync** – every 5 minutes each slave pulls newer files from `www`, then pushes its own newer files to `www`. `-u` never overwrites a newer file. Slaves do not talk to each other, so a change made on one slave reaches the others through `www`, which can take up to two cycles (about 10 minutes).
4. **Cloning** – `www-slave2` and `www-slave3` come from an AMI of `www-slave1`, so they already have the sync key and the cron job, and `www` already trusts them.
5. **Return traffic** – the router also has a `MASQUERADE` rule in the `POSTROUTING` chain, so the web servers see the router as the client and send their answers back through it, where the NAT is undone.
6. **SSH forwarding** – router ports 2211, 2221, 2222 and 2223 are forwarded to port 22 of each private server, so the servers need no public address.
7. **No health check** – iptables keeps sending traffic to a server that is down, so about a quarter of the requests fail until it is back or its rule is removed.
8. **Known limits** – deleted files are not synced (no `--delete`), the sync is slow, and applications that use cookies or sessions, such as Nextcloud, do not work with this kind of balancing. For real workloads use an AWS Application Load Balancer, HAProxy or Nginx.

---

## 💰 Cost & Cleanup

- Five EC2 instances, their EBS volumes, AMI snapshots and any Elastic IP bill while they exist. Stop the instances between sessions.
- An Elastic IP that is not attached to a running instance also bills, so release the temporary ones used to install `cronie`.
- Review and finish your recording first. Then terminate the instances, deregister both AMIs and delete their snapshots, delete leftover EBS volumes, and release every Elastic IP.

---

## 🔐 Security Notes

This is a lab build. A few settings are deliberate shortcuts and should not be copied into production:

- The web servers serve plain HTTP on port 80. In production, use HTTPS with a certificate.
- Router ports 2211 to 2223 expose SSH for every server. Restrict their source to your own public IP in the router's security group.
- All slaves share one private sync key, so a compromised slave can log in to `www`. In production, give each server its own key and limit what it may do.
- iptables here has no health check, no rate limiting and no logging.
- Never commit `.pem` keys, the `id_rsa_wwwsync` key or account identifiers. The `.gitignore` excludes `*.pem` and `id_rsa*`.

---

## 📖 References

- `man iptables-extensions` (the `statistic` module and `DNAT` target), `man rsync` and `man crontab` on the servers
- [Amazon EC2 documentation: Amazon Machine Images (AMIs)](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/AMIs.html)
- [Simple iptables load balancing (Yann Klis)](https://www.ykl.io/articles/2013-12-simple-iptables-load-balancing/)
