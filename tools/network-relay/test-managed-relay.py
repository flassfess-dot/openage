"""Verify the game's native SSH ownership against its real private relay."""
import argparse
import ctypes
import json
from pathlib import Path
import shutil
import socket
import subprocess
import threading
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--connections', type=Path, required=True)
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
out = args.output.resolve()
out.mkdir(parents=True, exist_ok=False)
processes = []
stopped = threading.Event()
listener = socket.socket()
listener.bind(('127.0.0.1', 39921))
listener.listen(3)
listener.settimeout(.2)


def echo():
    while not stopped.is_set():
        try:
            peer, _ = listener.accept()
        except socket.timeout:
            continue
        except OSError:
            return
        with peer:
            peer.settimeout(.2)
            while not stopped.is_set():
                try:
                    payload = peer.recv(4096)
                except socket.timeout:
                    continue
                except OSError:
                    break
                if not payload:
                    break
                peer.sendall(payload)


threading.Thread(target=echo, daemon=True).start()


def start(role, port, name, directory=None):
    run = out / name
    run.mkdir()
    command = [str(root / '.tools/godot-4.7.2/Godot_v4.7.2-stable_win64.exe'),
               '--headless', '--path', str(root / 'prototype'), '--log-file', str(run / 'engine.log'),
               '--script', 'res://tests/manual/verify_online_relay_session.gd', '--',
               '--online-directory=' + str((directory or args.connections).resolve()),
               '--relay-run-root=' + str(run / 'leases'), '--session-role=' + role,
               '--session-port=' + str(port), '--session-output=' + str(run / 'controller.json'),
               '--session-stop=' + str(run / 'stop')]
    log = (run / 'output.log').open('w')
    process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT,
                               creationflags=subprocess.CREATE_NO_WINDOW)
    processes.append((process, run, log))
    return process, run


def wait_status(process, run, expected):
    deadline = time.monotonic() + 28
    state = {}
    while time.monotonic() < deadline:
        try:
            state = json.loads((run / 'controller.json').read_text('utf-8-sig'))
        except (FileNotFoundError, json.JSONDecodeError):
            pass
        if state.get('phase') in expected:
            return state
        if state.get('phase') == 'failed' or process.poll() is not None:
            raise AssertionError(f'{run.name}: exited or failed: {state}; inspect engine.log')
        time.sleep(.1)
    raise AssertionError(f'{run.name}: timed out: {state}')


def alive(pid):
    if not pid or pid < 0:
        return False
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.WaitForSingleObject.argtypes = (ctypes.c_void_p, ctypes.c_ulong)
    kernel.CloseHandle.argtypes = (ctypes.c_void_p,)
    handle = kernel.OpenProcess(0x00100000, False, pid)
    if not handle:
        return False
    try:
        return kernel.WaitForSingleObject(handle, 0) == 258
    finally:
        kernel.CloseHandle(handle)


def image_path(pid):
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.QueryFullProcessImageNameW.argtypes = (ctypes.c_void_p, ctypes.c_ulong, ctypes.c_wchar_p, ctypes.POINTER(ctypes.c_ulong))
    kernel.CloseHandle.argtypes = (ctypes.c_void_p,)
    handle = kernel.OpenProcess(0x1000, False, pid)
    assert handle, 'Cannot inspect the owned SSH process'
    try:
        buffer = ctypes.create_unicode_buffer(32768)
        length = ctypes.c_ulong(len(buffer))
        assert kernel.QueryFullProcessImageNameW(handle, 0, buffer, ctypes.byref(length))
        return Path(buffer.value).resolve()
    finally:
        kernel.CloseHandle(handle)


def finished(process, run, phase):
    process.wait(timeout=8)
    state = wait_status(process, run, (phase,))
    assert not alive(state.get('ssh_pid', 0)), state
    assert not list(run.glob('leases/*/*_id_ed25519')), 'Temporary key survived normal cleanup'
    log = (run / 'engine.log').read_text('utf-8-sig')
    assert 'SCRIPT ERROR:' not in log, log
    return state


