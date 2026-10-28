# Windows, WSL, Mac, and phone development over Tailscale

Setup and verification record: **2026-10-28**. This records the work in
[SSH-Linked Shared Filesystem](t3-thread://v1/978ee9c5-eaa7-4364-b408-6dac64247f72).
Versions, addresses, labels, and command paths below are a dated snapshot.

## Final accepted state

**2026-10-28: the user confirmed that the phone, Windows desktop, and Mac can
each see all four T3 environments. Connection and discovery setup is complete.**

| T3 environment | Configured access routes |
| --- | --- |
| Seth's MacBook Pro | Existing T3 Connect registration |
| Windows `your-desktop` | Direct LAN / Tailscale pairing; HTTPS `https://your-desktop.your-tailnet.ts.net/` |
| Ubuntu WSL `wsl-ubuntu` | T3 Connect; Mac SSH alias `desktop-ubuntu`; direct HTTPS fallback `https://your-desktop.your-tailnet.ts.net:8443` |
| Hetzner `hetzner-your-vps` | Restored T3 Connect registration; a saved client may retain the old `your-vps` label |

This is user acceptance of visibility on all three clients. It does not assert
that every alternate route was used on every client or that an agent task was
executed in every environment. The successful SSH, SFTP, SMB, SSHFS, service,
and HTTPS checks are recorded separately below.

Keep Tailscale connected on devices using direct tailnet routes. The Windows
desktop must stay awake and Ubuntu must be running. Use the pairing and relink
procedures below when recovering a missing connection; their earlier failures
and pending states are historical, followed by this final acceptance.

## What is connected

| Purpose | Location / connection | Evidence from this session |
| --- | --- | --- |
| General shared storage | Windows `D:\Shared-Tailscale`; Mac `/Volumes/Shared-Tailscale`; Ubuntu and Omarchy `/mnt/d/Shared-Tailscale` | Disposable cross-machine read/write checks passed |
| Linux development | Ubuntu `/home/winuser/projects`, reached with `ssh desktop-ubuntu` | Mac key authentication and SFTP passed |
| Remote editor | VS Code Remote SSH into Ubuntu | Remote workspace and Ubuntu VS Code Server verified |
| Mac access to Linux project files | `/Users/kvams/Remote/UbuntuProjects` via SSHFS | Two-way disposable read/write check passed in 1.29 seconds |
| T3 desktop access to Ubuntu | Mac-managed SSH environment using `desktop-ubuntu` | User's screenshot showed the Linux SSH environment connected |
| T3 across clients | Mac, Windows, Ubuntu WSL, and Hetzner environments | User confirmed the phone, Windows desktop, and Mac each see all four; server and route checks are recorded below |
| Distinct Ubuntu / Hetzner names | Accepted WSL label `wsl-ubuntu`; Hetzner Linux hostname `hetzner-your-vps` | Ubuntu label shown in screenshots; Hetzner hostname verified over SSH; restart persistence not tested |

This gives shared access and remote execution. It does not combine disk capacity,
create offline copies, or synchronize independent checkouts. Linux development
commands should run in Ubuntu close to the files. Xcode and Apple-platform
builds remain on the Mac. No project repositories were migrated in this session.

## Daily use and reconnecting

On the Mac, the shortcuts live in `~/Remote`:

| Shortcut | Action |
| --- | --- |
| `Connect Windows Shared.inetloc` | Opens `smb://<DESKTOP_TAILSCALE_IP>/Shared-Tailscale` |
| `Open Ubuntu Development.command` | Opens VS Code on Ubuntu's `/home/winuser/projects` |
| `Mount Ubuntu Projects.command` | Starts the managed SSHFS worker |

Terminal access:

```bash
ssh desktop-ubuntu
cd ~/projects
```

VS Code can also be opened explicitly from the Mac:

```bash
code --new-window --remote ssh-remote+desktop-ubuntu /home/winuser/projects
```

After a Mac restart or logout, use the mount shortcut when Finder or another
Mac app needs Ubuntu files. The SSHFS job is manual-start. SSH, VS Code Remote
SSH, and T3's SSH connection do not depend on the Finder mount.

Windows must be awake. The configured Windows task starts Ubuntu when `winuser`
signs in; cold-boot access before that login is not covered.

## Machine inventory

| Machine | Recorded configuration |
| --- | --- |
| MacBook | User `kvams`; macOS 27.0.1; Tailscale `<DEVICE_TAILSCALE_IP>` |
| Windows desktop | `your-desktop`; Tailscale `<DESKTOP_TAILSCALE_IP>`; DNS `your-desktop.your-tailnet.ts.net` |
| Windows account | `your-desktop\winuser`, MicrosoftAccount-backed |
| Windows / WSL | Windows 11 Pro build 26200.9711; WSL 3.0.3; kernel 6.18.54.1-1; WSL2 NAT mode |
| Main Linux environment | Ubuntu 26.04.1; user `winuser` |
| Other distros | Omarchy 4.0.4 can use the shared Windows folder; `omarchy-build` was untouched |
| Hetzner | Linux x64; verified hostname `hetzner-your-vps`; Tailscale DNS remains `your-vps.your-tailnet.ts.net`; private IPv4 `<VPS_TAILSCALE_IP>` |

## Large-copy performance investigation

The user attempted a 30 GB Finder copy into the share, saw an estimate of four
hours, and cancelled it. That estimate was not a completed transfer measurement.
The user later clarified that this was only 20 files and reported about six
minutes to copy one 1 GB file (roughly 2.8 MB/s). That makes excessive small-file
count an unlikely primary explanation.

Read-only checks and bounded probes found:

- Tailscale reported a direct peer connection to the desktop's LAN address,
  `192.168.4.62:41641`, with a 9 ms ping. No DERP relay was involved at the check.
- The SMB session used `<DESKTOP_TAILSCALE_IP>:445`, SMB 3.1.1, AES-256-GCM encryption,
  required signing, and multichannel enabled. These settings were preserved.
- Direct LAN TCP 445 at `192.168.4.62` was reachable through the Mac's Wi-Fi
  interface. Both computers advertised active Wi-Fi interfaces.
- A 64 MiB synthetic Mac → Ubuntu transfer through existing Tailscale + SSH,
  with SSH compression disabled and data consumed in memory, took 17.532 s
  (3.65 MiB/s). This excluded source/destination disk writes and SMB overhead.
- The same public static Windows T3 application asset (1,009,035 bytes) was
  downloaded three times per route over uncompressed HTTP, with equal content
  hashes. Median observed rates were 4.10 MiB/s over direct LAN and 3.69 MiB/s
  over Tailscale. This small download test was in the reverse direction from the
  user's copy; it was not a sustained SMB upload benchmark.
- Mac Wi-Fi diagnostics subsequently showed 5 GHz, channel 40 / 80 MHz,
  802.11ac, a reported 585 Mb/s transmit rate, and -54 dBm signal / -94 dBm
  noise. Advertised link rates are not measured application throughput.
- Windows radio details were unavailable because `netsh wlan` required location
  permission. No location or network settings were changed to obtain them.
- The agent's disposable SMB write probe received macOS `EPERM` before creating
  a file. The actual mounted-share write benchmark therefore remained blocked;
  no personal files were read, copied, deleted, or resumed by the probes.

The evidence showed a slow bulk path beyond Finder alone, and did not establish
that switching to SFTP or bypassing Tailscale would materially fix it. Wi-Fi,
shared airtime/backhaul, and host load remained hypotheses, not confirmed causes.
The later 20-file clarification reduced the priority of the small-file hypothesis.

### eero mesh and desktop adapter findings

User screenshots identified this mesh layout:

- Bedroom: gateway eero Pro, connected to the internet by Ethernet.
- Living Room: eero Beacon, shown connected to Bedroom over 5 GHz.
- Ground Floor Room: eero Beacon, shown connected to Living Room over 2.4 GHz
  with a weaker connection indicator.
- Desktop `192.168.4.62`: connected to Ground Floor Room over 5 GHz.
- Mac `192.168.4.94`: connected to Living Room over 5 GHz.

Both computer-to-eero connections were already on 5 GHz. The mesh connection
between their serving Beacons was 2.4 GHz, making that wireless backhaul the
leading suspect. This identifies a plausible constrained segment; it does not
prove the exact forwarding path for every packet or demonstrate a fixed transfer.
The app's internet speed test measures the gateway's ISP connection, not the
wireless route between these computers. All three eero devices showed an
available software update.

Read-only Windows checks identified a Realtek 8821CE 802.11ac PCI-E adapter on
a Gigabyte B550 UD AC-Y1 system, reporting a 433.3 Mb/s link. It supports
2.4/5 GHz, not 6 GHz. Its driver version was `2024.10.138.3` with date
2022-08-11. The active High performance plan already set wireless power saving
to Maximum Performance for both AC and DC. Adapter-level packet error/discard
counters were zero at the check; that does not establish absence of radio
retries or interference. Advanced Wireless Mode was Auto. The driver's
"Concurrent Operation Preference: 2.4GHz Single Channel Operation" was not
treated as the actual client connection band; the eero screenshot showed 5 GHz.
No driver, adapter, router, location-permission, or power setting was changed.

The next focused test is to put the Mac beside the desktop, reconnect Wi-Fi,
verify in eero that both use Ground Floor Room on 5 GHz, and repeat the same
1 GB copy. A substantial improvement would strongly implicate the inter-Beacon
path. Physical proximity alone does not prove the Mac roamed; check its serving
eero in the app.

For a lasting improvement, experiment with moving Ground Floor Room closer to
Living Room and into a more open location so it gets a stronger upstream link,
ideally 5 GHz. Enabling Client Steering under Settings → Advanced networking
can encourage compatible client devices toward 5 GHz and a nearby eero; it
cannot guarantee a particular association or repair the Beacon's upstream link.
Install pending eeroOS updates when a brief network outage is acceptable.

Ethernet was unavailable to the user at this point. An existing external SSD
remains an alternative for the one-off bulk transfer. Placement, association,
driver-update and firmware-update suggestions had not been executed or validated;
the slow-transfer investigation remained open pending a controlled retest.

The static-asset comparison samples are task-local at
`/private/tmp/desktop-connect-20261027/network-comparison.json`. These temporary
measurements may not survive cleanup. Do not treat the old LAN IP or link rates
as permanent configuration.

## Windows shared storage

The Windows setup created `D:\Shared-Tailscale` and granted the NTFS permissions:
`winuser` Modify; Administrators and SYSTEM Full Control. A non-elevated
`New-SmbShare` attempt returned Windows error 5, Access denied.

The user then confirmed running this successfully in **Administrator PowerShell**:

```powershell
New-SmbShare -Name 'Shared-Tailscale' -Path 'D:\Shared-Tailscale' -ChangeAccess 'your-desktop\winuser' -FullAccess 'BUILTIN\Administrators' -EncryptData $true
```

That is a creation command for a new share, not an update command to rerun
unconditionally. Existing share permissions can be inspected with:

```powershell
Get-SmbShare -Name 'Shared-Tailscale'
Get-SmbShareAccess -Name 'Shared-Tailscale'
```

In Finder, use **Go → Connect to Server** and enter:

```text
smb://<DESKTOP_TAILSCALE_IP>/Shared-Tailscale
```

Authenticate as `your-desktop\winuser` with the Windows account password.
The user entered credentials directly in Finder; no password is stored here.
Both WSL distros access the same files at `/mnt/d/Shared-Tailscale`.

macOS reported SMB 3.1.1, AES-256-GCM encryption required, and signing enabled.
Mac shell/Python access received `EPERM`, so proof used Finder: create a disposable
folder on the Mac, read it in Ubuntu, write a reply in Ubuntu, and view it in
Finder. The test content was removed. Shell access was not established by that check.

## Ubuntu SSH through Windows Tailscale

Windows runs Tailscale. Ubuntu's OpenSSH server is reached through Windows
localhost forwarding and a Tailscale Serve TCP mapping:

```text
Mac SSH → desktop Tailscale TCP 2222 → Windows localhost TCP 2222 → Ubuntu sshd
```

The Windows setup ran:

```powershell
tailscale serve --bg --tcp=2222 tcp://127.0.0.1:2222
```

The existing Tailscale HTTPS/443 configuration was preserved. No fixed WSL IP,
new firewall rule, or second Tailscale installation inside WSL was introduced.

Ubuntu changes recorded by the delegated Windows agent:

- Installed OpenSSH/SFTP 10.2p1 and created `/home/winuser/projects`.
- Added `/etc/ssh/sshd_config.d/00-tailscale-ubuntu.conf`.
- Added `/etc/systemd/system/ssh.socket.d/10-tailscale-ubuntu.conf`.
- Enabled the SSH socket on `127.0.0.1:2222`.
- Allowed only `winuser`, required public-key authentication, and disabled
  password and root login.
- Installed the supplied Mac public key exactly once in `~/.ssh/authorized_keys`.

These filenames and effective settings were reported; this guide does not
claim to reproduce the full contents of the remote configuration files.

Windows Tailscale was Automatic and unattended. The user-logon task
**Ubuntu SSH via Tailscale - winuser** starts and retains Ubuntu with:

```powershell
wsl.exe -d Ubuntu --exec /bin/sleep infinity
```

If Ubuntu has been deliberately terminated, the existing task can be started from
Windows PowerShell:

```powershell
Start-ScheduledTask -TaskName 'Ubuntu SSH via Tailscale - winuser'
```

### Mac SSH configuration

`~/.ssh/config` includes the machine-local file
`~/.ssh/config.d/desktop-ubuntu`:

```sshconfig
Host desktop-ubuntu
  HostName your-desktop.your-tailnet.ts.net
  Port 2222
  User winuser
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
  IdentityAgent none
  UseKeychain yes
  ForwardAgent no
  StrictHostKeyChecking yes
  ServerAliveInterval 30
  ServerAliveCountMax 3
```

The existing encrypted local key worked through macOS Keychain. The default
1Password agent did not authenticate this key, so the per-host configuration
uses `IdentityAgent none`. Agent forwarding is disabled.

The independently supplied Ubuntu ED25519 host fingerprint matched the connection:

```text
SHA256:r9AYwR+6wGQ8NdkebwCiLqaf7gO8AqLAQ/v2NpRNIGs
```

The verified key was added to `~/.ssh/known_hosts` after backing up that file.
If the server is rebuilt, verify its new host key independently before updating
the known-host entry; do not disable strict checking to suppress a mismatch.

## VS Code Remote SSH

Installed Mac extensions: `ms-vscode-remote.remote-ssh@0.128.0`,
`remote-explorer@0.5.0`, and `remote-ssh-edit@0.87.0`.
The window showed `projects [SSH: desktop-ubuntu]`; Ubuntu's `.vscode-server`
and Code/node processes were observed. The editor runs on the Mac while the
project, terminal, and Linux tools run in Ubuntu.

## SSHFS for other Mac applications

Installed official macFUSE **5.4.0** and SSHFS **3.7.5**. Published SHA-256
checksums matched; Apple signatures/notarization were verified in host context.
The mount uses **FSKit**, with both **macFUSE** and **macFUSE (local)** enabled
under System Settings → General → Login Items & Extensions → File System
Extensions. No Reduced Security, Recovery Mode, or kernel-extension enablement
was needed.

The managed foreground worker is described in:

```text
~/Library/LaunchAgents/local.desktop-ubuntu.projects.plist
```

Its label is `local.desktop-ubuntu.projects`, and its argument list is equivalent to:

```bash
/usr/local/bin/sshfs -f \
  desktop-ubuntu:/home/winuser/projects \
  /Users/kvams/Remote/UbuntuProjects \
  -o backend=fskit,local,reconnect,BatchMode=yes,ServerAliveInterval=30,ServerAliveCountMax=3,volname=UbuntuProjects
```

The plist supplies `HOME=/Users/kvams`,
`PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`, and working directory
`/Users/kvams`. Both stdout and stderr go to:

```text
~/Library/Logs/desktop-ubuntu-sshfs.log
```

`RunAtLoad=false` and `KeepAlive=false`: this is a manual-start job, not an
automatic login mount or a worker that launchd continuously restarts.

The installed `~/Remote/Mount Ubuntu Projects.command` contains:

```bash
#!/bin/bash
set -euo pipefail
mount_dir="$HOME/Remote/UbuntuProjects"
agent_file="$HOME/Library/LaunchAgents/local.desktop-ubuntu.projects.plist"
job="gui/$(id -u)/local.desktop-ubuntu.projects"
if [[ ! -d /Library/Filesystems/macfuse.fs || ! -x /usr/local/bin/sshfs ]]; then
  printf '%s\n' 'The project mount needs macFUSE and SSHFS installed.'
  exit 1
fi
mkdir -p "$mount_dir"
if ! /bin/launchctl print "$job" >/dev/null 2>&1; then
  /bin/launchctl bootstrap "gui/$(id -u)" "$agent_file"
fi
/bin/launchctl kickstart "$job"
printf '%s\n' "Requested Ubuntu project mount at $mount_dir" "Startup log: $HOME/Library/Logs/desktop-ubuntu-sshfs.log"
```

Rerunning this shortcut preserved the running worker and did not start a second
one. Its "Requested" message alone does not prove that filesystem I/O works.

### Installation and stalled-mount recovery

The first macFUSE installation failed with `PKInstallErrorDomain120` / `EPERM`
while placing `/Library/Filesystems/macfuse.fs`. TCC logs specifically denied
`kTCCServiceSystemPolicyAllFiles` to Apple Installer (`com.apple.installer`).
The user approved temporarily granting **Installer** Full Disk Access,
restarting it, and retrying. Installation succeeded. Final privacy inspection
confirmed **Installer.app absent from the Full Disk Access list**. No temporary
Installer grant remains to revoke. The user separately accepted the macFUSE
license and SSHFS GPLv2 license.

Initial SSHFS daemonization produced errors including:

```text
fuse: forking a threaded process is unsafe, the child may crash or deadlock
fuse: forking after mount is not supported
```

An attempted background worker exited while file I/O was stalled. Both the
disposable Python write check and forced unmount hung; later output included
`OSError: [Errno 5] Input/output error` and
`umount: pthread_cond_timeout failed; continuing with unmount: Operation timed out`.
Ordinary `mount` enumeration could also hang. A small helper using
`getfsstat(..., MNT_NOWAIT)` inspected cached mount metadata without probing the
stalled filesystem.

After checking the process identity and cached mount list, the user explicitly
approved stopping the shared macFUSE extension, then separately approved
SIGKILL when SIGTERM did not work. The historical extension PID was **29940**;
that PID is not a reusable recovery command. Force-quitting released the blocked
operations. The final launchd-managed foreground worker then passed the two-way
read/write test and remained running. Its historical PID was **36453**.

For a future failure, inspect the current worker and log first:

```bash
launchctl print "gui/$(id -u)/local.desktop-ubuntu.projects"
tail -n 80 "$HOME/Library/Logs/desktop-ubuntu-sshfs.log"
ssh -o BatchMode=yes -o ConnectTimeout=8 desktop-ubuntu true
```

A shared macFUSE extension can serve other mounts. Check current users and
mounts before disruptive recovery. Delayed completion notifications from the
old failed tests were historical output, not evidence that the final mount failed.

## T3 on the Mac and phone

### Mac: managed SSH environment

In the Mac desktop app, use **Settings → Environments → Add environment → SSH**
and enter `desktop-ubuntu`. T3 downloads or reuses its server inside Ubuntu and
manages an SSH port forward. Projects, providers, and agent work stay in Ubuntu.
The user's screenshot showed this Linux environment as a separate SSH entry
alongside Windows, the Mac, and Hetzner.

The later read-only prerequisite check found `curl`, `wget`, `tar`, checksum
tools, `~/.local/bin/codex`, and `~/.local/bin/claude` in Ubuntu's login-shell
PATH. Provider presence does not establish authentication or a successful T3 turn.

### Phone: T3 Connect inside Ubuntu

The Mac's managed SSH entry is not automatically a mobile connection. For phone
access independent of the Mac, Ubuntu needs a running server reachable through
T3 Connect or a directly paired Tailscale route. The user completed device
authorization with the same account intended for the phone. The authorization
URL came from the CLI at
`https://accounts.t3.codes/device`; no authorization codes are retained here.

The initial Ubuntu runtime was available only at this version-specific path:

```bash
~/.t3/runtime/versions/0.1.4-nightly.20261028.3824/t3 connect link
```

Typing `t3 serve` initially failed with `t3: command not found`. The runtime
existed, but no user-local launcher had been installed. The setup below fixed
that and installed persistent startup.

### Stable CLI and persistent Ubuntu startup

The official `https://t3.codes/install.sh` installer was downloaded and reviewed,
then run as `winuser` with `T3CODE_VERSION=0.1.4-nightly.20261028.3824`. It reused
the matching downloaded runtime (including its `.install-complete` marker),
created `~/.local/bin/t3`, and registered the launcher for runtime retention.
No Node.js or npm installation was needed.

Ubuntu's existing `~/.profile` already included `~/.local/bin` for login shells.
An idempotent block was added to `~/.bashrc` for interactive non-login shells:

```bash
# T3 CLI: user-local commands in interactive non-login shells.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
```

The original Bash configuration was backed up to
`~/.bashrc.before-t3-20261028T174837Z`. Both a fresh login shell and an interactive
non-login shell resolved `/home/winuser/.local/bin/t3`; `t3 --version` returned
`0.1.4-nightly.20261028.3824`. In an already open terminal, refresh PATH with:

```bash
export PATH="$HOME/.local/bin:$PATH"
hash -r
```

Installed the supported user service with `t3 service install`:

| Setting | Installed value |
| --- | --- |
| Unit | `~/.config/systemd/user/t3code.service` |
| State | Enabled; active/running; `NRestarts=0` at verification |
| Logout persistence | `loginctl show-user winuser -p Linger` returned `Linger=yes` |
| Runtime / data | Same user and existing `~/.t3/userdata` |
| Log | `~/.t3/userdata/logs/boot-service.log` |
| Service environment | `~/.t3/service.env`, mode 0600 |
| Bind settings | `T3CODE_HOST=127.0.0.1`, `T3CODE_PORT=3774` |

An existing Windows-managed WSL T3 process already owned this data directory.
The first service start therefore logged `ServerAlreadyRunningError`, despite
systemd showing its launcher as active. Before takeover, aggregate run metadata
showed only completed/failed runs and no active or pending runs. The old process
identity was verified, it was gracefully stopped with SIGTERM, and the service
was started on the same localhost port. No data directory was replaced or reset.
Historical PIDs were 480 (old server), 2245 (service launcher), and 2285
(service-owned server); these are evidence, not reusable stop commands.

The installer SSH connection then closed. A fresh SSH connection verified:
enabled/running service, lingering, a service-owned runtime at
`http://127.0.0.1:3774`, and a local web HTTP 200 response. That focused check
took 0.02 seconds. This establishes survival of the configuration SSH session,
not a Windows/WSL reboot or a phone connection.

Routine commands inside Ubuntu:

```bash
t3 --version
t3 service status
t3 connect status
```

When no agent work would be interrupted, restart with:

```bash
t3 service restart
```

The service starts when Ubuntu's systemd starts and survives user logout.
Windows still must be awake, and Ubuntu still starts through the existing
`winuser` Windows-logon task. Windows cold-boot-before-login startup and reboot,
sleep/resume, or forced network-disconnect recovery remain untested.

### T3 Connect tunnel limit and the working Tailscale alternative

The service started successfully, but T3 Connect reconciliation returned:

```text
Relay managed tunnel limit reached: this account allows at most 3 tunnels.
Unlink an unused environment in T3 Connect, then restart T3 Code on this machine.
```

At that stage, authorization was stored and exposure enabled, but the Ubuntu
environment link and relay endpoint were unprovisioned because of the account
limit. The user wanted every machine available from every device, so the agent
preserved existing registrations and added a separate private Tailscale route.
Subsequent deregistration and recovery are recorded below; the quota error is
not an outstanding blocker at final acceptance. For a future quota error,
`t3 connect status` describes the cloud route; direct Tailscale pairing can work
independently of that cloud registration.

### Follow-up: cloud deregistration removed the phone's desktop entry

The user later deregistered the Windows desktop from T3 Connect. The phone then
removed its saved desktop entry and all displayed learned routes. Earlier advice
that those routes would necessarily remain as an independently usable saved
connection was incorrect for this setup. Seeing learned LAN/Tailscale routes
is not proof that a separate direct client pairing will survive deregistration.

The Windows server remained reachable at its existing Tailscale HTTPS address:

```text
https://your-desktop.your-tailnet.ts.net/
```

A new Mac check returned HTTP 200 with valid TLS in 0.075 seconds. A read-only
T3 project-list request to Windows still returned its four projects. The removed
phone connection did not imply those projects had been deleted.

To restore the Windows connection without consuming a cloud slot:

1. Turn on Tailscale on the phone.
2. In **Windows PowerShell**, generate a new Windows-server pairing code:

   ```powershell
   t3 pair --ttl 15m --label "seths-iphone-direct"
   ```

   The verified Windows launcher was `C:\Users\winuser\.t3\bin\t3.cmd`, invoking the
   installed Windows desktop app's bundled CLI. Use that explicit launcher if
   a PowerShell session cannot resolve `t3` yet.
3. In the phone's **Settings → Environments → +**, use the Windows HTTPS address
   above and the code from that Windows command. The Ubuntu pairing code
   authorizes Ubuntu, not Windows. This is a new direct pairing after the
   former phone entry was removed.

Windows uses HTTPS **443** (the address without an explicit port). Ubuntu's
direct fallback uses HTTPS **8443**. The user subsequently reported the phone
was missing only Hetzner, and finally confirmed all four environments visible
on the phone, Windows desktop, and Mac. Windows phone reconnection is therefore
user-confirmed.

After the user deregistered Windows, a subsequent Ubuntu `t3 connect status`
reported **Environment link: provisioned** and **Tunnel connected**, with four
QUIC connections. The phone screenshot showed `wsl-ubuntu` connected through
T3 Connect. The previous three-tunnel capacity error is historical; the direct
Ubuntu Tailscale route remains as a separately configured fallback. Actual
agent execution from the phone was not tested in this thread.

### Ubuntu's phone-accessible server address

```text
https://your-desktop.your-tailnet.ts.net:8443
```

Windows' existing Tailscale Serve configuration was inspected first. Windows
T3 already used HTTPS 443 → localhost 3773, and Ubuntu SSH used TCP 2222 →
localhost 2222. A Windows-local HTTP probe confirmed that WSL localhost
forwarding also reached Ubuntu T3 at `127.0.0.1:3774`.

Added this distinct persistent route using Windows' Tailscale CLI:

```powershell
tailscale serve --bg --https=8443 http://127.0.0.1:3774
```

The command was executed from Ubuntu through WSL's Windows interoperability
using `/mnt/c/Program Files/Tailscale/tailscale.exe`. No Tailscale daemon was
installed inside WSL. The interoperability socket used for this session is
transient and is not a startup dependency of the saved Serve route.

The previous Windows Serve configuration was saved in Ubuntu at:

```text
~/.t3/network-backups/windows-tailscale-serve-before-ubuntu-20261028T175836Z.json
```

After adding 8443, the prior 443 and 2222 entries were compared with the backup
and matched exactly. No T3 Connect environment was removed, and no public
Tailscale Funnel was enabled. The new endpoint is available within the tailnet.

Mac-side verification used ordinary certificate validation, without `-k`:

| Route | Result |
| --- | --- |
| Ubuntu HTTPS 8443 | HTTP 200, TLS verification 0, 0.071 s |
| Existing Windows HTTPS 443 | HTTP 200, TLS verification 0, 0.075 s |

These are transport and web-interface checks. The user's final confirmation
covers all four environments visible on all three clients; it does not identify
which alternate route each client used.

For each phone or other client:

1. Connect Tailscale to the same tailnet.
2. In T3, use **Settings → Environments → Add environment** for a new Ubuntu
   connection, or **Add route** on an already saved Ubuntu environment.
3. Enter the HTTPS address above, including `:8443`.
4. When a new device needs a pairing code, generate one inside Ubuntu:

   ```bash
   t3 pair --ttl 15m --label "Personal device"
   ```

   Use the freshly displayed code in the phone's pairing field. This CLI may
   print a loopback URL; use the tailnet HTTPS server address above on the phone.
   Generate a separate fresh code for another new device. Codes and pairing
   URLs are credentials; none are retained in this guide.

Windows' `<DESKTOP_TAILSCALE_IP>:2222` is SSH, and Ubuntu's `http://127.0.0.1:3774`
is loopback. The HTTPS 8443 route forwards to the actual Ubuntu T3 service.
The Mac's existing SSH route can remain as another way to reach the same
Ubuntu environment. The three-tunnel cloud limit does not limit direct
Tailscale pairing. Devices using this route need Tailscale connected, and the
Windows desktop must be awake with Ubuntu running.

To remove only the newly added route in a deliberate rollback, run in Windows:

```powershell
tailscale serve --https=8443 off
```

The persistent Ubuntu service, Windows HTTPS 443 route, Ubuntu SSH 2222 route,
and cloud registrations are separate from that rollback command.

T3 environment links used for agent delegation, desktop SSH connections, and
phone T3 Connect access are distinct. At inspection, this Mac's agent links to
Windows and Hetzner were reachable; that did not prove a phone route into Ubuntu.

## Hetzner phone-access recovery

After the Windows direct-pairing instructions, the user reported that the phone
was missing only Hetzner. Windows reconnection is therefore user-reported;
the agent did not physically operate the phone.

Hetzner was online over Tailscale, but its existing T3 Connect address did not
resolve from either the host or the Mac. Its user service and cloudflared
process were running; a restart exposed the more specific status
**Environment link: removed from T3 Connect**, and the logs recorded the old
registration being rejected as unauthorized. The cause of that deregistration
was not established. A running cloudflared process alone was not reachability
proof.

The existing environment runs as **coder**, with the original data at
`/home/coder/.t3/userdata`. Aggregate run metadata showed no active or pending
V2 runs before service recovery. Its service runtime was
`0.1.4-nightly.20261028.3824`, but `~/.local/bin/t3` still selected
`0.1.2-nightly.20261021.3499`. The old CLI printed migration-history divergence
warnings during inspection. Subsequent commands used the matching current CLI;
no database reset, downgrade, or project migration was performed.

Recovery as `coder`:

1. Reused the reviewed official installer with
   `T3CODE_VERSION=0.1.4-nightly.20261028.3824`. It reused the downloaded version
   and corrected the user-local launcher.
2. Restarted the idle service and confirmed that the old cloud registration
   had been removed.
3. Ran `t3 connect link`. It reused the saved account authorization and cleared
   the rejected registration so the next server start could relink.
4. Ran `t3 service install` to repair/update the service launcher and restart
   with the restored link. The service stayed under the same user and data path.

Final host-side evidence:

- `t3 connect status`: **Environment link: provisioned**, **Tunnel connected**,
  four QUIC connections, and **Other devices can reach this machine**.
- `t3 service status`: installed at `0.1.4-nightly.20261028.3824`.
- systemd unit enabled and active/running; `Linger=yes`.
- The public DNS record for the cloud endpoint returned valid A records again.

The existing cloud endpoint is:

```text
https://prod-15f9935ee8438e2e.t3coderelay.com
```

The Mac initially retained a negative DNS result after that record returned.
Using the current public DNS answer for one request (`curl --resolve`, without
changing system DNS or disabling certificate checks) returned HTTP 200 with TLS
verification 0 in 0.776 seconds. That is qualified endpoint proof; ordinary
Mac system DNS resolution still failed at that check. A subsequent direct DNS
query to Tailscale DNS (`100.100.100.100`) returned NOERROR and three A records
with TTL 300, but the Mac system resolver continued failing. A local
`dscacheutil -flushcache` succeeded without clearing that remaining resolver
failure. No DNS settings were changed. Thus the host's healthy tunnel and valid
HTTPS with a supplied current DNS answer were verified, while ordinary Mac
resolution and the phone's refreshed connection were unverified at that point.
The user subsequently confirmed all four environments visible from the phone,
Windows desktop, and Mac. Ordinary Mac DNS resolution was not separately
retested after that acceptance. No firewall rules, public listeners, Tailscale
Serve routes, or other machines' cloud registrations were changed during this
recovery.

For a future missing cloud entry, refresh or reopen T3 and enable Hetzner under
**Settings → Environments → T3 Connect**, using the same account. The Linux
hostname is `hetzner-your-vps`; a saved client may retain the old
`your-vps` label until refreshed. Immediately after a similar repair,
check for cached negative DNS results before assuming the server is offline.
This incident's discovery/reconnection step is closed by the user's final
confirmation; actual agent task execution remains a separate check.

For later inspection from the Mac, specify the remote launcher explicitly in
non-interactive SSH commands, whose PATH can differ from a login shell:

```bash
ssh hetzner-coder '/home/coder/.local/bin/t3 service status'
ssh hetzner-coder '/home/coder/.local/bin/t3 connect status'
```

The T3 server binds `127.0.0.1:3773`. Neither Hetzner Tailscale HTTPS 443 nor
direct private TCP 3773 was reachable during inspection; no direct phone route
was claimed or added. The recovered phone path uses T3 Connect.

## Naming Ubuntu and Hetzner

### Ubuntu WSL hostname

The screenshot showed Windows and Ubuntu using the same `your-desktop`
label. WSL defaults to the Windows hostname. Instructions were provided to
preserve existing `/etc/wsl.conf` content and set or update:

```ini
[network]
hostname=desktop-ubuntu
```

When ready to interrupt Ubuntu work, restart **only Ubuntu** from Windows:

```powershell
wsl --terminate Ubuntu
Start-ScheduledTask -TaskName 'Ubuntu SSH via Tailscale - winuser'
```

Reconnect T3 after its Ubuntu server restarts and verify the displayed name.
The existing SSH alias still targets Windows' Tailscale DNS name and port 2222.
This restart interrupts Ubuntu's SSH, T3, and mounted project access. The user
subsequently used the accepted label `wsl-ubuntu`, shown in the terminal and T3
screenshots, rather than the earlier proposed `desktop-ubuntu` hostname. The
SSH alias remains `desktop-ubuntu`. The exact final `/etc/wsl.conf` hostname
setting and its reboot persistence were not independently inspected.

### Hetzner hostname

The user requested `hetzner-your-vps`. An attempted administrator
inspection was blocked by the host command guard; a read-only SSH attempt stalled
and was cancelled. T3 still reported `your-vps`. No rename was performed
by the agent. The user was given:

```bash
sudo hostnamectl set-hostname hetzner-your-vps
hostnamectl --static
```

A later SSH check during phone-access recovery confirmed the Linux hostname
`hetzner-your-vps`. The change was not performed by the agent; reboot
persistence and `/etc/hosts` / cloud-init policy were not inspected. The T3
service was subsequently restarted as part of that recovery. Linux hostname,
Hetzner Console label, Tailscale device/DNS name, and a local SSH alias are
separate settings. The Mac's `hetzner-admin` and `hetzner-coder` aliases were
observed targeting
`your-vps.your-tailnet.ts.net`; changing that DNS name would also require
updating dependent connections. This session did not change those aliases or DNS.

## Verification and known limits

These results are session evidence, not a continuous health check:

| Check | Result / elapsed |
| --- | --- |
| Mac → Ubuntu SSH with verified host key and Keychain | PASS, 0.83 s |
| Persistent SSH alias | PASS, 0.51 s |
| SFTP upload/download/delete with matching synthetic content | PASS, 0.73 s |
| VS Code Remote SSH | Remote workspace and server verified |
| SMB | Encryption/signing inspected; Finder/Ubuntu two-way check passed |
| Windows / Ubuntu / Omarchy shared-folder access | Delegated synthetic read/write checks passed |
| SSHFS final managed mount | PASS, 1.29 s; both test files removed; worker remained running |
| Repeated mount shortcut | Same worker retained; no duplicate |
| Installer Full Disk Access cleanup | Installer absent from final refreshed list |
| T3 Ubuntu CLI / service | Stable launcher; login/non-login PATH checks passed; enabled/running user service and lingering verified after installer SSH disconnected; local web HTTP 200, 0.02 s |
| T3 Connect | Initially blocked by three-tunnel limit; after user deregistered Windows, Ubuntu provisioning and connected QUIC tunnel verified; phone screenshot showed WSL connected |
| T3 direct Tailscale access | Ubuntu HTTPS 8443 and Windows HTTPS 443 returned HTTP 200 with valid TLS; Windows still listed four projects after cloud deregistration; user confirmed Windows visible on the phone |
| Hetzner recovery | Cloud registration and service repaired; host reported a healthy four-connection QUIC tunnel; HTTPS 200 with valid TLS using the restored public DNS answer |
| Final T3 acceptance, 2026-10-28 | USER-CONFIRMED: phone, Windows desktop, and Mac each see all four environments |

The connection/discovery setup has no remaining required steps. These are known
limits or optional follow-up work, rather than open connection blockers:

- Agent execution and provider authentication were not exercised through a T3
  task in every environment from every client. Visibility is the user-confirmed
  acceptance scope.
- Reboot persistence of the Ubuntu/Hetzner names, Mac/Windows restart, Windows
  login, sleep/resume, and forced network-disconnect recovery were not
  disruption-tested. Service survival of the configuring SSH session was tested.
- No Linux repositories were migrated. Clone or move selected repositories to
  `/home/winuser/projects` when choosing work to run in Ubuntu.
- Automatic Mac project mounting and pre-login Windows startup are not
  configured; use the existing manual shortcut and Windows-logon task.
- The separate [large-copy performance investigation](#large-copy-performance-investigation)
  still needs its controlled retest. Final T3 visibility confirmation does not
  establish sustained SMB transfer performance.

The final setup evidence was saved in the task-local temporary directory
`/private/tmp/desktop-connect-20261027/`: `verification.json`, `sshfs-check.json`,
the synthetic SSHFS verifier, and the cached-mount helper. Temporary artifacts
may disappear; this document preserves the notable results. The historical JSON
contains earlier pending/failed checks followed by the successful final outcome.

The installed SSH alias, launchd plist, and `~/Remote` shortcuts are machine-local
files. This documentation does not make Stow or provisioning restore them.

## References

- [eero: placement guidance](https://eero.com/support/articles/where-should-i-place-my-eeros)
- [eero: Client Steering](https://eero.com/support/articles/what-advanced-features-does-eero-support)
- [eero: what the app speed test measures](https://www.eero.com/support/articles/why-are-my-eero-app-speed-test-results-different-from-the-ones-on-my-device)

- [Original saved post: idle gaming PC as a build/data host](https://x.com/pvncher/status/2111614228255973791)
- [Reply describing SSH as a unified filesystem](https://x.com/pvncher/status/2111622831524221356)
- [Apple: connect to a Windows computer from a Mac](https://support.apple.com/guide/mac-help/connect-to-a-windows-computer-from-a-mac-mchlp1660/mac)
- [Microsoft: WSL networking](https://learn.microsoft.com/en-us/windows/wsl/networking)
- [Microsoft: WSL filesystem guidance](https://learn.microsoft.com/en-us/windows/wsl/filesystems)
- [Microsoft: per-distro WSL configuration and hostname](https://learn.microsoft.com/en-us/windows/wsl/wsl-config)
- [Tailscale: Serve CLI and persistence](https://tailscale.com/docs/reference/tailscale-cli/serve)
- [Tailscale: WSL2 considerations](https://tailscale.com/docs/install/windows/wsl2)
- [VS Code Remote SSH](https://code.visualstudio.com/docs/remote/ssh)
- [macFUSE: getting started](https://github.com/macfuse/macfuse/wiki/Getting-Started)
- [macFUSE: SSHFS](https://github.com/macfuse/macfuse/wiki/File-Systems-%E2%80%90-SSHFS)
- [T3: remote access, managed SSH, and T3 Connect](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md)
- [T3: installation and WSL](https://github.com/pingdotgg/t3code/blob/main/docs/user/install.md)
- [T3: background services](https://github.com/pingdotgg/t3code/blob/main/docs/user/background-service.md)
- [Ubuntu: hostnamectl](https://manpages.ubuntu.com/manpages/noble/man1/hostnamectl.1.html)
- [cloud-init: hostname updates and preservation](https://docs.cloud-init.io/en/latest/reference/yaml_examples/update_hostname.html)
- [Existing Hetzner provisioning plan](hetzner-vps-agent-coding-plan.md)
- [Existing Hetzner hardening checklist](hetzner-vps-hardening-checklist.md)
