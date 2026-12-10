import hashlib
import json
import os
import shutil
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUNDLED_DIRECTORY = ROOT / 'native' / 'core' / 'bundled'
MODULE_FILES = ('manifest.json', 'main.js')
ENVIRONMENT_DEFINES = [
    'PROJECT_URL',
    'TELEGRAM_GROUP_URL',
    'TELEGRAM_CHANNEL_URL',
    'BUILD_CHANNEL',
    'SIGNING_CERT_SHA256',
]
SYMBOLS_DIRECTORY = ROOT / 'build' / 'symbols'


class AppBuild:
    slug = 'guoapp'
    package_slug = 'duanju'
    display_name = '黑白短剧库'

    @property
    def bundle_identifier(self):
        return os.environ.get('PACKAGE_NAME', '').strip() or 'com.guoapp.app'

    @property
    def package_version_suffix(self):
        return os.environ.get('PACKAGE_VERSION_SUFFIX', '').strip()

    @property
    def flutter_arguments(self):
        # Dart 代码混淆：符号名替换成短名，并单独导出符号表（符号表只留在构建机，
        # 不随安装包分发，也不上传公开仓库）。逆向后 libapp.so 里只剩无意义的短名。
        arguments = [
            '--obfuscate',
            '--split-debug-info=' + SYMBOLS_DIRECTORY.as_posix(),
        ]
        for name in ENVIRONMENT_DEFINES:
            value = os.environ.get(name, '').strip()
            if name == 'SIGNING_CERT_SHA256':
                # 统一成小写、去掉冒号，App 里直接逐字比对。
                value = value.replace(':', '').replace(' ', '').lower()
            if value:
                arguments.append(f'--dart-define={name}={value}')
        return arguments

    @property
    def go_arguments(self):
        return ['-ldflags=' + self.linker_flags]

    @property
    def linker_flags(self):
        flags = '-s -w'
        cert = (os.environ.get('SIGNING_CERT_SHA256', '') or '').strip()
        cert = cert.replace(':', '').replace(' ', '').lower()
        if cert:
            flags += ' -X duanjuapp/native/core.nativeExpectedCert=' + cert
        update_server = os.environ.get('UPDATE_SERVER_URL', '').strip()
        if update_server:
            flags += ' -X duanjuapp/native/core.nativeUpdateServer=' + update_server
        module_update_server = os.environ.get('MODULE_UPDATE_URL', '').strip() or 'https://sites.zhelishijibabangdeshequ.app'
        if module_update_server:
            flags += ' -X duanjuapp/native/core.nativeModuleUpdateServer=' + module_update_server
        module_public_key = os.environ.get('MODULE_UPDATE_PUBLIC_KEY', '').strip() or 'jJhUkSiMGt5zDTLmNnp5tVH1UEJIfyDrBywWj11nc38='
        if module_public_key:
            flags += ' -X duanjuapp/native/core.nativeModuleUpdatePublicKey=' + module_public_key
        project = os.environ.get('PROJECT_URL', '').strip()
        if project:
            flags += ' -X duanjuapp/native/core.nativeProjectURL=' + project
        return flags


app = AppBuild()


def _compress_bundled_modules():
    return os.environ.get('BUNDLE_COMPRESS', '').strip().lower() in {'1', 'true', 'yes', 'on'}


def prepare_bundled_modules(extra=()):
    BUNDLED_DIRECTORY.mkdir(parents=True, exist_ok=True)
    for child in BUNDLED_DIRECTORY.iterdir():
        if child.name != '.gitkeep':
            if child.is_dir():
                shutil.rmtree(child)
            else:
                child.unlink()
    for item in [*os.environ.get('BUNDLED_MODULES', '').split(','), *extra]:
        if not item.strip():
            continue
        source = Path(item.strip())
        if not source.is_absolute():
            source = ROOT / source
        missing = [name for name in MODULE_FILES if not (source / name).is_file()]
        if missing:
            raise SystemExit(f'内置模块 {source} 缺少 {"、".join(missing)}')
        manifest = json.loads((source / 'manifest.json').read_text(encoding='utf-8'))
        target = BUNDLED_DIRECTORY / manifest['id']
        target.mkdir()
        for name in MODULE_FILES:
            shutil.copy2(source / name, target / name)
        if _compress_bundled_modules():
            entry = target / 'main.js'
            code = entry.read_bytes()
            manifest_file = target / 'manifest.json'
            data = json.loads(manifest_file.read_text(encoding='utf-8'))
            data['sha256'] = hashlib.sha256(code).hexdigest()
            manifest_file.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
            entry.write_bytes(zlib.compress(code, 9))
            entry.rename(target / 'main.js.z')
        print(f'内置模块：{manifest["id"]} {manifest.get("version", "")}', flush=True)
