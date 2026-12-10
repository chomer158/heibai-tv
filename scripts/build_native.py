import argparse
import os
import platform
import shutil
import subprocess
from pathlib import Path

from app_build import app, prepare_bundled_modules

# Go 原生层混淆器版本。garble v0.18 要求 Go 1.27，项目用的是 1.26.x，固定 v0.17.0。
GARBLE_VERSION = 'v0.17.0'

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--platform', choices=['android', 'windows', 'darwin', 'linux'], required=True)
parser.add_argument('--abi', action='append', choices=['arm64-v8a', 'armeabi-v7a', 'x86_64'])
parser.add_argument('--bundle', action='append', default=[], help='内置模块目录，可多次指定；也可用逗号分隔写在环境变量 BUNDLED_MODULES 里')
options = parser.parse_args()
prepare_bundled_modules(options.bundle)

environment = os.environ.copy()
environment.setdefault('GOPROXY', 'https://goproxy.cn,direct')
environment.setdefault('GOSUMDB', 'off')
environment['CGO_ENABLED'] = '1'
go = shutil.which('go')
if not go:
    raise SystemExit('请先安装 Go 1.24.1 或更新版本。')
bootstrap_env = environment.copy()
bootstrap_env['GOSUMDB'] = os.environ.get('GOSUMDB', 'sum.golang.org')
if bootstrap_env['GOSUMDB'] == 'off':
    bootstrap_env['GOSUMDB'] = 'sum.golang.org'
toolchain_root = subprocess.check_output([go, 'env', 'GOROOT'], cwd=root / 'native',
    env=bootstrap_env, text=True).strip()
go = str(Path(toolchain_root) / 'bin' / ('go.exe' if platform.system() == 'Windows' else 'go'))


def resolve_garble(go_binary):
    """返回 garble 可执行文件；GARBLE=0 关闭，GARBLE=1 时没装就装到 build/garble-bin。"""
    mode = (os.environ.get('GARBLE', '') or '').strip().lower()
    if mode in ('0', 'false', 'off', 'no', 'none'):
        return None
    existing = shutil.which('garble')
    if existing:
        return existing
    if mode not in ('1', 'true', 'yes', 'on', 'force'):
        return None
    bin_directory = root / 'build' / 'garble-bin'
    bin_directory.mkdir(parents=True, exist_ok=True)
    install_env = environment.copy()
    install_env['GOBIN'] = str(bin_directory)
    print('Installing garble ' + GARBLE_VERSION, flush=True)
    subprocess.run([go_binary, 'install', 'mvdan.cc/garble@' + GARBLE_VERSION],
                   cwd=root / 'native', env=install_env, check=True)
    executable = bin_directory / ('garble.exe' if platform.system() == 'Windows' else 'garble')
    if not executable.exists():
        raise SystemExit('garble 安装后找不到可执行文件：' + str(executable))
    return str(executable)


garble = resolve_garble(go)


def build(goos, architecture, compiler, output, extra=None):
    output.parent.mkdir(parents=True, exist_ok=True)
    build_env = environment.copy()
    build_env.update(GOOS=goos, GOARCH=architecture, CC=str(compiler))
    if extra:
        build_env.update(extra)
    builder = [garble] if garble else [go]
    print('Building ' + str(output.relative_to(root)) + (' (garble)' if garble else ''), flush=True)
    subprocess.run([*builder, 'build', '-trimpath', '-buildmode=c-shared',
                    *app.go_arguments, '-o', str(output), './bridge'],
                   cwd=root / 'native', env=build_env, check=True)

if options.platform == 'android':
    sdk = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
    if not sdk:
        raise SystemExit('请设置 ANDROID_HOME 为 Android SDK 目录。')
    ndk = Path(os.environ.get('ANDROID_NDK_HOME', Path(sdk) / 'ndk' / '28.2.13676358'))
    host = {'Darwin': 'darwin-x86_64', 'Linux': 'linux-x86_64', 'Windows': 'windows-x86_64'}[platform.system()]
    compilers = ndk / 'toolchains' / 'llvm' / 'prebuilt' / host / 'bin'
    mappings = {
        'arm64-v8a': ('arm64', 'aarch64-linux-android24-clang'),
        'armeabi-v7a': ('arm', 'armv7a-linux-androideabi24-clang'),
        'x86_64': ('amd64', 'x86_64-linux-android24-clang'),
    }
    for abi in options.abi or list(mappings):
        architecture, name = mappings[abi]
        compiler = compilers / (name + ('.cmd' if platform.system() == 'Windows' else ''))
        if not compiler.exists():
            raise SystemExit('缺少 Android NDK 编译器：' + str(compiler))
        output = root / 'android' / 'app' / 'src' / 'main' / 'jniLibs' / abi / 'libduanju_core.so'
        extra = {'CGO_LDFLAGS': '-Wl,-z,max-page-size=16384'}
        if architecture == 'arm':
            extra['GOARM'] = '7'
        build('android', architecture, compiler, output, extra)
elif options.platform == 'windows':
    compiler = shutil.which('x86_64-w64-mingw32-gcc') or (shutil.which('gcc') if platform.system() == 'Windows' else None)
    if not compiler:
        raise SystemExit('请安装 MinGW-w64，并将其 bin 目录加入 PATH。')
    build('windows', 'amd64', compiler, root / 'windows' / 'runner' / 'duanju_core.dll',
          {'CGO_LDFLAGS': '-static-libgcc'})
elif options.platform == 'linux':
    if platform.system() != 'Linux':
        raise SystemExit('Linux 核心需要在 Linux 上构建。')
    compiler = shutil.which('gcc') or shutil.which('clang')
    if not compiler:
        raise SystemExit('请先安装 gcc 或 clang。')
    machine = platform.machine().lower()
    architecture = {'x86_64': 'amd64', 'amd64': 'amd64', 'aarch64': 'arm64', 'arm64': 'arm64'}.get(machine)
    if not architecture:
        raise SystemExit('不支持的 Linux 架构：' + machine)
    build('linux', architecture, compiler, root / 'linux' / 'runner' / 'libduanju_core.so')
else:
    if platform.system() != 'Darwin':
        raise SystemExit('macOS 核心需要在 macOS 上构建。')
    compiler = shutil.which('clang')
    if not compiler:
        raise SystemExit('需要安装 Xcode Command Line Tools。')
    output = root / 'macos' / 'DuanjuCore' / 'libDuanjuCore.a'
    slices = []
    for architecture, triple in [('arm64', 'arm64-apple-macos12.0'), ('amd64', 'x86_64-apple-macos12.0')]:
        library = root / 'native' / 'build' / 'macos' / architecture / 'libDuanjuCore.a'
        library.parent.mkdir(parents=True, exist_ok=True)
        print('Building ' + str(library.relative_to(root)), flush=True)
        build_env = environment | {'GOOS': 'darwin', 'GOARCH': architecture, 'CC': str(compiler),
                                   'CGO_CFLAGS': '-target ' + triple, 'CGO_LDFLAGS': '-target ' + triple}
        builder = [garble] if garble else [go]
        subprocess.run([*builder, 'build', '-trimpath', '-buildmode=c-archive',
                        *app.go_arguments, '-o', str(library), './bridge'],
                       cwd=root / 'native', env=build_env, check=True)
        slices.append(str(library))
    subprocess.run(['lipo', '-create', *slices, '-output', str(output)], check=True)
