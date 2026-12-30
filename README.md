# iOS 越狱插件模板（roothide / rootless 通用）

一套**已验证可用**的越狱插件骨架：点击类功能 + 设置面板 + 双架构自动打包。
照抄自实际发布成功的插件结构，新插件从这套模板起步可**跳过常见试错，1 版出可用 deb**。

> 来源：StatusBarCalendar v1.0.4（经 iPhone 12 Pro / iOS 16.6 / roothide 实测面板可用）。

---

## 🔄 2026-12-30 完善记录

这次完善没动模板的核心结构（macOS + Theos + iPhoneOS14.5 SDK + TweakInject，都是已验证的），只补了 4 个缺口：

1. **排队**：加了 `concurrency` + `cancel-in-progress`——同一个分支同时只跑一次构建，新 push 会取消前面排队/在跑的旧构建，只编最新代码，连续 push 不会堆起来
2. **验包门**：新增 `.github/scripts/verify.py`，打包完、发 Release **之前**自动跑：两个 deb 都在、control 架构和文件名一致、dylib 和面板程序都是 FAT 双切片、arm64e 切片是新格式（chained fixups，没有旧的 `LC_DYLD_INFO_ONLY`）、没有 load-time 的 libsubstrate/libroothide 链接。任何一项不过就标红，Release 不发，你下载到的只能是通过验证的包
3. **省分钟数**：`paths-ignore: ['**.md']`（只改文档不触发构建）+ `timeout-minutes: 30`（防跑死一直烧 macOS 分钟数，macOS 跑 1 分钟扣 10 分钟额度）
4. **`Installed-Size` 重算**：打包时按实际内容重算，不再用 control 里写死的 128

验证过：`verify.py` 在已验证的 ZiggyDiag 1.0.3 双包上跑出 VERIFY OK；在 MusicNotes 2.0.0 上正确报出服务端 dylib 的 load-time libsubstrate 链接（已知风险点，见上）。

---

## ⚡ 快速开始（3 步出 deb）

1. **改名**：全局替换 `MyTweak` → 你的插件名（如 `CoolTweak`），`com.example` → 你的域名（如 `com.yourname`）
2. **改功能**：编辑 `Sources/Tweak.m`（hook 逻辑）和 `layout/.../Root.plist`（面板项）
3. **推 GitHub**：推到你的**公开**仓库 → Actions 自动构建 → Release 下载 deb

---

## 📋 必改清单

| 文件 | 要改什么 |
|---|---|
| **全局** | `MyTweak` → 你的插件名；`com.example` → 你的域名 |
| `control` | `Name` / `Version` / `Description` |
| `Sources/Tweak.m` | 你的 hook 逻辑（模板给了 `UIApplication sendEvent:` + `UIWindow sendEvent:` 双 hook 示例） |
| `Sources/RootListController.m` | 面板控制器（一般不用改，改 Root.plist 即可） |
| `layout/.../MyTweakPrefs.bundle/Root.plist` | 面板开关/设置项 |
| `MyTweak.plist` | Filter（注入范围，见下） |
| 目录/文件名 | `MyTweakPrefs.bundle`、`MyTweakEntry.plist`、`MyTweak.plist` 同步改名 |

---

## 🏗️ 构建管线（已验证，别乱改）

- **Theos + iPhoneOS14.5.sdk**（`Preferences.tbd` 只在 14.5 SDK 有，新 Xcode SDK 链不了 Preferences）
- **runs-on: macos-latest**（⚠️ `macos-14` 当前会被秒取消，不是失败是被取消）
- **make 处必须 `set -o pipefail`**，否则编译错误被 `tee` 吞掉误判成功
- 显式链接 Preferences：`MyTweakPrefs_PRIVATE_FRAMEWORKS = Preferences` + `LDFLAGS = -F$(TARGET_PRIVATE_FRAMEWORK_PATH)`
- 双架构 `arm64 + arm64e`，每个切片单独 `ldid -S` 重签再合并 FAT
- 打包后自动 `plutil`/`otool` 校验面板主类、Preferences 链接、图标

---

## 📦 安装说明

