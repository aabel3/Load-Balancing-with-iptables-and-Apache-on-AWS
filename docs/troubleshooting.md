# Troubleshooting

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Website does not load at the router's public IP | Router security group has no port 80 rule, or the DNAT rules are missing | Allow HTTP in `<prefix>-router-sg` and check `sudo iptables -t nat -L PREROUTING -n -v` |
| SSH on port 2221, 2222 or 2223 times out | The port is not open in the router security group, or the iptables rule or FORWARD rule is missing | Add the inbound rule for your IP and re-check both iptables rules |
| Slave cannot SSH to `www` | Security group blocks 22 inside the subnet, or the public key is not in `authorized_keys` on `www` | Allow 22 and ICMP from `10.3.45.0/24`; paste the key as a new line on `www` |
| `Permission denied (publickey)` | Wrong key file, or wrong permissions | Use `-i ~/.ssh/id_rsa_wwwsync`; `chmod 700 ~/.ssh` and `chmod 600 ~/.ssh/authorized_keys` |
| `dnf install cronie` hangs | The private servers have no internet access | Attach a temporary Elastic IP, install, then release it |
| `crontab -e` works but nothing syncs | `crond` is not running, or the key path in the cron line is wrong | `sudo systemctl enable --now crond`; use full paths in cron lines |
| New file does not reach the other slaves | Slaves sync only with `www`, once every 5 minutes | Wait up to two cycles (about 10 minutes) |
| Deleted files come back | rsync runs without `--delete` | Delete the file on every server, or accept it as a known limit |
| Page never changes server | The browser reuses one connection | Wait a few seconds, refresh, or press `Ctrl+F5`; use `loadTest.py` for a real test |
| One server gets far more or fewer requests | Rules in the wrong order, or an old rule still above them | List with `--line-numbers`, delete old port 80 rules, re-add in order 0.25, 0.33333, 0.5, none |
| Only `www` and `www-slave1` ever answer | The old two-server rules are still above the new ones, and the unconditional rule to `www-slave1` takes everything left | List with `--line-numbers`, delete every old port 80 rule, then add the four new ones (or run `scripts/router-lb-rules.sh`) |
| About a quarter of requests fail | One server is down, and iptables has no health check | Start the server, or remove its rule and rebalance the probabilities |
| Rules are gone after a reboot | They were not saved | `sudo iptables-save \| sudo tee /etc/sysconfig/iptables` |
| Launched slave has the wrong IP | The primary private IP was not set at launch | Terminate it and launch again with the IP in the network settings |
| Load test shows `Unknown responses` | The page does not show the server's private IP | The page must print the address of the server that answers it. Use a dynamic page (for example PHP showing `$_SERVER["SERVER_ADDR"]`), because a fixed file is copied to every server by rsync and would show the same IP everywhere |
