"""Install a forwarding-only game relay using Ubuntu's existing OpenSSH service.

Run with sudo from a directory containing ssh-relay.conf and authorized/{rorhost,
rorguest} PUBLIC keys. Existing accounts, SSH authentication and other services
are preserved. Only the two new game accounts receive the forwarding policy.
"""
from pathlib import Path
import datetime
import json
import os
import pwd
import secrets
import shutil
import subprocess
import sys


def run(*args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout


def effective(user):
    return run('/usr/sbin/sshd', '-T', '-C', f'user={user},host=localhost,addr=127.0.0.1')


if os.geteuid() != 0:
    raise SystemExit('Run with sudo.')
source = Path(__file__).resolve().parent
if len(sys.argv) != 2:
    raise SystemExit('Usage: sudo python3 deploy-ssh-relay.py EXISTING_ADMIN_USER')
admin = sys.argv[1]
pwd.getpwnam(admin)
accounts = ('rorhost', 'rorguest')
state = Path('/var/lib/ror-game-relay')
marker = state / '.owned-game-relay'
policy = Path('/etc/ssh/ror-game-relay.conf')
keys = Path('/etc/ssh/ror-game-relay-keys')
config = Path('/etc/ssh/sshd_config')
include = b'Include /etc/ssh/ror-game-relay.conf\n'
original = config.read_bytes()
if any(path.exists() for path in (state, policy, keys)) and not marker.is_file():
    raise SystemExit('Refusing to reuse existing unowned relay paths.')
for account in accounts:
    try:
        pwd.getpwnam(account)
    except KeyError:
        continue
    if not marker.is_file():
        raise SystemExit(f'Refusing to modify existing account: {account}')
public_keys = {}
for account in accounts:
    key = (source / 'authorized' / account).read_text().strip()
    if not key.startswith('ssh-ed25519 ') or '\n' in key:
        raise SystemExit(f'Expected one Ed25519 public key for {account}')
    public_keys[account] = key + '\n'
before = {user: effective(user) for user in (admin, 'root')}
run('/usr/sbin/sshd', '-t')
state.mkdir(mode=0o700, exist_ok=True)
marker.write_text('Rise of Rome forwarding-only relay\n')
backup = state / ('sshd_config.before-' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S'))
shutil.copy2(config, backup)
for account in accounts:
    try:
        pwd.getpwnam(account)
    except KeyError:
        run('useradd', '--system', '--user-group', '--no-create-home',
            '--home-dir', str(state / account), '--shell', '/usr/sbin/nologin', account)
        # Unlock the account without allowing password authentication. This random
        # value is neither saved nor printed and is not a client credential.
        run('chpasswd', input=f'{account}:{secrets.token_urlsafe(48)}\n')
previous_policy = policy.read_bytes() if policy.exists() else None
try:
    keys.mkdir(mode=0o755, exist_ok=True)
    for account, value in public_keys.items():
        (keys / account).write_text(value)
        (keys / account).chmod(0o644)
    policy.write_bytes((source / 'ssh-relay.conf').read_bytes())
    policy.chmod(0o644)
    if include not in original.splitlines(keepends=True):
        config.write_bytes(original.rstrip(b'\n') + b'\n\n# Rise of Rome game relay\n' + include)
    run('/usr/sbin/sshd', '-t')
    for user, expected in before.items():
        if effective(user) != expected:
            raise RuntimeError(f'Existing SSH policy changed for {user}; rolling back')
    for account, direction in (('rorhost', 'remote'), ('rorguest', 'local')):
        settings = dict(line.split(' ', 1) for line in effective(account).splitlines())
        for key, expected in {'allowtcpforwarding': direction, 'maxsessions': '0',
                              'passwordauthentication': 'no', 'permittty': 'no',
                              'authenticationmethods': 'publickey'}.items():
            if settings[key] != expected:
                raise RuntimeError(f'Unexpected {account} setting: {key}')
    # Reload preserves established SSH connections, including the admin session.
    run('systemctl', 'reload', 'ssh')
except BaseException:
    config.write_bytes(original)
    if previous_policy is None:
        policy.unlink(missing_ok=True)
    else:
        policy.write_bytes(previous_policy)
    run('/usr/sbin/sshd', '-t')
    run('systemctl', 'reload', 'ssh')
    raise
report = {'installed': True, 'accounts': list(accounts), 'ssh_port': 22,
          'game_listener': '127.0.0.1:39741', 'existing_admin_policy_unchanged': True,
          'configuration_backup': str(backup)}
(state / 'deployment.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
