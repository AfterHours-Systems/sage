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

Its page, with the VPN on, is http://argocd.i.shiin.org. The user is `admin`, the first password:

```
kubectl --context reed --namespace argocd get secret argocd-initial-admin-secret --output go-template='{{.data.password | base64decode}}'
```

### Giving a page a name

An HTTPRoute on the gateway `private` states it, and the name exists from then
on. `strata/manifest/gateway/private/argocd.yaml` is one. Names end in
`i.shiin.org` and are answered in the VPN alone.

A Service of type `LoadBalancer` that uses the VPN's address needs both
`loadBalancerSourceRanges: [100.64.0.0/10]` and
`allocateLoadBalancerNodePorts: false`.

h5's other guests reach nothing on `reed` but what
`strata/terraform/reed_firewall.tf` lets in, and that counts for Services and pods
too. Something a guest should reach needs a rule there.

### Errors

Every soil daemon requires `SENTRY_LOCATOR`. On `reed` it is
`http://key@telemetry.telemetry:8080/1`, on the `terraform` VM
`http://key@10.0.0.10:8080/1`. What they report shows on
http://telemetry.i.shiin.org/errors, one row per error with its latest
occurrence. The address of the page needs the VPN, like every other.

### Numbers and alerts

Prometheus collects what `strata/manifest/observability/monitor.yaml` names, and
`rule.yaml` beside it says what is an alert. They show on
http://prometheus.i.shiin.org/alerts, and what is firing on
http://alertmanager.i.shiin.org, where whoever is in the VPN can silence one.
Nothing is sent anywhere yet.

An alert wants someone to do something. A number worth a look and no more needs
none.

### Keeping data

A PersistentVolumeClaim gets a directory on the node's disk, under
`/var/mnt/storage`. Its size isn't enforced, and there is no second copy. When a
claim is deleted, its data stays and the volume shows as `Released`.

## The vault

OpenBao holds the secrets, since this repository is public. An ExternalSecret
names a path under `secret/`, and External Secrets turns it into a Kubernetes
Secret. Its page, with the VPN on, is http://bao.i.shiin.org.

It is sealed after every restart, until someone enters the unseal key:

```
kubectl --context reed --namespace openbao exec -it deployment/openbao -- bao operator unseal
```

While it is sealed, Secrets already in the cluster stay; new and changed ones
wait.

### First start

Right after it is deployed, since the first to do this owns it:

1. Create the keys. Both go into a password manager, and neither stays on h5.

   ```
   kubectl --context reed --namespace openbao exec -it deployment/openbao -- bao operator init -key-shares=1 -key-threshold=1
   ```

2. Unseal it with the command above.
3. Set it up. It asks for the root token. Run it again whenever
   `strata/manifest/openbao/setup-fcm.yaml` changes, after a restart.

   ```
   kubectl --context reed --namespace openbao exec -it deployment/openbao -- sh /openbao/setup/setup.sh
   ```

4. Give each person a login, which prints a password. On the page, the method is
   `Username`.

   ```
   kubectl --context reed --namespace openbao exec -it deployment/openbao -- sh /openbao/setup/gardener.sh NAME
   ```

A key for someone else travels encrypted with [age](https://github.com/FiloSottile/age)
to their SSH public key, never in plain text through a chat.

## Reaching the cluster

`reed` is closed from outside and reached through a VPN: Tailscale's client with
a headscale server of our own. A member reaches `reed`'s names, pages and
Kubernetes API, `reed` reaches no member, and members don't reach each other.

The server hands out these rules, so whoever took it over could change them. The
options below refuse on your own computer what it must never decide: who may
connect to you, where your traffic goes, and what a name means. Every device
needs them.

1. Install the client. On macOS `brew install --cask tailscale-app`, and open it
   once to allow the VPN. Don't log in there: that leads to Tailscale's own
   service instead of ours.
2. Join, with the server's address from one of us:

   ```
   tailscale up --login-server=<headscale's address> --shields-up --accept-routes=false --accept-dns=false
   ```

   On macOS the command is
   `/Applications/Tailscale.app/Contents/MacOS/Tailscale`.
3. It prints an address. The page there shows an ID; send it to whoever runs
   headscale, who lets you in with
   `headscale auth register --auth-id <ID> --user <you>`.
4. `tailscale status` lists `reed` and its address.
5. Ask `reed`, and only it, for the names under `i.shiin.org`. On macOS:

   ```
   sudo mkdir -p /etc/resolver
   echo 'nameserver <reed's address>' | sudo tee /etc/resolver/i.shiin.org
   ```

   On Linux with systemd-resolved, `/etc/systemd/resolved.conf.d/reed.conf`, then
   `systemctl restart systemd-resolved`:

   ```
   [Resolve]
   DNS=<reed's address>
   Domains=~i.shiin.org
   ```

   A browser's own secure DNS ignores this, so turn it off or to the system's.
6. Get the kubeconfig. It is the admin's and opens the whole cluster, so it goes
   through a chat only encrypted, such as with `age` to your SSH public key. On
   the `terraform` VM:

   ```
   sudo podman exec goterraformd sh -c 'cd /srv/sage/strata/terraform && terraform output -raw reed_kubeconfig'
   ```

   Save it as `~/.kube/reed`, readable by you alone, and put `reed`'s address
   from the VPN in place of `10.0.0.10`.
7. `kubectl --kubeconfig ~/.kube/reed get node`

Never enable `--remote-config`: it hands the server every other setting. Join
single devices only, never one that routes into a home.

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
   TF_VAR_reed_vpn_address=<reed's address in the VPN, once it has joined>
   TF_VAR_reed_vpn_key=<a key tagged tag:reed, made there with headscale preauthkeys create>
   SENTRY_LOCATOR=http://key@10.0.0.10:8080/1
   GOTELEMETRY_HOST=10.0.0.10
   GOTELEMETRY_PORT=8080
   GOTELEMETRY_INSECURE=1
   SERVICE_TOKEN=<a long random string, for calling goterraformd>
   ```

6. Copy `strata/quadlet/goterraformd.container` to `/etc/containers/systemd/`,
   then `systemctl daemon-reload` and `systemctl start goterraformd`. It starts
   by itself at every boot from then on.
7. Read what it does with `journalctl --unit goterraformd --follow`.

The terraform state holds secrets too. It lives in the same database, which is
only reachable from the VM itself.
