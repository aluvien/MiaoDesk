# MiaoDesk · 妙连

面向 macOS、Windows、iOS 和 Android 的远程桌面客户端。仅在获得设备所有者授权后连接。

[下载安装包](https://github.com/aluvien/MiaoDesk/releases/latest) · [开源声明](NOTICE.md) · [GNU AGPL v3 全文](LICENCE) · [原项目说明](README.upstream.md)

这是基于 [RustDesk](https://github.com/rustdesk/rustdesk) 的独立修改版本。版权归原作者和各自贡献者所有。修改于 2026-12-12，涉及界面、图标、远程会话、壁纸、采集和发行更新。软件不提供担保。请勿向他人透露远程验证码。

## 构建和源代码

按发行标签递归克隆，或解压发行页中包含子模块的 MiaoDesk 源码包。Flutter 3.24.5，Rust 与 vcpkg 依赖请参照本项目的构建工作流和原项目说明。绑定文件随发行源码提供，无需重新生成。

```sh
git clone --recurse-submodules https://github.com/aluvien/MiaoDesk.git
cd MiaoDesk
cd flutter && flutter pub get --enforce-lockfile && cd ..
```

- Windows x64 和 Android ARM64 的原生依赖与构建步骤见 [native workflow](.github/workflows/miaodesk-native.yml)。发布用的签名材料不进入仓库。
- macOS 在配置好 vcpkg、Xcode、CocoaPods 后运行 `cargo build --release --locked --lib --features flutter`，再在 flutter 目录中执行 `flutter build macos --release`。
- iOS 使用 Xcode 并安装 aarch64-apple-ios 目标，按上游说明配置 iOS 端依赖后执行 `cargo build --target aarch64-apple-ios --release --locked --lib --features flutter,hwcodec`，再在 flutter 目录中执行 `flutter build ipa --release --no-codesign`。分发需要自己的签名和描述文件。
- 可选构建变量 `MIAODESK_SERVER` 和 `MIAODESK_SERVER_KEY` 仅用于指定服务器域名和服务器公钥。现有连接配置优先，切勿将服务器私钥写入应用。

Any remote user can obtain the [corresponding source](https://github.com/aluvien/MiaoDesk/releases) for free. This independent modified distribution of RustDesk is licensed under the GNU AGPL v3 without warranty.
