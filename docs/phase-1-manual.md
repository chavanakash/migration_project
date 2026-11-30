# Phase 1, part A: build the legacy servers by hand

Do this **before** running Ansible. Typing every command yourself is where the
Linux fundamentals come from. Afterwards, compare your notes with
`ansible/roles/*`: every command here has an equivalent task there.

```bash
make vms                                   # creates the VMs, prints their IPs
ssh -i legacy/.ssh/id_ed25519 ubuntu@<db-vm-ip>
```

## db-vm
```bash
sudo apt update && sudo apt install -y postgresql
ls /etc/postgresql/                        # which major version?
sudo -u postgres psql -c "CREATE ROLE urlshort LOGIN PASSWORD 'urlshort-lab-password'"
sudo -u postgres createdb -O urlshort urlshort

# Listen on the network, not just localhost
echo "listen_addresses = '*'" | sudo tee /etc/postgresql/16/main/conf.d/lab.conf
# Allow the app VM's subnet
echo "host urlshort all 192.168.64.0/24 scram-sha-256" | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
sudo systemctl restart postgresql
sudo ss -tlnp | grep 5432                  # is it listening on 0.0.0.0 now?
```
**Questions to answer:** Why did `listen_addresses` need a restart, while `pg_hba.conf` only needs a reload? What does `scram-sha-256` protect against?

## app-vm
```bash
sudo apt update && sudo apt install -y python3-venv nginx
sudo useradd --system --home /opt/urlshort --shell /usr/sbin/nologin urlshort
sudo mkdir -p /opt/urlshort && sudo chown urlshort: /opt/urlshort
# copy the code from your Mac:
#   multipass transfer --recursive app/src app/requirements.txt app-vm:/tmp/
sudo cp -r /tmp/src /tmp/requirements.txt /opt/urlshort/ && sudo chown -R urlshort: /opt/urlshort
sudo -u urlshort python3 -m venv /opt/urlshort/venv
sudo -u urlshort /opt/urlshort/venv/bin/pip install -r /opt/urlshort/requirements.txt

# Try it in the foreground first
sudo -u urlshort env DB_HOST=<db-vm-ip> DB_PASSWORD=urlshort-lab-password \
  /opt/urlshort/venv/bin/gunicorn --chdir /opt/urlshort/src -b 127.0.0.1:8000 app:app
curl localhost:8000/readyz                 # from a second SSH session
```
Then write a systemd unit and an nginx site yourself before looking at
`ansible/roles/app/templates/urlshort.service.j2` and
`ansible/roles/nginx/templates/urlshort.conf.j2`.

```bash
sudo systemctl daemon-reload && sudo systemctl enable --now urlshort
journalctl -u urlshort -f
sudo nginx -t && sudo systemctl reload nginx
curl http://<app-vm-ip>/                   # from your Mac
```

**Questions to answer:** What happens to the app if you `kill -9` it? Why? Why bind gunicorn to 127.0.0.1 instead of 0.0.0.0?

## Then make it reproducible
```bash
multipass delete --purge app-vm db-vm
make vms && make ansible     # same result, about 3 minutes, no typing
make ansible                 # run it again: everything should be "ok", nothing "changed"
```
