# Network Topology

Reference tables for every resource in the project. The diagram is in [images/topology.svg](images/topology.svg).

## Resource Hierarchy

```
AWS Region
└── <prefix>-vpc
    └── <prefix>-subnet  10.3.45.0/25
        ├── router        10.3.45.10  (+ public Elastic IP)  iptables load balancer
        ├── www           10.3.45.11  Apache, main web server
        ├── www-slave1    10.3.45.21  Apache, from AMI of www
        ├── www-slave2    10.3.45.22  Apache, from AMI of www-slave1
        └── www-slave3    10.3.45.23  Apache, from AMI of www-slave1
```

Only the router has a public address. Clients reach the web servers through the router, which forwards port 80 (load balanced) and four SSH ports.

## Naming

| Resource | Name |
|---|---|
| VPC and subnet | `<prefix>-vpc`, `<prefix>-subnet` |
| Instances | `router`, `www`, `www-slave1`, `www-slave2`, `www-slave3` |
| Security groups | `<prefix>-router-sg`, `<prefix>-web-sg` |
| AMIs | `<prefix>-www-ami`, `<prefix>-slave1-ami` |
| Data volumes | `www-data-slave1`, `www-data-slave2`, `www-data-slave3` |
| Elastic IP | `router_public_ip` |
| Key pair | one key pair for every instance |

## Addressing

| Host | Private IP | Public access |
|---|---|---|
| router | `10.3.45.10` | Elastic IP |
| www | `10.3.45.11` | none (SSH via router port 2211) |
| www-slave1 | `10.3.45.21` | none (SSH via router port 2221) |
| www-slave2 | `10.3.45.22` | none (SSH via router port 2222) |
| www-slave3 | `10.3.45.23` | none (SSH via router port 2223) |

## Instances

| Instance | Source | Volumes |
|---|---|---|
| `www` | built in an earlier lab | root + web content volume |
| `www-slave1` | AMI `<prefix>-www-ami` | root + `www-data-slave1` |
| `www-slave2` | AMI `<prefix>-slave1-ami` | root + `www-data-slave2` |
| `www-slave3` | AMI `<prefix>-slave1-ami` | root + `www-data-slave3` |

## Security Groups

| Group | Port | Source | Purpose |
|---|---|---|---|
| `<prefix>-router-sg` | 80 | any | website |
| `<prefix>-router-sg` | 22, 2211, 2221, 2222, 2223 | your public IP | SSH to the router and through it |
| `<prefix>-web-sg` | 80 | as `www` already allows | website |
| `<prefix>-web-sg` | 22 and all ICMP (IPv4) | `10.3.45.0/24` | SSH, ping and rsync between servers |

## Load Balancing Rules (router, `nat` table, `PREROUTING`)

| Order | Match | Probability | Destination | Share of all traffic |
|---|---|---|---|---|
| 1 | TCP 80 | 0.25 | `10.3.45.11:80` | 1/4 |
| 2 | TCP 80 | 0.33333 | `10.3.45.21:80` | 1/3 of the remaining 3/4 = 1/4 |
| 3 | TCP 80 | 0.5 | `10.3.45.22:80` | 1/2 of the remaining 1/2 = 1/4 |
| 4 | TCP 80 | none | `10.3.45.23:80` | all that is left = 1/4 |

| Router port | Forwards to |
|---|---|
| 2211 | `10.3.45.11:22` |
| 2221 | `10.3.45.21:22` |
| 2222 | `10.3.45.22:22` |
| 2223 | `10.3.45.23:22` |

| Chain | Rule | Purpose |
|---|---|---|
| `POSTROUTING` | `MASQUERADE` | the web servers reply to the router, which undoes the NAT |

## Sync

| Setting | Value |
|---|---|
| Direction | each slave pulls from `www`, then pushes to `www` |
| Tool | `rsync -au` over SSH with the key `~/.ssh/id_rsa_wwwsync` |
| Schedule | cron, every 5 minutes, on the slaves |
| Folder | `/var/www/html` (the `nextcloud` folder is excluded) |

## Why iptables, and what else could be used

- **Simple and free.** The router already forwards port 80, so a few `statistic` rules turn it into a load balancer with no extra service.
- **Random, not smart.** There is no health check, no session stickiness and no request awareness.
- **Other options.** An AWS **Application Load Balancer** adds health checks, HTTPS and sticky sessions. **HAProxy** or **Nginx** on the router add the same features on one instance. Use one of them for anything real.
