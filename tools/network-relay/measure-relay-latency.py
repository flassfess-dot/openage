"""Measure an established SSH game path; TCP connect time is not network RTT.

Run --mode server while a diagnostic echo is listening on the server's permitted
loopback game port. Run --mode roundtrip to measure the normal two-tunnel path.
No routes, VPN settings or system TCP parameters are changed.
"""
import argparse
import contextlib
import json
from pathlib import Path
import secrets
import socket
import statistics
import subprocess
import threading
import time


def receive_exact(connection, size):
    chunks = []
    while size:
        data = connection.recv(size)
        if not data:
            raise ConnectionError('Echo connection closed')
        chunks.append(data)
        size -= len(data)
    return b''.join(chunks)


def measure(address, count, interval):
    samples = []
    with socket.create_connection(address, timeout=5) as connection:
        connection.settimeout(5)
        connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        for index in range(count + 4):
            payload = secrets.token_bytes(64)
            start = time.perf_counter_ns()
            connection.sendall(payload)
            if receive_exact(connection, len(payload)) != payload:
                raise RuntimeError('Echo payload mismatch')
            elapsed = (time.perf_counter_ns() - start) / 1e6
            if index >= 4:
                samples.append(elapsed)
            time.sleep(interval)
    ordered = sorted(samples)
    return {'samples_ms': samples, 'median_ms': statistics.median(samples),
            'p95_ms': ordered[min(len(ordered) - 1, int(len(ordered) * .95))],
            'min_ms': min(samples), 'max_ms': max(samples)}


def echo(listener, stopped):
    listener.settimeout(.2)
    while not stopped.is_set():
        try:
            connection, _ = listener.accept()
        except socket.timeout:
            continue
        except OSError:
            break
        with connection:
            connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            connection.settimeout(.2)
            while not stopped.is_set():
                try:
                    data = connection.recv(65536)
                except socket.timeout:
                    continue
                except OSError:
                    break
                if not data:
                    break
                connection.sendall(data)


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--mode', choices=('server', 'roundtrip'), required=True)
parser.add_argument('--connections', type=Path, required=True)
parser.add_argument('--output', type=Path, required=True)
parser.add_argument('--count', type=int, default=40)
parser.add_argument('--interval', type=float, default=.05)
parser.add_argument('--variant', choices=('default', 'qos-none', 'aes-gcm'), default='default')
args = parser.parse_args()
args.output.mkdir(parents=True, exist_ok=False)
processes, logs = [], []
stopped = threading.Event()
listener = socket.socket()
listener.bind(('127.0.0.1', 39870))
listener.listen(4)
threading.Thread(target=echo, args=(listener, stopped), daemon=True).start()
report = {'mode': args.mode, 'variant': args.variant, 'vpn_modified': False,
          'local': measure(('127.0.0.1', 39870), 20, .01)}
try:
    roles = ('host', 'guest') if args.mode == 'roundtrip' else ('guest',)
    for role in roles:
        directory = args.connections.resolve() / role
        config = json.loads((directory / 'connection.json').read_text('utf-8-sig'))
        command = ['ssh.exe', '-N', '-T', '-i', role + '_id_ed25519',
                   '-p', str(config['relay_port']),
                   '-o', 'UserKnownHostsFile=known_hosts', '-o', 'StrictHostKeyChecking=yes',
                   '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'ExitOnForwardFailure=yes',
                   '-o', 'ConnectTimeout=8', '-o', 'ServerAliveInterval=3', '-o', 'ServerAliveCountMax=3',
                   '-o', 'PermitLocalCommand=yes', '-o', 'LocalCommand=echo RELAY_READY']
        if args.variant == 'qos-none':
            command += ['-o', 'IPQoS=none']
        elif args.variant == 'aes-gcm':
            command += ['-c', 'aes128-gcm@openssh.com']
        command += (['-R', '127.0.0.1:39741:127.0.0.1:39870'] if role == 'host' else
                    ['-L', '127.0.0.1:39871:127.0.0.1:39741'])
        command += ['ror' + role + '@' + config['server']]
        log = (args.output / (role + '.log')).open('w')
        logs.append(log)
        processes.append(subprocess.Popen(command, cwd=directory, stdout=log,
                                          stderr=subprocess.STDOUT,
                                          creationflags=subprocess.CREATE_NO_WINDOW))
    deadline = time.monotonic() + 20
    while not all('RELAY_READY' in (args.output / (role + '.log')).read_text() for role in roles):
        if any(p.poll() is not None for p in processes) or time.monotonic() >= deadline:
            raise RuntimeError('Tunnel did not authenticate; inspect logs')
        time.sleep(.05)
    # OpenSSH can execute LocalCommand before a remote-forward acknowledgement.
    # Require an actual echo before timing an established connection.
    deadline = time.monotonic() + 10
    while True:
        try:
            measure(('127.0.0.1', 39871), 1, 0)
            break
        except OSError:
            if time.monotonic() >= deadline or any(p.poll() is not None for p in processes):
                raise
            time.sleep(.1)
    report['ssh_path'] = measure(('127.0.0.1', 39871), args.count, args.interval)
    report['passed'] = True
    (args.output / 'report.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps({key: value if key != 'ssh_path' and key != 'local' else
                      {metric: result for metric, result in value.items() if metric != 'samples_ms'}
                      for key, value in report.items()}, indent=2))
finally:
    stopped.set()
    listener.close()
    for process in processes:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=8)
    for log in logs:
        log.close()
