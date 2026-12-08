#!/usr/bin/python3

import fcntl
import json
import os
import plistlib
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from time import sleep
from zoneinfo import ZoneInfo


PROJECT = Path(__file__).resolve().with_name("Cadence.xcodeproj")
BUNDLE_ID = "cn.cadence.reader"
CACHE = Path.home() / "Library" / "Caches" / "Cadence续签"
DERIVED_DATA = CACHE / "DerivedData"
CHINA_TIME = ZoneInfo("Asia/Shanghai")


def announce(message):
    print(message, flush=True)


def run(args, log, env, failure, *, capture=False):
    log.write(f"\n$ {' '.join(map(str, args))}\n")
    log.flush()
    result = subprocess.run(args, env=env, capture_output=True)
    log.write(result.stderr.decode(errors="replace"))
    if not capture or result.returncode:
        log.write(result.stdout.decode(errors="replace"))
    log.flush()
    if result.returncode:
        raise RuntimeError(failure)
    return result.stdout


def device_key(identifier):
    return identifier.replace("-", "").casefold()


def find_iphone(log, env):
    # CoreDevice can report an idle tunnel even when an iPhone is connected by USB.
    for attempt in range(3):
        usb = run(
            ["/usr/sbin/ioreg", "-a", "-r", "-c", "IOUSBHostDevice", "-d", "1"],
            log, env, "无法读取 Mac 的 USB 设备。请重新插拔 iPhone。", capture=True,
        )
        attached = {device_key(device.get("USB Serial Number", "")) for device in plistlib.loads(usb)}
        attached.discard("")
        if attached:
            data = run(
                ["/usr/bin/xcrun", "devicectl", "list", "devices", "--quiet", "--timeout", "10", "--json-output", "-"],
                log, env, "Xcode 无法读取设备列表。请确认完整的 Xcode 已安装并完成首次启动。", capture=True,
            )
            devices = json.loads(data)["result"]["devices"]
            phones = []
            for device in devices:
                hardware = device["hardwareProperties"]
                if (
                    hardware.get("reality") == "physical"
                    and hardware.get("deviceType") == "iPhone"
                    and device_key(hardware.get("udid", "")) in attached
                ):
                    phones.append(device)
            if len(phones) > 1:
                raise RuntimeError("检测到多台 iPhone。请只保留要续签的那一台，再运行一次。")
            if phones and phones[0]["connectionProperties"].get("pairingState") == "paired":
                return phones[0]
        if attempt < 2:
            sleep(2)
    raise RuntimeError("未找到已配对的 USB iPhone。请插好数据线、解锁手机，如有提示请点「信任」，再运行一次。")


def resign(log):
    if not PROJECT.is_dir():
        raise RuntimeError("找不到 Cadence.xcodeproj。请把启动器放在 Cadence 工程的 ios 文件夹内，再创建桌面快捷方式。")
    env = os.environ.copy()
    standard_xcode = Path("/Applications/Xcode.app/Contents/Developer")
    if standard_xcode.is_dir():
        env["DEVELOPER_DIR"] = str(standard_xcode)

    announce("正在通过 USB 查找 iPhone…")
    device = find_iphone(log, env)
    hardware = device["hardwareProperties"]
    udid = hardware["udid"]
    announce(f"已找到 {hardware.get('marketingName', 'iPhone')}。正在构建和签名，请保持连接…")
    run(
        ["/usr/bin/xcodebuild", "-project", PROJECT, "-scheme", "Cadence", "-configuration", "Release",
         "-destination", f"id={udid}", "-derivedDataPath", DERIVED_DATA,
         "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration", "-quiet", "build"],
        log, env, "Xcode 构建或签名失败。若日志提示登录过期，请在 Xcode → Settings → Apple Accounts 重新登录。",
    )

    app = DERIVED_DATA / "Build" / "Products" / "Release-iphoneos" / "Cadence.app"
    with (app / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise RuntimeError("构建产物的 Bundle ID 与手机上的 Cadence 不一致，已停止安装。")
    run(
        ["/usr/bin/codesign", "--verify", "--deep", "--strict", app],
        log, env, "构建产物的签名未通过校验。",
    )
    profile = plistlib.loads(run(
        ["/usr/bin/security", "cms", "-D", "-i", app / "embedded.mobileprovision"],
        log, env, "无法读取签名描述文件。请检查 Xcode 中的自动签名设置。", capture=True,
    ))
    expires = profile["ExpirationDate"].replace(tzinfo=timezone.utc)
    if expires <= datetime.now(timezone.utc):
        raise RuntimeError("Xcode 返回的描述文件已经过期。请检查 Apple Account 登录状态后重试。")
    if device_key(udid) not in {device_key(value) for value in profile.get("ProvisionedDevices", [])}:
        raise RuntimeError("签名描述文件未包含这台 iPhone。请在 Xcode 中检查目标设备和签名团队。")

    announce("签名已通过校验，正在覆盖安装…")
    core_device = ["/usr/bin/xcrun", "devicectl", "device"]
    run(
        core_device + ["install", "app", "--device", udid, "--timeout", "60", app],
        log, env, "安装失败。请确认 iPhone 已解锁、开发者模式已启用、数据线仍连接。",
    )
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    announce(f"已签名并安装 Cadence {version}（构建 {build}）。")
    announce(f"签名描述文件有效至 {expires.astimezone(CHINA_TIME):%Y-%m-%d %H:%M}（北京时间）。")
    try:
        run(
            core_device + ["process", "launch", "--device", udid, "--timeout", "15", BUNDLE_ID],
            log, env, "自动打开失败。请解锁 iPhone 后点开「Cadence」。如系统要求信任开发者，请按提示操作。",
        )
    except RuntimeError as error:
        announce(str(error))
    else:
        announce("已在 iPhone 上打开 Cadence。")


def main():
    os.umask(0o077)
    CACHE.mkdir(parents=True, exist_ok=True)
    with (CACHE / "运行锁").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            announce("Cadence续签正在另一个窗口运行，请查看那个窗口。")
            return 1
        log_path = CACHE / "最近一次运行.log"
        with log_path.open("w", encoding="utf-8") as log:
            try:
                resign(log)
            except (RuntimeError, ValueError, KeyError, OSError) as error:
                announce(f"续签未完成。{error}")
                return 1
            finally:
                announce(f"运行日志：{log_path}")
    return 0


if __name__ == "__main__":
    try:
        status = main()
    except KeyboardInterrupt:
        announce("已停止运行。")
        status = 130
    if sys.stdin.isatty() and sys.stdout.isatty():
        try:
            input("按回车退出。")
        except (EOFError, KeyboardInterrupt):
            pass
    sys.exit(status)
