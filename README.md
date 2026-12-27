# MiaoDesk · 妙连

面向 macOS、Windows、iOS 和 Android 的远程桌面客户端。仅在获得设备所有者授权后连接。

[下载安装包](https://github.com/aluvien/MiaoDesk/releases/latest) · [开源声明](NOTICE.md) · [GNU AGPL v3 全文](LICENCE) · [原项目说明](README.upstream.md)

这是基于 [RustDesk](https://github.com/rustdesk/rustdesk) 的独立修改版本。版权归原作者和各自贡献者所有。修改于 2026-12-12，涉及界面、图标、远程会话、壁纸、采集和发行更新。软件不提供担保。请勿向他人透露远程验证码。

## 构建和源代码

按发行标签递归克隆，或解压发行页中包含子模块的 MiaoDesk 源码包。Flutter 3.24.5，Rust 与 vcpkg 依赖请参照本项目的构建工作流和原项目说明。绑定文件随发行源码提供，无需重新生成。

```sh
git clone --recurse-submodules https://github.com/aluvien/MiaoDesk.git
cd MiaoDesk
python3 res/prepare-miaodesk-id.py
cd flutter && flutter pub get --enforce-lockfile && cd ..
```

- Windows x64 和 Android ARM64 的原生依赖与构建步骤见 [native workflow](.github/workflows/miaodesk-native.yml)。发布用的签名材料不进入仓库。
- macOS 在配置好 vcpkg、Xcode、CocoaPods 后运行 `cargo build --release --locked --lib --features flutter`，再在 flutter 目录中执行 `flutter build macos --release`。
- iOS 使用 Xcode 并安装 aarch64-apple-ios 目标，按上游说明配置 iOS 端依赖后执行 `cargo build --target aarch64-apple-ios --release --locked --lib --features flutter,hwcodec`，再在 flutter 目录中执行 `flutter build ipa --release --no-codesign`。分发需要自己的签名和描述文件。
- 可选构建变量 `MIAODESK_SERVER` 和 `MIAODESK_SERVER_KEY` 仅用于指定服务器域名和服务器公钥。现有连接配置优先，切勿将服务器私钥写入应用。

Any remote user can obtain the [corresponding source](https://github.com/aluvien/MiaoDesk/releases) for free. This independent modified distribution of RustDesk is licensed under the GNU AGPL v3 without warranty.

## 安装与更新

| 系统 | 安装方式 |
| --- | --- |
| macOS · Apple 芯片 | [MiaoDesk-macOS-arm64.dmg](https://github.com/aluvien/MiaoDesk/releases/latest/download/MiaoDesk-macOS-arm64.dmg) |
| macOS · Intel | [MiaoDesk-macOS-x64.dmg](https://github.com/aluvien/MiaoDesk/releases/latest/download/MiaoDesk-macOS-x64.dmg) |
| Windows · x64 | [MiaoDesk-Windows-x64.exe](https://github.com/aluvien/MiaoDesk/releases/latest/download/MiaoDesk-Windows-x64.exe) |
| Android · ARM64 | [MiaoDesk-Android-arm64.apk](https://github.com/aluvien/MiaoDesk/releases/latest/download/MiaoDesk-Android-arm64.apk) |
| iOS | 已获邀的测试者可在 [TestFlight](https://apps.apple.com/app/id899247664) 内安装或更新。 |

请先阅读发行说明中的签名状态，校对同版的 SHA-256 文件。macOS、Windows 在右上角菜单检查更新，Android 在「我的」检查更新。从（10）起，结束远程会话后确认更新即可在应用内查看下载进度。客户端校验正式版本、架构、长度、SHA-256 和包身份。Mac 与 Windows 安装版成功后重新打开应用，Android 需在系统安装器确认，完成后点“打开”。旧版首次升级仍需按原流程下载安装包。iOS 由 TestFlight 管理更新。

### 复现构建与发布新版本

1. 在 `flutter/pubspec.yaml` 更新版本及递增的构建号，例如 `0.0.1+3`。运行 `flutter test`。从干净工作树构建，保留各平台相同的应用标识及签名身份。
2. 在 Actions 手动启动 [MiaoDesk native libraries](.github/workflows/miaodesk-native.yml)，成功后在同一仓库为相应平台启动 [MiaoDesk installers](.github/workflows/miaodesk-package.yml)，填入原生构建的运行 ID。原生构建和安装包构建须使用 main 分支上的同一提交。Windows 产物是当前用户安装包，Android 产物必须先用发行密钥执行 zipalign 和 apksigner 对齐、签名及验签。
3. 可选服务器地址与公钥通过同名 Actions Secrets 注入。自行构建时将两项放入仓库外的 JSON，给 Flutter 传入 `--dart-define-from-file=/path/to/config.json`。macOS 与 iOS 还需在编译 Rust 前导出同名环境变量。在应用里切换到自定义服务器会打开空白表单。打包配置可被客户端分析获得，不能作为凭据。
4. 使用形如 `v0.0.1-build.3` 的稳定标签发布最新 Release，安装包文件名保持上表所示。附上对应源码、子模块、许可证、修改声明及 SHA-256 清单。草稿和预发布版本不触发客户端更新。iOS 单独通过 App Store Connect 上传。


### 应用内更新签名

Windows 发布时使用离线 RSA 3072 位密钥，对 ASCII 文本 `版本号:小写SHA256`（例如四段版本号 `0.0.1.10`，不含换行）进行 SHA-256 / PKCS#1 v1.5 签名。将标准 Base64 签名以 `<!-- miaodesk-win-rsa-sha256:签名 -->` 加入对应 GitHub Release 正文。客户端使用内置公钥验签。独立发行版须替换为自己的公钥，并保持后续版本签名连续。Mac 要求与当前应用相同的 Apple 签名团队和应用标识，Android 要求相同包名、相同签名和更高版本号。不得把签名私钥提交到仓库。

### Device ID policy for native builds

Run `python3 res/prepare-miaodesk-id.py` from the project root before Cargo builds any native library. The command is safe to repeat in a checkout or source archive. The native CI and `build.py` run it automatically. New automatic IDs and registration retries use nine digits. Existing registered IDs retain their full value.

### macOS 设备升级

先升级[账号服务](services/accounts/README.md)。本地用户通过各自的配置目录保存安装身份。已有的完整设备号会保留。在多用户 Mac 上，旧注册需要确认归属，确认后在 /Users/Shared 下用公钥摘要命名的空文件记录所属用户。它不保存密码、私钥或设备号。其他用户可选择新建独立身份，重启后使用私有的 macos-independent-v1 目录和新凭据。原目录保留，原用户的授权不会复制给新身份。系统切换用户时，只有当前控制台用户可以提供远控。
