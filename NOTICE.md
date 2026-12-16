# MiaoDesk（妙连）开源声明 · Open source notice

MiaoDesk 是基于 [RustDesk](https://github.com/rustdesk/rustdesk/tree/305f716da1ec1e4449176858a50d2f0363ea9cc9) 修改的独立发行版，与 RustDesk 官方无隶属或背书关系。

RustDesk 及其原始代码的版权归 Purslane Tech Pte. Ltd. 和各自贡献者所有。原版权信息、第三方许可及免责声明继续有效。MiaoDesk 以 [GNU Affero General Public License v3](LICENCE) 发布，不提供任何担保。你可以依据该许可证使用、研究、修改和再分发本程序。

2026-12-12，MiaoDesk 项目修改了应用标识与图标、移动端和桌面端工作区、远程会话界面、设备壁纸传输、屏幕采集、连接提示、服务器预设和版本更新流程。

2026-12-13，MiaoDesk 修复了 Windows 当前用户安装版在远程协助时误入旧安装器的问题。MiaoDesk corrected legacy setup detection for per-user Windows installations on 2026-12-13.

2026-12-14，MiaoDesk 更新了桌面设置、连接窗口和控制中心，调整了手机端设备、文件、录屏及会话菜单，并将观看模式的输入限制扩展至 Android。On 2026-12-14, MiaoDesk updated desktop settings, connection windows, the control center, mobile device and file management, recording and session controls, and extended viewing-session input restrictions to Android.

2026-12-15，妙连新增 Intel Mac 安装包与对应更新检查，修复会话撤权、重连、文件传输和 Mac 配置同步问题。On 2026-12-15, MiaoDesk added Intel Mac distribution and update selection, and revised permission handling, reconnection, file transfer and Mac configuration synchronization.

MiaoDesk is an independent modified distribution of RustDesk, copyright Purslane Tech Pte. Ltd. and respective contributors. The MiaoDesk project changed branding, user interfaces, session controls, desktop wallpaper transfer, capture, optional server configuration and release delivery on 2026-12-12. Original notices and third-party licenses remain in effect. This software is licensed under the GNU AGPL version 3 and comes without warranty.

## 获取源码 · Corresponding source

所有用户，包括通过网络与此版本交互的用户，均可免费获取[对应源码及构建说明](https://github.com/aluvien/MiaoDesk)。在[发行页](https://github.com/aluvien/MiaoDesk/releases)选择与应用版本和构建号相同的标签，下载带子模块的源码包或递归克隆该标签。私有签名密钥不用于构建源代码。

All users, including those interacting remotely, can obtain the corresponding source at no charge from the matching release tag. Use the source archive including submodules or clone the tag recursively. See the repository README for build instructions.

## Windows virtual display driver

VirtualDrivers/Virtual-Display-Driver 26.12.3 (x64), https://github.com/VirtualDrivers/Virtual-Display-Driver/releases/tag/26.12.3

MIT License

Copyright (c) 2024 Virtual Display

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
