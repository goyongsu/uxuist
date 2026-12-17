#!/usr/bin/env python3
"""Install an unmodified watchOS .app using Apple's CoreDevice tooling."""
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unicodedata
import zipfile

MAX_BYTES = 2 * 1024**3
MAX_ENTRIES = 100_000
ROOT_RE = re.compile(r"Payload/[^/]+\.app(?:/Watch/[^/]+\.app)?")
ID_RE = re.compile(r"[a-fA-F0-9-]{20,64}")
XCRUN = "/usr/bin/xcrun"


def normalized(name):
    return unicodedata.normalize("NFD", name).casefold()


def parts(name):
    path = name.rstrip("/").split("/")
    if not path or any(p in ("", ".", "..") or "\\" in p or
                       any(ord(c) < 32 or ord(c) == 127 for c in p) for p in path):
        raise ValueError("Небезопасный путь внутри IPA.")
    return path


def is_watch(info):
    platforms = info.get("CFBundleSupportedPlatforms", [])
    if not isinstance(platforms, list):
        platforms = []
    values = {str(x).lower() for x in platforms + [info.get("DTPlatformName", "")]}
    if "watchos" in values:
        return True
    if values - {""}:
        return False
    return (info.get("WKApplication") is True or info.get("WKWatchKitApp") is True
            or 4 in (info.get("UIDeviceFamily") or []))


def extract_watch(ipa, root, bundle, destination):
    """Only copy the selected Watch bundle, keeping bytes and executable bits."""
    if not ROOT_RE.fullmatch(root):
        raise ValueError("Выбранный путь не является Watch-компонентом IPA.")
    parts(root)
    destination = Path(destination)
    prefix = root + "/"
    with zipfile.ZipFile(ipa) as z:
        entries = z.infolist()
        if len(entries) > MAX_ENTRIES:
            raise ValueError("Слишком много файлов в IPA.")
        matches = [e for e in entries if e.filename.startswith(prefix)]
        # A ZIP may spell the bundle directory differently on case-insensitive macOS.
        if any(normalized(e.filename).startswith(normalized(prefix)) and
               not e.filename.startswith(prefix) for e in entries):
            raise ValueError("Неоднозначное имя Watch-компонента.")
        if not matches or sum(e.file_size for e in matches) > MAX_BYTES:
            raise ValueError("Watch-компонент отсутствует или слишком велик.")
        paths, spelled = {}, {}
        for e in matches:
            if e.filename == prefix and e.is_dir():
                continue
            rel = e.filename[len(prefix):]
            components = parts(rel)
            path = "/".join(components)
            key = normalized(path)
            if key in paths:
                raise ValueError("Повторяющийся путь внутри Watch-компонента.")
            mode = e.external_attr >> 16
            kind = stat.S_IFMT(mode)
            if kind not in (0, stat.S_IFREG, stat.S_IFDIR) or (kind == stat.S_IFDIR and not e.is_dir()) or (kind == stat.S_IFREG and e.is_dir()):
                raise ValueError("Ссылки и специальные файлы внутри Watch-компонента не поддерживаются.")
            if e.flag_bits & 1:
                raise ValueError("ZIP защищён паролем.")
            for i in range(1, len(components) + 1):
                partial = "/".join(components[:i])
                if spelled.setdefault(normalized(partial), partial) != partial:
                    raise ValueError("Неоднозначные имена файлов внутри Watch-компонента.")
            paths[key] = (components, e, mode)
        for components, _, _ in paths.values():
            for i in range(1, len(components)):
                ancestor = paths.get(normalized("/".join(components[:i])))
                if ancestor and not ancestor[1].is_dir():
                    raise ValueError("Файл используется как каталог внутри IPA.")
        info_entry = paths.get(normalized("Info.plist"))
        if not info_entry or info_entry[0] != ["Info.plist"] or info_entry[1].is_dir() or info_entry[1].file_size > 2 * 1024**2:
            raise ValueError("Не найден корректный Info.plist Watch-приложения.")
        info = plistlib.loads(z.read(info_entry[1]))
        if not isinstance(info, dict) or not is_watch(info) or not bundle or info.get("CFBundleIdentifier") != bundle:
            raise ValueError("Платформа или Bundle ID компонента изменились; повтори проверку IPA.")
        executable = info.get("CFBundleExecutable")
        if not isinstance(executable, str) or "/" in executable or not executable or len(parts(executable)) != 1:
            raise ValueError("Некорректное имя исполняемого файла Watch.")
        executable_entry = paths.get(normalized(executable))
        if not executable_entry or executable_entry[0] != [executable] or executable_entry[1].is_dir() or not executable_entry[1].file_size:
            raise ValueError("В IPA нет исполняемого файла Watch-приложения.")
        if shutil.disk_usage(destination).free < sum(e.file_size for e in matches) + 32 * 1024**2:
            raise ValueError("Недостаточно свободного места для временного извлечения.")
        app = destination / root.rsplit("/", 1)[-1]
        app.mkdir(mode=0o700)
        for components, entry, mode in paths.values():
            target = app.joinpath(*components)
            if entry.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(entry) as src, target.open("xb") as dst:
                    shutil.copyfileobj(src, dst, length=1024**2)
                # Preserve executable bits; some ZIP creators omit POSIX permissions.
                os.chmod(target, 0o755 if (mode & 0o111 or components == [executable]) else 0o644)
        return app


