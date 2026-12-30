"""Codex Whale Ink 用户级安装器。通过 launchd 运行本地编译的助手。"""
import argparse
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
LABEL = "io.github.draw0738-maker.codex-whale-ink"
DOMAIN = "gui/" + str(os.getuid())
SERVICE = DOMAIN + "/" + LABEL
FILMS = [n + "." + ext for n in ("Day", "Night") for ext in ("png", "mp4", "webp")]


def run(*args):
    subprocess.run(args, check=True)


def present(path):
    return path.exists() or path.is_symlink()


def loaded():
    return subprocess.run(["/bin/launchctl", "print", SERVICE],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def paths(home):
    lib = home / "Library"
    return (lib / "Application Support/CodexWhaleInk",
            lib / "LaunchAgents" / (LABEL + ".plist"))


def spec(base):
    return dict(Label=LABEL, ProgramArguments=[str(base / "WhaleCurtain")],
                RunAtLoad=True, KeepAlive={"SuccessfulExit": False},
                LimitLoadToSessionType="Aqua", ThrottleInterval=15, Umask=0o077,
                StandardOutPath=str(base / "events.log"),
                StandardErrorPath=str(base / "errors.log"))


def stage(home, style="reading"):
    base, agent = paths(home)
    if present(base) or present(agent):
        raise RuntimeError("安装位置已有文件。请先检查已有安装，程序不会覆盖。")
    base.parent.mkdir(parents=True, exist_ok=True)
    agent.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base.parent) as work:
        payload = Path(work) / "payload"
        media = payload / "films-v6"
        media.mkdir(parents=True)
        for name in FILMS:
            shutil.copyfile(ROOT / "films" / name, media / name)
        shutil.copyfile(ROOT / ".build/WhaleCurtain", payload / "WhaleCurtain")
        (payload / "WhaleCurtain").chmod(0o700)
        run("/usr/bin/codesign", "--verify", "--strict", payload / "WhaleCurtain")
        (payload / "owner").write_text(LABEL)
        (payload / "appearance-style").write_text(style + "\n")
        with agent.open("xb") as out:
            plistlib.dump(spec(base), out)
        try:
            if present(base):
                raise RuntimeError("目标路径已存在，已停止。")
            payload.rename(base)
        except BaseException:
            agent.unlink()
            raise
    return base, agent


def archive(home):
    base, agent = paths(home)
    if (base.is_symlink() or agent.is_symlink() or not base.is_dir() or
            not agent.is_file() or (base / "owner").read_text() != LABEL or
            plistlib.loads(agent.read_bytes()) != spec(base)):
        raise RuntimeError("未找到匹配的安装，保留现有文件。")
    saved = Path(tempfile.mkdtemp(prefix="WhaleInk-backup-", dir=base.parent))
    agent.rename(saved / agent.name)
    try:
        base.rename(saved / base.name)
    except BaseException:
        (saved / agent.name).rename(agent)
        raise
    return saved


def verify_install(home):
    base, agent = paths(home)
    run("/usr/bin/plutil", "-lint", agent)
    assert plistlib.loads(agent.read_bytes()) == spec(base)
    for name in FILMS:
        assert (base / "films-v6" / name).read_bytes() == (ROOT / "films" / name).read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["install", "check", "uninstall", "status"])
    parser.add_argument("--style", choices=["reading", "illustration"], help="安装时选择壁纸效果，默认 reading")
    args = parser.parse_args()
    action = args.action
    if args.style and action != "install":
        parser.error("--style 仅用于 install，使用中请点菜单栏波浪图标。")
    if sys.platform != "darwin" or os.getuid() == 0:
        raise RuntimeError("请在 macOS 中用普通用户运行，不要使用 sudo。")
    os.umask(0o077)
    home = Path.home()
    base, agent = paths(home)
    if action == "status":
        print("服务已载入" if loaded() else "服务未载入")
        print("安装目录", base, "存在" if base.is_dir() else "不存在")
        if base.is_dir():
            preference = base / "appearance-style"
            rich = preference.is_file() and preference.read_bytes().strip() == b"illustration"
            print("聊天壁纸", "插画版" if rich else "阅读版")
            for mode, label in (("reading", "阅读版"), ("illustration", "插画版")):
                try:
                    strength = int((base / ("opacity-" + mode)).read_text().strip())
                except (OSError, ValueError):
                    strength = 100
                if not 0 <= strength <= 150:
                    strength = 100
                print(label + "壁纸浓度", f"{strength / 100:.2f}×")
            web = base / "web-wallpaper"
            print("网页与子智能体透出壁纸", "开启" if web.is_file() and web.read_bytes() == b"on\n" else "关闭")
        return
    if action == "uninstall":
        if loaded():
            run("/bin/launchctl", "bootout", SERVICE)
        print("已停用，文件已备份到", archive(home))
        return
    if action == "install":
        if loaded() or present(agent) or present(base):
            raise RuntimeError("已存在同名安装，请检查 status 或先卸载旧版本。")
        if (home / "Library/Application Support/WhaleInk/WhaleCurtain").exists():
            raise RuntimeError("检测到旧版 WhaleCurtain，避免同时加载两个助手，已停止安装。")
    run("/bin/bash", ROOT / "build.sh")
    if action == "check":
        with tempfile.TemporaryDirectory() as work:
            sandbox = Path(work)
            stage(sandbox)
            verify_install(sandbox)
            preference = paths(sandbox)[0] / "appearance-style"
            assert preference.read_text().strip() == "reading"
            try:
                stage(sandbox)
            except RuntimeError:
                pass
            else:
                raise RuntimeError("重复安装保护未生效")
            archive(sandbox)
            assert not any(present(p) for p in paths(sandbox))
            stage(sandbox, "illustration")
            verify_install(sandbox)
            assert preference.read_text().strip() == "illustration"
            saved = archive(sandbox)
            assert (saved / preference.parent.name / preference.name).read_text().strip() == "illustration"
            assert not any(present(p) for p in paths(sandbox))
        print("两种效果隔离安装、重复安装保护、归档测试通过。未加载登录项。")
        return
    stage(home, args.style or "reading")
    started = False
    try:
        verify_install(home)
        run("/bin/launchctl", "bootstrap", DOMAIN, agent)
        started = True
        log = base / "events.log"
        for _ in range(80):
            if log.exists() and "ready v6.6.12-opacity" in log.read_text() and loaded():
                print("已安装。完全退出 Codex 后，从原图标打开。点菜单栏波浪图标可切换阅读版和插画版。")
                return
            time.sleep(0.2)
        raise RuntimeError("未收到启动确认，请检查登录项和日志。")
    except BaseException:
        if started and loaded():
            run("/bin/launchctl", "bootout", SERVICE)
        print("安装未完成，文件已归档到", archive(home))
        raise


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
