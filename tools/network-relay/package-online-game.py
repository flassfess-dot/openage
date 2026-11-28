"""Package one verified, portable Windows game for both hosting and joining."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import ai_build_manifest


def read(path):
    return json.loads(path.read_text('utf-8-sig'))


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def copy(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--name', required=True)
    parser.add_argument('--verification', type=Path, required=True)
    parser.add_argument('--lifecycle', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--extract-to', type=Path, required=True)
    parser.add_argument('--runtime', type=Path, default=ROOT / '.tools/openssh-10.4.0.0/client')
    parser.add_argument('--invitations', type=Path, default=ROOT / 'dist/relay')
    args = parser.parse_args()
    assert re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 ._-]{1,99}', args.name), 'Unsafe package name'
    destination = args.output.resolve()
    extraction = args.extract_to.resolve()
    archive = ROOT / 'dist' / (args.name + '.zip')
    assert not destination.exists() and not extraction.exists() and not archive.exists(), 'Do not overwrite an existing release'
    marker = (ROOT / 'dist/current-release.txt').read_text('utf-8-sig').strip()
    assert marker in ('primary', 'alternate')
    release = ROOT / ('dist/Rise of Rome Prototype' if marker == 'primary' else 'dist/releases/Rise of Rome Prototype')
    provenance = read(release / 'build-provenance.json')
    assert provenance['runtime_source_hashes'] == ai_build_manifest.runtime_sources(), 'Release sources changed'
    startup = max((ROOT / 'prototype/qa').glob('packaged-startup-*'), key=lambda p: p.stat().st_mtime)
    startup_artifacts = read(startup / 'verified-artifacts.json')
    assert startup_artifacts['passed'] and startup_artifacts['artifacts'] == provenance['artifacts']
    pair = {role: read(args.verification / (role + '.json')) for role in ('host', 'client')}
    assert pair['host']['hash_240'] == pair['client']['hash_240']
    assert pair['client']['cancel_and_retry'] and pair['client']['connection_address'] == '127.0.0.1'
    for role, result in pair.items():
        assert result['passed'] and result['release'] and result['online_mode'] and result['can_create_room']
        lease = Path(result['relay_run_directory'])
        assert read(lease / 'status.json')['phase'] == 'closed'
        assert not list(lease.glob('*_id_ed25519'))
        assert Path(result['relay_ssh_application']).parts[-3:] == ('online', 'openssh', 'ssh.exe')
        log = (args.verification / (role + '.log')).read_text('utf-8-sig')
        assert not [line for line in log.splitlines() if 'ERROR:' in line and 'Failed to read the root certificate store' not in line]
    lifecycle = read(args.lifecycle)
    assert lifecycle['passed'] and lifecycle['game_crash_closes_ssh']
    assert lifecycle['no_system_ssh_fallback']['error'] == 'ssh_bundle_missing'
    runtime = read(args.runtime / 'runtime-manifest.json')
    runtime_files = {'ssh.exe', 'libcrypto.dll', 'LICENSE.txt', 'NOTICE.txt'}
    assert set(runtime['files']) == runtime_files
    for name, expected in runtime['files'].items():
        assert digest(args.runtime / name) == expected, name
    assert all(signature['status'] == 'Valid' and 'O=Microsoft Corporation' in signature['subject'] for signature in runtime['signatures'].values())
    game = destination / args.name
    for name, expected in provenance['artifacts'].items():
        assert digest(release / name) == expected, name
        copy(release / name, game / name)
    for name in ('build-provenance.json', 'Rise of Rome.ico'):
        copy(release / name, game / name)
    for name in ('README.md', 'docs/network-play.md', 'docs/network-latency.md'):
        copy(ROOT / 'prototype' / name, game / name)
    for path in (release / 'legal').rglob('*'):
        if path.is_file(): copy(path, game / path.relative_to(release))
    for role in ('host', 'guest'):
        for name in ('connection.json', 'known_hosts', role + '_id_ed25519'):
            copy(args.invitations / role / name, game / 'online' / role / name)
    assert read(game / 'online/host/connection.json') == read(game / 'online/guest/connection.json')
    for name in runtime_files | {'runtime-manifest.json'}:
        copy(args.runtime / name, game / 'online/openssh' / name)
    for name in ('host.json', 'client.json'):
        copy(args.verification / name, game / 'verification' / name)
    copy(args.lifecycle, game / 'verification/connection-lifecycle.json')
    copy(startup / 'report.json', game / 'verification/startup.json')
    copy(startup / 'verified-artifacts.json', game / 'verification/startup-artifacts.json')
    (game / 'Start Game.cmd').write_text('@echo off\r\ncd /d "%~dp0"\r\nstart "" "Rise of Rome Prototype.exe"\r\n', encoding='ascii', newline='')
    (game / 'START-HERE.txt').write_text(
        'ОДИН КОМПЛЕКТ ДЛЯ ВСЕХ ИГРОКОВ\n\n'
        'Распакуйте архив целиком и запустите Rise of Rome Prototype.exe.\n'
        'Откройте СЕТЕВАЯ ИГРА. Режим «Наш интернет-сервер» уже выбран.\n\n'
        'Любой игрок: СОЗДАТЬ МАТЧ → выберите карту и людей → СОЗДАТЬ КОМНАТУ.\n'
        'Остальные: ПОДКЛЮЧИТЬСЯ → ГОТОВ.\n'
        'Когда все готовы, хозяин нажимает НАЧАТЬ ИГРУ.\n\n'
        'OpenSSH включён в архив. Ничего дополнительно устанавливать не нужно.\n'
        'Join.cmd и Host.cmd не нужны. Адрес сервера уже настроен.\n'
        'EXE, PCK, папки bin и online должны оставаться вместе.\n'
        'VPN отключать не требуется. Steam/Hamachi для этого режима не нужны.\n'
        'Одновременно на сервере одна комната. Хозяином следующей партии может стать любой.\n'
        'Хозяин должен оставаться в игре: оборванный матч пока нельзя восстановить.\n'
        'Передавайте комплект приглашённым друзьям. Он содержит только игровые доступы.\n'
        'Подробности: docs/network-play.md.\n', encoding='utf-8-sig')
    inventory = {path.relative_to(game).as_posix(): digest(path) for path in sorted(game.rglob('*')) if path.is_file()}
    (game / 'package-manifest.json').write_text(json.dumps({'files': inventory}, indent=2), encoding='utf-8')
    with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as packed:
        for path in sorted(game.rglob('*')):
            if path.is_file(): packed.write(path, args.name + '/' + path.relative_to(game).as_posix())
    restored = {}
    with zipfile.ZipFile(archive) as packed:
        assert packed.testzip() is None, 'ZIP CRC mismatch'
        for player in ('player-a', 'player-b'):
            packed.extractall(extraction / player)
            folder = extraction / player / args.name
            expected_names = set(inventory) | {'package-manifest.json'}
            assert {p.relative_to(folder).as_posix() for p in folder.rglob('*') if p.is_file()} == expected_names
            for name in expected_names: assert digest(folder / name) == digest(game / name), name
            restored[player] = str(folder)
    # Keep the ordinary current Release usable with the same complete bundle.
    for path in (game / 'online').rglob('*'):
        if path.is_file(): copy(path, release / path.relative_to(game))
    for name in ('network-play.md', 'network-latency.md'):
        copy(game / 'docs' / name, release / 'docs' / name)
    report = {'archive': str(archive), 'bytes': archive.stat().st_size, 'sha256': digest(archive),
              'files': len(inventory) + 1, 'same_archive_for_every_player': True,
              'openssh_version': runtime['version'], 'extracted': restored,
              'release_directory': str(release), 'runtime_manifest': runtime}
    (destination / 'package-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps({key: value for key, value in report.items() if key != 'runtime_manifest'}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
