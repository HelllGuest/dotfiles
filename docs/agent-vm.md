# Agent VM: all AI CLIs in one headless VM

Run every AI coding agent (Claude Code, Cursor Agent, Antigravity `agy`, OpenCode) and its skills (Headroom, Caveman, Ponytail) inside one headless libvirt VM. The Arch host stays a plain hypervisor. Rehearsed end to end on a fresh Ubuntu 24.04 cloud image (2026-12-08), except agent logins, plugin installs and `headroom wrap`, which need your accounts.

* **Where agents run:** only inside the VM. Skills install inside the VM too.
* **No shared folders:** code moves in and out through git. A writable share would let the VM plant `.git/hooks`, `.envrc` or build scripts that the host later runs.
* **Network:** the VM has internet access (the APIs need it).
* **Lighter alternatives:** `ai/scripts/agent-run.sh` (rootless Podman, one project per container); see [Phase 17](hardened-arch-gnome.md#phase-17--rootless-podman).

## A. Arch host (once)

```bash
sudo pacman -S --needed qemu-base libvirt virt-install dnsmasq libisoburn
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt "$USER"          # log out/in afterwards
echo 'export LIBVIRT_DEFAULT_URI=qemu:///system' >> ~/.zshrc.local
```

* `qemu-base` is enough headless; use `qemu-full` for graphical VMs.
* `libisoburn` provides `xorrisofs`, which `virt-install --cloud-init` uses to build the seed disk.
* `LIBVIRT_DEFAULT_URI` makes plain `virsh` use the system VMs. Without it, `virsh` as your user looks at an empty per-user list.

### Docker on the host

Docker sets the kernel `ip filter` `FORWARD` policy to DROP. That table is checked separately from libvirt's and firewalld's, so it silently cuts VMs off: DHCP, DNS and the gateway work, but nothing reaches the internet. Fix (documented by Docker):

```bash
sudo install -d -m 0755 /etc/docker
printf '{\n  "ip-forward-no-drop": true\n}\n' | sudo tee /etc/docker/daemon.json
sudo systemctl restart docker
sudo iptables -P FORWARD ACCEPT && sudo ip6tables -P FORWARD ACCEPT   # clears the DROP already set
sudo iptables -L FORWARD -n | head -1                                 # expect: policy ACCEPT
```

firewalld (`drop` on the uplink, `libvirt` on `virbr0`) still filters forwarded traffic; Docker's own container rules stay. If you do not need the system Docker daemon, disabling it as in [Phase 17](hardened-arch-gnome.md#phase-17--rootless-podman) (Podman stays the default) also avoids the problem.

### Base image

```bash
cd /var/lib/libvirt/images
sudo curl -fLO https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
curl -fsSL https://cloud-images.ubuntu.com/noble/current/SHA256SUMS \
  | grep noble-server-cloudimg-amd64.img | sudo sha256sum -c -
```

### Cloud-init (`~/agent-vm/user-data.yaml`)

```yaml
#cloud-config
users:
  - name: agent
    groups: [sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - <contents of ~/.ssh/id_ed25519.pub>
packages: [curl, git, build-essential, pipx, tmux]
package_update: true
```

### Create the VM

BIOS boot (no UEFI), so live snapshots work. Pick the network now: cloud-init pins its network config to the first NIC's MAC, so a NIC swapped in later never comes up.

```bash
virt-install --name agent-vm --memory 8192 --vcpus 4 --osinfo ubuntu24.04 --import \
  --disk size=40,backing_store=/var/lib/libvirt/images/noble-server-cloudimg-amd64.img,format=qcow2 \
  --cloud-init user-data="$HOME/agent-vm/user-data.yaml" \
  --network network=default --graphics none --noautoconsole
virsh domifaddr agent-vm      # empty for a few seconds; fallback: virsh net-dhcp-leases default
```

`~/.ssh/config`:

```text
Host agent-vm
  HostName <vm-ip>
  User agent
```

**Fallback network (passt):** if NAT still has no internet, user-mode networking does not depend on host forwarding rules. Replace the `--network` line with the one below, then use `HostName 127.0.0.1` and `Port 2222`:

```bash
--network type=user,backend.type=passt,portForward0.proto=tcp,portForward0.address=127.0.0.1,portForward0.range0.start=2222,portForward0.range0.to=22
```

## B. Inside the VM (once)

```bash
ssh agent-vm
cloud-init status --wait --long   # first boot: "status: done"; after a reboot "disabled" is normal; on error rerun the apt install by hand
pipx ensurepath
echo 'export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

curl -fsSL https://claude.ai/install.sh | bash
curl -fsS https://cursor.com/install | bash
curl -fsSL https://antigravity.google/cli/install.sh | bash
curl -fsSL https://opencode.ai/install | bash -s -- --version 1.19.6   # OpenCode 1 (stable, repo pin), ~/.opencode/bin; /v2/install = OpenCode 2 beta

claude --version; agent --version; agy --version; opencode --version
```

* **Log in once:** `claude`, `agent login`, `agy`, then `opencode` → `/connect`.
* **Git access:** create a VM-only key (`ssh-keygen -t ed25519`) and add it as a per-repo deploy key, or use a fine-grained token. Never copy the host's `~/.ssh` keys or `gh` login into the VM.
* **Docker in the VM (optional):** `curl -fsSL https://get.docker.com | sh && sudo usermod -aG docker "$USER"`.

## C. Skills (inside the VM only)

```bash
pipx install "headroom-ai[all]==0.45.0"   # pinned: Headroom sees every API key
headroom wrap claude
```

Ubuntu refuses system `pip` installs (PEP 668) and the cloud image has no `pip`, so use `pipx`.

Claude Code plugins (inside `claude`):

```text
/plugin marketplace add DietrichGebert/ponytail
/plugin install ponytail@ponytail
/plugin marketplace add JuliusBrussee/caveman
/plugin install caveman@caveman
```

For the other agents, follow each skill's own install steps; keep Claude-only skills on Claude.

## D. Daily workflow

```bash
ssh agent-vm
tmux new -A -s agents
git clone git@github.com:you/my-app.git ~/src/my-app && cd ~/src/my-app
claude --dangerously-skip-permissions   # only inside the VM
```

* **Getting work back:** push a branch from the VM; review the diff before merging on the host or GitHub. Check new `.envrc`, hooks and build scripts before running them on the host.
* **OpenCode** has no sandbox of its own; the VM is its boundary.

Snapshots (live, thanks to BIOS boot and no shares):

```bash
virsh snapshot-create-as agent-vm pre-run
virsh snapshot-revert agent-vm pre-run
virsh snapshot-list agent-vm
```

## E. Limits

* **The VM protects the host, not its own contents:** agent logins, the git token and checked-out code are exposed to a prompt-injected agent running with skip-permissions and open internet.
* **Keep the blast radius small:** short-lived, narrowly scoped tokens; only the repos you are working on; revert a snapshot after untrusted repos. Add an egress allowlist proxy for tighter control.
* **Host stays agent-free:** `./install.sh` installs these CLIs and the `hr-proxy` unit on the host; use `./install.sh --no-ai` for a hypervisor-only host.

## Cleanup

```bash
virsh destroy agent-vm; virsh undefine agent-vm --remove-all-storage --snapshots-metadata
```