def coredevice(args, timeout):
    with tempfile.TemporaryDirectory(prefix="uxuist-coredevice-") as tmp:
        result_path = Path(tmp) / "result.json"
        try:
            proc = subprocess.run([XCRUN, "devicectl", *args, "--timeout", str(timeout),
                                   "--json-output", str(result_path)],
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, errors="replace", timeout=timeout + 20)
        except subprocess.TimeoutExpired as e:
            raise RuntimeError("CoreDevice не ответил вовремя. Проверь устройство перед повтором.") from e
        except FileNotFoundError as e:
            raise RuntimeError("Для прямой установки нужен полный Xcode 15+ (devicectl).") from e
        if proc.returncode:
            detail = proc.stdout.strip()[-1800:]
            if any(s in detail.lower() for s in ("unable to find utility", "invalid developer directory", "requires xcode", "active developer path")):
                raise RuntimeError("Нужен полный Xcode с devicectl. Открой Xcode и выбери его в Settings → Locations → Command Line Tools.")
            if "fairplay" in proc.stdout.lower():
                raise RuntimeError("watchOS отклонила запуск из-за FairPlay. Если в IPA есть iPhone-часть, установи полный IPA на iPhone и дождись штатной передачи через Watch. Подпись и DRM не изменяются.\n" + detail)
            raise RuntimeError(f"CoreDevice отказал (код {proc.returncode}).\n{detail}")
        if not result_path.exists() or result_path.stat().st_size > 32 * 1024**2:
            raise RuntimeError("CoreDevice не вернул подтверждение в JSON. Проверь часы перед повтором.")
        data = json.loads(result_path.read_text(encoding="utf-8"))
        if data.get("info", {}).get("outcome") != "success" or not isinstance(data.get("result"), dict):
            raise RuntimeError("CoreDevice не подтвердил операцию. Проверь часы перед повтором.")
        return data["result"]


def parse_devices(result):
    if not isinstance(result.get("devices"), list):
        raise ValueError("Неизвестный формат списка устройств CoreDevice.")
    devices = []
    ids = set()
    for entry in result["devices"]:
        if not isinstance(entry, dict):
            continue
        props = entry.get("properties") or {}
        hardware = entry.get("hardwareProperties") or props
        device = entry.get("deviceProperties") or props
        connection = entry.get("connectionProperties") or props
        platform = str(hardware.get("platform", "")).lower()
        family = str(hardware.get("deviceType", "")).lower()
        product = str(hardware.get("productType", "")).lower()
        # Never route a Watch install to a phone or simulator.
        if platform not in ("watchos", "") or not (platform == "watchos" or family in ("applewatch", "watch") or product.startswith("watch")) or "simulator" in product:
            continue
        ident = entry.get("identifier")
        if not isinstance(ident, str) or not ID_RE.fullmatch(ident) or ident in ids:
            continue
        ids.add(ident)
        paired = str(connection.get("pairingState", "")).lower()
        if paired and paired != "paired":
            continue
        devices.append({"id": ident, "name": str(device.get("name") or "Apple Watch"),
                        "state": str(connection.get("tunnelState") or "unknown")})
    return devices


def devices():
    return parse_devices(coredevice(["list", "devices"], 30))


def install(ipa, root, bundle, target):
    if not any(d["id"] == target for d in devices()):
        raise RuntimeError("Выбранные Apple Watch не найдены в CoreDevice. Проверь пару с Xcode и обнови список часов.")
    with tempfile.TemporaryDirectory(prefix="uxuist-watch-") as tmp:
        app = extract_watch(ipa, root, bundle, tmp)
        result = coredevice(["device", "install", "app", "--device", target, str(app)], 240)
        installed = result.get("installedApplications", [])
        if (str(result.get("deviceIdentifier", "")).lower() != target.lower() or
                not isinstance(installed, list) or not any(isinstance(a, dict) and a.get("bundleID") == bundle for a in installed)):
            raise RuntimeError("CoreDevice вернул неполное подтверждение установки. Проверь часы перед повтором.")
    return {"bundle": bundle, "device": target}


def launch(bundle, target):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]{0,254}", bundle):
        raise ValueError("Некорректный Bundle ID Watch-приложения.")
    if not any(d["id"] == target for d in devices()):
        raise RuntimeError("Выбранные Apple Watch не найдены в CoreDevice. Обнови список часов.")
    coredevice(["device", "process", "launch", "--device", target, bundle], 60)
    # This only means that CoreDevice accepted the launch request.
    return {"bundle": bundle, "device": target}

def main():
    if sys.argv[1:] == ["devices"]:
        result = devices()
    elif len(sys.argv) == 6 and sys.argv[1] == "install":
        result = install(*sys.argv[2:])
    elif len(sys.argv) == 4 and sys.argv[1] == "launch":
        result = launch(*sys.argv[2:])
    else:
        raise ValueError("Некорректная команда Watch.")
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
