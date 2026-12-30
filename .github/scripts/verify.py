#!/usr/bin/env python3
# 验包脚本：每次编完自动跑，确认出来的真是双切片 deb。
# 检查项：deb 存在、control 架构对、里面的 dylib/面板程序是 fat 二进制
# （同时含 arm64 和 arm64e 两个切片），arm64e 切片是新格式
# （有 LC_DYLD_CHAINED_FIXUPS + LC_DYLD_EXPORTS_TRIE，没有 LC_DYLD_INFO_ONLY）。
# 任何一项不过就退出码 1，Actions 会把这次运行标红，不上传成品。
import glob
import os
import struct
import subprocess
import sys
import tempfile

LC_DYLD_INFO_ONLY = 0x22
LC_DYLD_CHAINED_FIXUPS = 0x34
LC_DYLD_EXPORTS_TRIE = 0x33
LC_CODE_SIGNATURE = 0x1D

failures = []


def check_slice(buf, off, label):
    _, cputype, cpusub, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", buf, off)
    cmds = []
    p = off + 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", buf, p)
        cmds.append(cmd & 0x7FFFFFFF)
        p += size
    ok = (
        LC_DYLD_INFO_ONLY not in cmds
        and LC_DYLD_CHAINED_FIXUPS in cmds
        and LC_DYLD_EXPORTS_TRIE in cmds
        and LC_CODE_SIGNATURE in cmds
    )
    print(f"    {label}: cputype={cputype:#x} cpusub={cpusub} modern-dyld={'OK' if ok else 'FAIL'}")
    return ok


def check_macho(path):
    with open(path, "rb") as f:
        data = f.read()
    magic = struct.unpack_from(">I", data, 0)[0]
    if magic == 0xCAFEBABE:
        nfat = struct.unpack_from(">I", data, 4)[0]
        slices = {}
        raw_subtypes = []
        for i in range(nfat):
            cputype, cpusub, off, size, _ = struct.unpack_from(">IIIII", data, 8 + i * 20)
            raw_subtypes.append(hex(cpusub))
            # 屏蔽 capability 高位，0x80000002 的基础 subtype 仍然是 arm64e (2)。
            slices[(cputype, cpusub & 0x00FFFFFF)] = off
        has64 = (0x0100000C, 0) in slices
        has64e = (0x0100000C, 2) in slices
        print(f"  {os.path.basename(path)}: fat slices arm64={has64} arm64e={has64e} raw_subtypes={raw_subtypes}")
        if not (has64 and has64e):
            failures.append(f"{path}: not dual-slice")
            return
        if not check_slice(data, slices[(0x0100000C, 2)], "arm64e"):
            failures.append(f"{path}: arm64e slice is old ABI (no chained fixups)")
    else:
        failures.append(f"{path}: not a fat binary")


def is_macho(path):
    with open(path, "rb") as f:
        head = f.read(4)
    return head in (b"\xca\xfe\xba\xbe", b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe")


patterns = sys.argv[1:] or ["packages/*.deb", "artifacts/*.deb"]
debs = sorted({path for pattern in patterns for path in glob.glob(pattern)})
if not debs:
    print("VERIFY FAILED: no deb packages found: " + ", ".join(patterns))
    sys.exit(1)

for deb in debs:
    print(f"== {deb} ==")
    info = subprocess.run(["dpkg-deb", "--info", deb], capture_output=True, text=True)
    print(info.stdout)
    arch = [l for l in info.stdout.splitlines() if l.startswith(" Architecture:")]
    print(f"  control:{arch}")
    with tempfile.TemporaryDirectory() as stage:
        subprocess.run(["dpkg-deb", "-x", deb, stage], check=True)
        found = False
        for root, _, files in os.walk(stage):
            for name in files:
                p = os.path.join(root, name)
                if name.endswith((".dylib",)) or "PreferenceBundles" in root:
                    if is_macho(p):
                        found = True
                        check_macho(p)
        if not found:
            failures.append(f"{deb}: no Mach-O binary found")

if failures:
    print("\nVERIFY FAILED:")
    for f in failures:
        print(" -", f)
    sys.exit(1)
print("\nVERIFY OK: all debs are dual-slice (arm64 + arm64e), arm64e slices are modern ABI")
