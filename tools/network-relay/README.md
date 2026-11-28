# Internet game relay

The Windows helpers connect two forwarding-only accounts through the server's
existing OpenSSH port 22. The host publishes `127.0.0.1:39741` on the server;
guests forward their local `127.0.0.1:39741` to that listener. No game asset,
simulation service, home-router forwarding or VPN configuration is required.
Only one room can own this listener at a time; it supports 2–8 game participants.

The server configuration denies shell, SFTP, TTY, agent, X11 and Unix-socket
forwarding for both game accounts. `rorhost` may only create the specified remote
listener; `rorguest` may only connect to that listener. Administrative account
settings are compared before/after installation and must remain identical.
See the [OpenSSH configuration reference](https://man.openbsd.org/sshd_config)
for `MaxSessions`, `AllowTcpForwarding`, `PermitOpen` and `PermitListen`.

## Server installation

Prepare `authorized/rorhost` and `authorized/rorguest` containing one Ed25519
**public** key each. Copy these, `ssh-relay.conf` and `deploy-ssh-relay.py` into
an operator-owned directory on an Ubuntu server with OpenSSH. Run:

```sh
sudo python3 deploy-ssh-relay.py EXISTING_ADMIN_USER
```

The installer creates two dedicated system accounts and root-owned public-key
files under `/etc/ssh/ror-game-relay-keys`. It appends one include at the end of
`/etc/ssh/sshd_config`, validates syntax and effective access policies, then
reloads SSH while preserving established connections. Configuration backups and
the deployment record reside in `/var/lib/ror-game-relay`. Validation failure
restores the original SSH configuration. Existing unrelated accounts or relay
paths are refused.

The deployment on 28 November 2026 uses the host's existing OpenSSH service.
The trial Docker relay was removed after the separate external port proved
unreachable from the tested client. Icarus and TeamSpeak remain running with
their original container IDs. No system routes or firewall rules were edited.

## Integrated Windows game connection (v5)

The same complete game ZIP is used by every player. It includes both
`online/guest/{connection.json,known_hosts,guest_id_ed25519}` and the corresponding
`online/host` files next to the EXE. Each player may host or join the single shared
room. These scoped invitations belong in ignored release output only and should
be shared with intended players. No administrative credential is included.

`online_relay_session.gd` opens the connection directly from the network menu.
The native `RoRSaveFileKernel.start_game_relay` launches only the bundled OpenSSH
client with fixed, restricted forwarding arguments. It creates an owner-only
temporary key copy and places SSH in a private Windows job before resuming it.
Closing that job kills only this game's SSH process, including after a game
crash. Normal shutdown also removes the temporary key; a crash can leave its
owner-only session copy in the game's data directory.

Readiness requires authentication and forwarding confirmation; the guest also
waits for SSH's event loop after local binding succeeds.
SSH diagnostics use an inherited pipe with an explicit handle allowlist;
nonblocking polling never waits for log output. No PowerShell helper, remote
shell, VPN change, firewall edit or elevation is involved. Cancellation and
failure close the owned job. A failed match cannot be resumed automatically.

Run `python tools/network-relay/test-managed-relay.py --connections PATH_TO_ONLINE
--output NEW_DIR` for real relay exchange, cancellation, occupied port, invalid
invitation and abrupt game-exit cleanup. It also checks the actual process image,
occupied remote room, and failure without the bundled runtime (no silent fallback
to installed SSH). `tools/verify-lan-menu.ps1` accepts
`-OnlineDirectory` / `-GuestOnlineDirectory` for source checks, `-CheckOnlineCancel`
for cancellation/retry/double-click protection, and `-ClientApplication` for
testing separately extracted host and guest EXEs. Packaged players need none of
these overrides: the game reads its adjacent `online` directory.

### Portable client provenance

`prepare-portable-openssh.ps1` retrieves the pinned official Microsoft
[10.4.0.0p1-Preview ZIP](https://github.com/PowerShell/Win32-OpenSSH/releases/tag/10.4.0.0p1-Preview).
Upstream labels this Windows distribution a preview. Its SHA-256 is pinned in
the script; the Authenticode signatures on `ssh.exe` and `libcrypto.dll` must be
valid Microsoft signatures. The runtime manifest records the version, source,
archive hash, individual file hashes and signature identities.

Only `ssh.exe`, `libcrypto.dll`, `LICENSE.txt`, `NOTICE.txt` and the generated
manifest are bundled. PE dependency inspection confirms that the remaining
imports are Windows system DLLs; a separate Visual C++ runtime is not required.
No server, installation script, agent or SSH service is installed. Local private
Ed25519 keys do not require PKCS#11/FIDO helpers. Runtime lookup is fixed to
`online/openssh/ssh.exe` and never searches PATH or System32.

After preparing the portable client and verifying the current Release through
`verify-lan-menu.ps1`, package it with `package-online-game.py --name "RELEASE_NAME"
--verification VERIFIED_MENU_DIR --lifecycle LIFECYCLE_REPORT_JSON --output NEW_STAGE_DIR
--extract-to NEW_EXTRACTION_DIR`. The packager checks build provenance and test
results, includes both scoped roles and the complete client runtime, and verifies
CRC and hashes in two independent extractions of the same ZIP. It also stages
the same connection files beside the current Release EXE. Verify both extractions
with the players' host/guest roles reversed before delivering the archive.

## Legacy Windows connection bundles

Each bundle contains `connect-relay.ps1`, its matching `Host.cmd` or `Join.cmd`,
one private game key (`host_id_ed25519` or `guest_id_ed25519`), `known_hosts` and:

```json
{"server":"SERVER_IPV4","relay_port":22}
```

Save this object as `connection.json`; pin the server's public host key in
`known_hosts` using an already authenticated administrator connection. Never
include administrative passwords/keys. Keep the host invitation with the host;
share the guest invitation only with intended players. Both generated private
keys must have an empty passphrase so the helper can use batch authentication.
Generate them with `ssh-keygen -t ed25519 -N '' -f KEY_PATH` on a POSIX shell,
or pass the empty argument through Python's `subprocess` argument list on Windows.
Private keys and invitation ZIPs belong in ignored output directories, not Git.

Double-click the CMD after extraction. The helper limits access permissions on
its game key to the current Windows user, verifies the pinned host key and prints
`Connected to the game relay` after authentication. It requires `ssh.exe` and
runs in Windows PowerShell 5.1 or PowerShell 7 without administrator privileges.
The optional `-LocalPort` parameter supports testing two clients on one PC;
normal players use 39741. `-Once` disables retries for automated tests.

To revoke an invitation, replace the corresponding root-owned public-key file
on the server with a newly generated public key and issue a new bundle. Existing
tunnels keep their authentication until closed; terminate only the affected
dedicated account's processes when immediate revocation is required. Do not
stop the shared SSH service or the server's other applications.

## Behaviour and verification

Game traffic is encrypted in transit. Authentication does not authorize remote
commands or unrelated forwarding. Both roles were tested for shell denial,
denial of forwarding to port 22 and denial of a different remote listener.
Two graphical Release processes completed menu entry, map synchronization,
commands, chat, world-hash agreement and leaving through the real Internet path.
The source/Release provenance and reports accompany the packaged game.

This is a relay, not a persistent simulation server. Closing the host or losing a
connection stops the match. The helper retries a tunnel after failure, but the
current game has no mid-match reconnection. The relay is not a guarantee of lower
latency; use the measured route and an actual two-PC match to judge playability.

## Latency measurement

`measure-relay-latency.py --mode roundtrip --connections dist/relay --output NEW_DIR`
starts a loopback echo endpoint, opens the two normal game tunnels, and measures
64-byte replies after a successful warm-up. Run with the game tunnels closed;
the probe needs the same single remote listener. It terminates only its own
child processes and never changes VPN, routes or firewall settings.

This two-client round trip includes two PC-to-VPS round trips when both clients
run on one PC. It must not be presented as the PC-to-VPS ping. `--mode server`
instead requires an operator-provided temporary echo endpoint bound only to
server loopback port 39741. It does not deploy one automatically. Diagnostic
`--variant qos-none` and `--variant aes-gcm` options apply only to the probe.

The graphical menu-to-match verifier supports `-MeasureLatency` to issue twelve
commands per player and report time until simulation application. It also
waits for both peers' checkpoint hashes. See
[`prototype/docs/network-latency.md`](../../prototype/docs/network-latency.md)
for measured transport and game-thread costs and the limits of those results.
