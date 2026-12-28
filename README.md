# sage

Terraform for h5, our shared Proxmox. goterraformd runs on the `terraform` VM,
pulls `main` every few minutes and applies `strata/terraform/` every half hour,
so a merge to `main` is a change to the server.

This repository is public. Passwords, tokens and keys stay in the environment
file on the VM and never go in here.

- `strata/terraform/` - what exists on h5
- `strata/quadlet/` - how goterraformd runs on the VM, as a podman container
  under systemd

## Setting up the VM

Debian 13, as root.

1. Install the packages: `apt install podman postgresql`
2. Create the database, and give the role a password when asked:

   ```
   sudo -u postgres createuser --pwprompt terraform
   sudo -u postgres createdb --owner terraform terraform
   ```

3. Write `/etc/goterraformd/environment`, owned by root with mode `0600`. Podman
   takes everything after the `=` literally, so no quotes:

   ```
   POSTGRES_LOCATOR=postgres://terraform:<password>@127.0.0.1:5432/terraform?sslmode=disable
   PG_CONN_STR=postgres://terraform:<password>@127.0.0.1:5432/terraform?sslmode=disable
   PROXMOX_VE_ENDPOINT=https://<address>:8006
   PROXMOX_VE_API_TOKEN=<user>@<realm>!<name>=<secret>
   SENTRY_LOCATOR=<where errors are reported>
   SERVICE_TOKEN=<a long random string, for calling goterraformd>
   ```

4. Copy `strata/quadlet/goterraformd.container` to `/etc/containers/systemd/`,
   then `systemctl daemon-reload` and `systemctl start goterraformd`. It starts
   by itself at every boot from then on.
5. Read what it does with `journalctl --unit goterraformd --follow`.

The terraform state holds secrets too. It lives in the same database, which is
only reachable from the VM itself.
