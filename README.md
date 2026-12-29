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
- `strata/workstation/` - the tunnel to the cluster, for macOS and Linux
- `strata/manifest/` - what runs in the cluster, one folder each
- `strata/headscale/` - who reaches whom in the VPN, installed by hand beside
  headscale's configuration

## Updating Talos

Raise `talos_version` in `strata/terraform/reed.tf`. terraform installs it on the
running node, which restarts once and is away for some minutes; what runs on it
comes back by itself. `talos_contract` stays as it is.

## Deploying to the cluster

ArgoCD keeps the cluster equal to `main`, looking every few minutes. To add
something, give it a folder in `strata/manifest/` and an Application in
`strata/manifest/argocd/application/` that points at it. Plain manifests,
kustomize and Helm charts all work; whoever looks after a folder picks. A value
written in a manifest and changed by hand in the cluster is set back; one the
manifest leaves out, such as a Deployment's `replicas`, is not watched. What
leaves the repository leaves the cluster.

terraform installs ArgoCD once, on a new cluster. From then on it updates
itself: raise the version in `strata/manifest/argocd/kustomization.yaml`.

Its page, with the tunnel up, is at https://127.0.0.1:8443 while this runs:

```
kubectl --context reed --namespace argocd port-forward service/argocd-server 8443:443
```

The user is `admin`, the first password:

```
kubectl --context reed --namespace argocd get secret argocd-initial-admin-secret --output go-template='{{.data.password | base64decode}}'
```

## Reaching the cluster

`reed` is closed from outside. An SSH tunnel to h5 leads to its API, and only
there: the key for it can't log in, run anything or reach another machine. A
tunnel goes one way, so h5 can start nothing towards your computer.

1. Make a key for the tunnel alone, without a passphrase, since it starts
   without you: `ssh-keygen -t ed25519 -N '' -C reed-tunnel -f ~/.ssh/reed-tunnel`
2. Have it added on h5, by anyone with root there, as a line of its own in
   `/var/lib/tunnel/.ssh/authorized_keys`:

   ```
   restrict,port-forwarding,permitopen="10.0.0.10:6443",permitlisten="localhost:1" <the .pub file's content>
   ```

3. Connect once by hand and compare h5's fingerprint before saying yes. It then
   answers that the account is not available, which is right:
   `ssh -i ~/.ssh/reed-tunnel tunnel@h5.shiin.org`
4. Let your computer keep the tunnel up. On macOS:

   ```
   cp strata/workstation/org.shiin.reed.plist ~/Library/LaunchAgents/
   launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/org.shiin.reed.plist
   ```

   On Linux:

   ```
   mkdir -p ~/.config/systemd/user
   cp strata/workstation/reed-tunnel.service ~/.config/systemd/user/
   systemctl --user enable --now reed-tunnel
   ```

5. Get the kubeconfig. It is the admin's and opens the whole cluster, so it never
   goes through a chat. On the `terraform` VM:

   ```
   sudo podman exec goterraformd sh -c 'cd /srv/sage/strata/terraform && terraform output -raw reed_kubeconfig'
   ```

   Save it as `~/.kube/reed`, readable by you alone, and change the server in it
   from `https://10.0.0.10:6443` to `https://127.0.0.1:16443`.
6. `kubectl --kubeconfig ~/.kube/reed get node`

After a few failed logins h5 refuses your address for some minutes. If the
tunnel stops for no visible reason, wait before searching.

The user on h5 was made once:

```
useradd --system --user-group --create-home --home-dir /var/lib/tunnel --shell /usr/sbin/nologin tunnel
chmod 755 /var/lib/tunnel
install -d -m 755 /var/lib/tunnel/.ssh
```

`authorized_keys` belongs to root with mode `0644`, so the user can't change it.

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
   TF_VAR_reed_vpn_server=<headscale's address>
   TF_VAR_reed_vpn_key=<a key tagged tag:reed, made there with headscale preauthkeys create>
   SENTRY_LOCATOR=<where errors are reported>
   SERVICE_TOKEN=<a long random string, for calling goterraformd>
   ```

6. Copy `strata/quadlet/goterraformd.container` to `/etc/containers/systemd/`,
   then `systemctl daemon-reload` and `systemctl start goterraformd`. It starts
   by itself at every boot from then on.
7. Read what it does with `journalctl --unit goterraformd --follow`.

The terraform state holds secrets too. It lives in the same database, which is
only reachable from the VM itself.