| 越狱类型 | 装哪个包 |
|---|---|
| **roothide**（RootHide/Relaxin，如 iPhone 12 Pro iOS 16.6） | `iphoneos-arm64e.deb` |
| rootless（Dopamine/palera1n 等） | `iphoneos-arm64.deb` |

装完**注销（respring）**生效。

---

## ⚠️ 常见坑（都是实战踩出来的，务必避开）

### 注入（最容易全盘失败的点）
- dylib 必须装到 **`usr/lib/TweakInject/<Name>.dylib`** —— ellekit 只扫这个目录，装到老 `MobileSubstrate/DynamicLibraries/` **完全不注入**（功能静默失效）
- Filter 只用 **`Bundles`**：
  - 全局注入 → `com.apple.UIKit`
  - 只锁桌面 → `com.apple.springboard`
  - ⚠️ **不支持** `Mode=AnyApplication` 和 `Executables`（ellekit 实测不注入）

### 架构
- arm64e 设备（A12+）的「设置」进程跑 arm64e → **面板 bundle 可执行文件和 dylib 都必须 FAT arm64+arm64e**，纯 arm64 加载会报「已损坏或丢失必要的资源」闪退

### 设置面板（别猜私有 API）
- 用标准 `PSListController` 结构：`#import <Preferences/Preferences.h>` + 继承 `PSListController` + `- (id)specifiers` 用 `_specifiers` 缓存 + `viewDidLoad` 只调 `[super viewDidLoad]`
- ⚠️ **不要**自造 `PSSpecifier`、不要返回空 `specifiers`、不要自建 table —— 会各种崩溃（未识别选择器 / 数组越界 / ivar 偏移错位）
- PreferenceLoader 入口必须：`cell=PSLinkCell`、`isController=true`、`detail` == bundle 的 `NSPrincipalClass`

### 红线（违反会搞坏手机 / 静默失效）
- ❌ 绝不 hook `becomeFirstResponder` / `resignFirstResponder` / `canBecomeFirstResponder`（黑屏重启循环）
  - 出包前：`strings <dylib> | grep -c becomeFirstResponder` 必须为 0
- ❌ 改 Mach-O `__TEXT` 段后必须 `ldid -S` 重签
- ✅ 改 Mach-O 字节默认改 `__DATA` / `__DATA_CONST`

---

## 🔍 出包前自检

```bash
# 架构（roothide 要 arm64e）
dpkg-deb -e xx.deb DEBIAN && grep Architecture DEBIAN/control
# rootfs 前缀（rootless/roothide 应为 0）
dpkg-deb -c xx.deb | grep -c rootfs
# FAT 双架构
file <dylib> <pane>
# 图标 29/58/87
sips -g pixelWidth -g pixelHeight <bundle>/icon*.png
# 红线
strings <dylib> | grep -c becomeFirstResponder   # 必须 0
```

---

## 📁 目录结构

```
Sources/Tweak.m                  hook 逻辑（改这里）
Sources/RootListController.m     面板控制器（一般不改）
Sources/MinisDiagnostics.{h,m}   诊断日志（面板「复制诊断日志」用）
Makefile                         Theos 构建（双架构 + 显式链 Preferences）
control                          包信息
MyTweak.plist                    Filter（注入范围）
layout/
  DEBIAN/{preinst,postinst}      安装脚本
  Library/PreferenceBundles/MyTweakPrefs.bundle/   面板 bundle
  Library/PreferenceLoader/Preferences/MyTweakEntry.plist  面板入口
.github/workflows/build.yml      GitHub Actions 自动构建
```

---

## ❓ 不生效怎么排查

1. 面板能开但功能不触发 → 大概率 dylib 没注入（查是否在 `usr/lib/TweakInject/`、Filter 是否 `Bundles`）
2. 点面板闪退 → 查架构是否 FAT arm64+arm64e、面板是否标准 PSListController 结构
3. 构建失败看不到错误 → 查 workflow 是否 `set -o pipefail`、是否把错误输出成 `::error::` annotation
4. 面板有「复制诊断日志」按钮（MinisDiagnostics），出问题点它把日志发人排查
