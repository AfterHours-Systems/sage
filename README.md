# sage

Terraform for h5, our shared Proxmox. goterraformd runs on the `terraform` VM,
pulls `main` every few minutes and applies `strata/terraform/` every half hour,
so a merge to `main` is a change to the server.

This repository is public. Passwords, tokens and keys stay in the environment
file on the VM and never go in here.

- `strata/terraform/` - what exists on h5
- `strata/quadlet/` - how goterraformd runs on the VM, as a podman container
  under systemd
- `strata/host/` - which public ports of h5 lead to a guest. Installed by hand:
  `guest-forward.nft` goes to `/etc/`, `guest-forward.service` to
  `/etc/systemd/system/`, and `systemctl reload guest-forward` applies a change

## Setting up the VM

Debian 13, as root.

1. Install the packages: `apt install podman postgresql`
2. Create the database, and give the role a password when asked:

   ```
   sudo -u postgres createuser --pwprompt terraform
   sudo -u postgres createdb --owner terraform terraform
   ```

3. On h5, give terraform a login of its own. The last two `acl` lines keep it
   away from guests it doesn't manage; a guest made by hand needs one too. The
   token is shown once:

   ```
   pveum role add Terraform --privs "VM.Allocate VM.Audit VM.PowerMgmt VM.GuestAgent.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Audit SDN.Use Sys.Audit Sys.AccessNetwork"
   pveum user add terraform@pve
   pveum acl modify /vms --users terraform@pve --roles Terraform
   pveum acl modify /storage/local --users terraform@pve --roles Terraform
   pveum acl modify /sdn/zones/local --users terraform@pve --roles Terraform
   pveum acl modify /nodes/h5 --users terraform@pve --roles Terraform
   pveum acl modify /vms/100 --users terraform@pve --roles NoAccess
   pveum acl modify /vms/101 --users terraform@pve --roles NoAccess
   pveum user token add terraform@pve sage --privsep 0
   ```

4. Copy h5's `/etc/pve/pve-root-ca.pem` to `/etc/goterraformd/proxmox.pem` on
   the VM, so goterraformd can tell the real h5 from an impostor.
5. Write `/etc/goterraformd/environment`, owned by root with mode `0600`. Podman
   takes everything after the `=` literally, so no quotes:

   ```
   POSTGRES_LOCATOR=postgres://terraform:<password>@127.0.0.1:5432/terraform?sslmode=disable
   PG_CONN_STR=postgres://terraform:<password>@127.0.0.1:5432/terraform?sslmode=disable
   PROXMOX_VE_ENDPOINT=https://h5:8006
   PROXMOX_VE_API_TOKEN=terraform@pve!sage=<token>
   SENTRY_LOCATOR=<where errors are reported>
   SERVICE_TOKEN=<a long random string, for calling goterraformd>
   ```

6. Copy `strata/quadlet/goterraformd.container` to `/etc/containers/systemd/`,
   then `systemctl daemon-reload` and `systemctl start goterraformd`. It starts
   by itself at every boot from then on.
7. Read what it does with `journalctl --unit goterraformd --follow`.

The terraform state holds secrets too. It lives in the same database, which is
only reachable from the VM itself.