results = {}
try:
    host, host_run = start('host', 39921, 'host')
    host_status = wait_status(host, host_run, ('ready',))
    expected_client = (args.connections / 'openssh/ssh.exe').resolve()
    assert image_path(host_status['ssh_pid']) == expected_client
    assert Path(host_status['ssh_application']).resolve() == expected_client
    results['bundled_ssh_image'] = str(expected_client)
    second_host, second_host_run = start('host', 39923, 'occupied-room')
    second_host_failure = wait_status(second_host, second_host_run, ('failed',))
    assert second_host_failure['error'] == 'room_in_use', second_host_failure
    results['occupied_room'] = finished(second_host, second_host_run, 'failed')
    assert alive(host_status['ssh_pid']), 'Second host disrupted the existing room'
    guest, guest_run = start('guest', 39922, 'guest')
    guest_status = wait_status(guest, guest_run, ('ready',))
    assert image_path(guest_status['ssh_pid']) == expected_client
    with socket.create_connection(('127.0.0.1', 39922), timeout=5) as stream:
        payload = b'native-game-relay-roundtrip'
        stream.sendall(payload)
        response = b''
        while len(response) < len(payload):
            part = stream.recv(len(payload) - len(response))
            assert part, 'Forwarded connection closed'
            response += part
        assert response == payload
    results['internet_echo'] = True
    (guest_run / 'stop').write_text('stop')
    results['normal_stop'] = finished(guest, guest_run, 'closed')
    host.terminate()
    host.wait(timeout=3)
    deadline = time.monotonic() + 4
    while alive(host_status['ssh_pid']) and time.monotonic() < deadline:
        time.sleep(.1)
    assert not alive(host_status['ssh_pid']), 'SSH survived an abruptly terminated game'
    results['game_crash_closes_ssh'] = True
    # A killed game cannot delete its owner-only session copy; remove this exact
    # test-owned file after verifying that the operating system ended its child.
    key = Path(host_status['run_directory']) / 'host_id_ed25519'
    assert key.resolve().is_relative_to(out)
    key.unlink(missing_ok=True)
    cancelled, cancelled_run = start('guest', 39922, 'cancelled')
    (cancelled_run / 'stop').write_text('stop')
    results['cancel_before_ready'] = finished(cancelled, cancelled_run, 'closed')
    with socket.socket() as occupied:
        occupied.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        occupied.bind(('127.0.0.1', 39922))
        occupied.listen(1)
        conflict, conflict_run = start('guest', 39922, 'occupied')
        failure = wait_status(conflict, conflict_run, ('failed',))
        assert failure['error'] == 'port_in_use', failure
        results['occupied_port'] = finished(conflict, conflict_run, 'failed')
    invalid = out / 'invalid-invitation/guest'
    invalid.mkdir(parents=True)
    shutil.copytree(args.connections / 'openssh', invalid.parent / 'openssh')
    for name in ('known_hosts', 'connection.json'):
        shutil.copy2(args.connections / 'guest' / name, invalid / name)
    (invalid / 'guest_id_ed25519').write_text('not-a-private-key')
    rejected, rejected_run = start('guest', 39922, 'rejected', invalid.parent)
    failure = wait_status(rejected, rejected_run, ('failed',))
    assert failure['error'] == 'invitation_rejected', failure
    results['invalid_invitation'] = finished(rejected, rejected_run, 'failed')
    missing = out / 'missing-runtime'
    shutil.copytree(args.connections / 'guest', missing / 'guest')
    absent, absent_run = start('guest', 39922, 'missing-runtime-check', missing)
    failure = wait_status(absent, absent_run, ('failed',))
    assert failure['error'] == 'ssh_bundle_missing', failure
    results['no_system_ssh_fallback'] = finished(absent, absent_run, 'failed')
    results['passed'] = True
    (out / 'report.json').write_text(json.dumps(results, indent=2), encoding='utf-8')
    print(json.dumps(results, indent=2))
finally:
    stopped.set()
    listener.close()
    for process, run, log in processes:
        (run / 'stop').write_text('stop')
        try:
            process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            process.terminate()  # Native job ownership also terminates SSH.
            process.wait(timeout=3)
        log.close()
