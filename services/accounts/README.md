# 妙连账号与跨端设备同步

## 边界

沿用部署时指定的远控域名，现有 hbbs、hbbr、密钥、设备 ID、端口和直连流程保持独立。HTTPS 站点只将账号路由转发到本机回环地址。宝塔项目使用 21841，旧版 systemd 模板使用 21840。必须先验证证书覆盖域名并能续期；证书验证失败时仅做隔离测试。客户端使用显式 HTTPS API 或从默认服务器推导 HTTPS 站点，禁止向明文 21114 地址发送密码。

管理员交互创建账号，暂不提供公开注册。用户名不区分大小写，密码使用随机盐和 scrypt。随机令牌仅以摘要保存，30 天过期。退出撤销当前令牌。设备信息由客户端报告，按账号和安装标识摘要区分；登录状态不表示在线。设备 ID 只供寻址，不能作为所有权凭据、免密登录或授权依据。真实连接仍须原有密码或被控端确认。

收藏只同步 ID、备注和修改时间。游客收藏保留，用户主动选择加入账号，避免共享电脑上传他人收藏。禁止上传远控密码、隐私屏保图片、桌面截图、剪贴板或私钥。

## 接口

POST 请求使用 JSON 对象；认证接口使用 Authorization: Bearer TOKEN。GET /api/login-options 返回空数组。

- POST /api/login：username、password、uuid、id、可选 deviceInfo（name、os）；返回 type、access_token、user。
- POST /api/currentUser：uuid、id、可选 deviceInfo；验证会话与安装标识并更新联系时间及设备信息，返回 name、status。
- POST /api/logout：空对象；撤销当前令牌。断网时客户端清除本地会话后，服务器令牌可能仍有效至过期。
- POST /api/miaodesk/sync：空对象或 op=list 获取 owner、devices、favorites、revision。op=put 需要 id、可选 alias、revision；op=delete 需要 id、revision。成功返回当前快照。revision 必须来自最近一次快照，冲突返回 409 和当前 revision，客户端应重新获取快照再由用户决定是否重试。写入和版本检查在同一事务内完成。可选 uuid 校验安装标识，可选 deviceInfo 更新设备信息。
- 登录限制每 IP 和每用户名每分钟 10 次，全局每分钟 60 次，成功尝试也计数。超限返回 429。应用仅在显式设置 MIAODESK_TRUST_PROXY=1 且对端为回环地址时采用 X-Real-IP。

### 设备实例、在线状态与升级

先升级账号服务，再启用新版客户端。服务启动时为旧库补充实例与可控状态字段。升级前备份数据库，确认已配置的账号服务和远控注册服务一致。旧版服务器不能保证跨用户的设备目录隔离。

登录账号的桌面端通过同步接口的 `wallpaper` 字段传送当前系统壁纸的 JPEG 缩略图，上限 32 KiB。默认仅向同账号返回在线、地址无冲突的预览。macOS 和 Windows 读取失败时省略该字段以保留上一张有效图。显式传入 null 会删除会话缩略图。高清预览走已获准的远控会话。移动端读取账号内电脑的预览，不会上传手机系统壁纸或以截屏代替。

macOS、Windows、iOS 和 Android 登录同步同时启用 `include_saved`、`previews`、`offline_previews` 时，可通过 `offline_wallpaper` 取得同账号离线设备最后上报的缩略图。设备须仅因心跳超时离线，目录与有效、可控的会话按安装实例、地址、最后联系时间一致，实例和地址均无其他有效会话。旧凭据还要求没有同硬件的有效新版实例。只读预览不会改变在线状态或授予控制权。离线记录无图或不满足条件时返回 `wallpaper: null` 以清除旧图。

桌面端在登录、`/api/currentUser` 和每次同步时携带顶层 `instance_id`（每份系统安装、每位本地用户独立生成并持久保存的 32 位小写十六进制随机值）、`uuid` 和布尔值 `controllable`。登录和恢复会话使用 `id`，同步使用 `device_id` 上报当前远控地址，收藏操作的 `id` 仍指收藏目标。实例会话要求匹配原实例标识，提供的 UUID 也必须匹配。地址变更沿用原设备键。同一账号在同一实例重新登录时撤销上次登录的令牌。旧客户端省略 `instance_id`，继续按 UUID 建档。

实例首次登录省略 `controllable` 时默认离线，旧版默认可控。心跳省略该字段时保留之前的值。在线需满足有效会话、最近 180 秒内联系、可控且路由唯一。同一账号的多条保留记录共用地址时，即使其中有离线设备，所有相关记录均返回 `route_conflict: true` 和 `online: false`。客户端应按 `device_key` 保留各行并禁止连接。确认旧记录归属后，可从当前实例或其他设备按键移除旧记录，或让其中一个实例改用独立地址。

旧令牌首次携带实例标识恢复或同步时，服务校验原 UUID、当前路由、有效令牌及原目录记录。仅在目录与会话一致、目标实例未建档、目标实例和当前地址均无其他有效会话且地址无冲突时，原地迁移设备键和详情。若旧硬件 UUID 下还有其他地址的有效会话，只有旧目录尚无设备详情时才能迁移精确匹配的当前会话。其他会话不随之迁移。若凭据缺失、存在歧义或绑定不符，返回 401 和 `{"error":"Unauthenticated"}`，客户端需重新登录。新登录独立建档，旧设备名和预览留在原记录。历史覆盖导致的缺失归属无法从 UUID 推断。

默认名称依次取 `deviceInfo.system_name`、`deviceInfo.name` 中有效的系统名和完整远控 ID。忽略空白、IP 地址、端口和 localhost 等自动名称。手动设置的非空 `custom_name` 优先展示，允许用户明确设置 IP 形名称。

### 设备保留与头像

登录和心跳按账号及安装标识更新设备。同步请求带 `include_saved: true` 时，返回设备包含随机的 `device_key`。应用只给同一账号返回此字段。退出、撤销登录或令牌自然到期后，其余客户端仍能看到离线设备。客户端退出后清空本地账号数据。旧版同步请求继续只返回有效会话对应的设备。

- 手动移除其他设备使用 `op=remove_device` 和 `device_key`。该账号在目标安装实例上的令牌同步失效，保留收藏和登录历史。重新登录产生新的设备键。
- 客户端可在 `deviceInfo` 上报 `cpu`、`memory`、`gpu`、`os_version` 字符串，以及 `network_interfaces` 数组（每项仅有 `type`、`mac`；MAC 为六组十六进制冒号或连字符形式，亦可为空）。`os` 仍是平台名。只更新当前会话对应安装实例，未提供的字段保留；退出和离线保留，移除设备时删除详情。设备详情只随同账号的 `include_saved: true` 响应返回：`system_name`、`custom_name`、上述详情和 `last_sync`（最后一次有效非空详情上报的 Unix 秒，从未记录为 null；普通心跳不更新）。旧的 `name` 保持系统名，`id` 是远控地址，`device_key` 才是账号目录中稳定设备键；该响应的 `current_device_key` 标识当前安装实例。
- `op=rename_device` 使用 `device_key` 与 `custom_name`，空字符串恢复系统名；只接受本账号设备，不更改收藏备注。`op=set_tool_order` 使用 `tool_order` 数组，必须恰好包含 `file_transfer`、`view_only`、`terminal`、`port_forward`、`restart`、`shutdown` 各一次。同步快照返回账号级 `tool_order`，未设置时采用此默认顺序；写入为最后一次成功请求生效，不影响收藏 revision。
- 上传头像使用 `op=set_avatar` 和 `avatar_jpeg`，内容为不含前缀的 Base64 JPEG，最大 32 KiB、512×512。传 null 恢复默认。头像与壁纸分开发送。服务端重新编码去除元数据，成功时返回 `avatar_updated=true`。带 `include_saved` 的同步响应含 `avatar_jpeg` 或 null。
- 管理后台的当前登录设备只统计有效登录。已经退出但尚未从个人目录移除的设备不会计入当前登录数。

## 宝塔线上项目

站点 `accounts.example.com` 继续管理 HTTPS 和反向代理。在「网站 → 其他项目 → MiaoDeskAdmin」管理实际服务的启停、重启和日志。启动用户为 `miaodesk`，启动命令为 `/bin/bash ./run.sh`，开机启动已开启。仅监听 `127.0.0.1:21841`，无需绑定第二个外网域名或开放端口。

- 运行目录为 `/www/wwwroot/accounts.example.com/miaodesk-accounts/`，放置 `app.py`、`admin.py`、`directory.py`、`operations.py`、`console/` 及来自 `deploy/run-baota.sh` 的 `run.sh`。站点先启用 `deploy/nginx-account-source.conf` 拒绝直接下载程序。站点的账号、管理反代分别使用 `miaodesk-accounts.conf` 和 `miaodesk-admin.conf`，两者均转发至 21841。
- 保留原站点外的 Python 3.11 虚拟环境和 Gunicorn，头像使用 Pillow 13.0.0，依赖位置见启动脚本。SQLite 和头像位于站点外 `/var/lib/miaodesk-accounts/accounts.db`。备份通过 SQLite backup 接口在站点外创建。升级前在副本上运行 `python app.py init` 并检查完整性，确认后再对正式库执行同样的增量迁移。
- 原 systemd 服务已停用，仅供回退。旧版服务和宝塔进程不要同时接管公网请求。回退时先确认旧服务可用，再恢复两个反代的原端口并平滑重载 Nginx。保留新增表及所有新写入。下载、中继和证书配置独立维护。

## 部署、验收、回退

使用 Python 3.11+ 和独立虚拟环境，安装 Gunicorn 和 Pillow。示例配置位于 deploy/，需按实际主机路径及站点配置调整。服务使用独立用户和 0700 数据目录，数据库路径由 MIAODESK_DB 指定。先以服务用户运行 `python app.py init` 建表或升级表，再运行 `python app.py create USERNAME` 交互录入密码。不要将密码放在命令行。已有数据库升级前先备份。

先核对站点归属、现有反代、端口和内存余量，备份站点配置。申请覆盖主机名的证书并验证续期。将 nginx-http.conf 放在 http 上下文，将 nginx-locations.conf 放在现有 HTTPS server 中；检查与现有 location 的匹配优先级。反代必须覆盖 X-Real-IP，应用端口只监听回环。若前面还有可信代理，先正确配置 Nginx 的真实地址识别。运行 nginx -t 后平滑重载。避免记录请求体、密码和 Authorization。保留现有中继服务，不重启 Docker。每次 scrypt 约占 128 MiB，示例限制为一个进程两个线程，部署前核实内存。

运行 `python -m unittest discover -s services/accounts -v`（从仓库根目录）覆盖隔离、退出、过期、限流及本地 HTTP 并发冲突。使用两个账号、三台设备交叉验收登录、退出、切换账号、改名、取消收藏和并发修改。用真实 iPhone、Mac 验证连接仍走远控授权流程。先内测，再配置正式包。回退时关闭账号入口、撤销反代并保留数据库，原有 ID 远控和本地收藏继续可用。

客户端会话只保存在内存，重启需重新登录。离线退出会清除本机会话，服务端令牌可能保留至过期。若增加持久登录，应先接入系统安全存储。正式推广前补齐离线退出撤销重试、账号恢复和备份恢复演练。通过 SQLite backup 接口制作加密异机备份，建议保留七天。更高并发时迁移 PostgreSQL。

## 可视化管理后台（可选）

先备份数据库、服务和站点配置。保留原账号服务时继续使用 app:application。启用管理后台需在应用目录放置 admin.py、operations.py、directory.py、console/ 及配套 app.py，使用部署模板 deploy/admin.conf 作为原服务的 systemd drop-in。/etc/miaodesk-accounts-origin 中将 MIAODESK_ADMIN_ORIGIN 设置为完整 HTTPS 来源（不带尾斜线）。将 deploy/nginx-admin.conf 放入对应站点的 server 扩展目录，检查配置后平滑重载。

以服务用户运行 admin.py，指定 MIAODESK_DB，标准输入只接受一次性激活码的 SHA-256 十六进制摘要。使用密码学随机源生成至少 32 字节，原码单独保管，不写入代码、URL 或日志。初始化只创建缺失表和首次激活记录，不重置已有管理员。24 小时内访问 /admin/ 输入激活码并设置至少 8 位管理员密码。普通账号创建和重置密码也至少 8 位。管理员会话一小时有效，重新登录让旧会话失效。普通用户不能登录后台。重置、停用和强制下线会撤销账号令牌，已独立授权的远控连接不受影响。

回退先撤下后台路由，再移除服务 drop-in 并恢复原入口。保留支持 disabled_users 的 app.py，回退到不检查停用状态的旧版会使停用失效。数据库备份仅用于灾难恢复。

## 运营后台与消息中心（隔离验证版）

- 概览按服务器时间统计账号、有效会话、近期在线设备和已发布消息。账号页可按账号、设备名或 ID 搜索，按启停筛选，详情显示创建、最近登录和历史会话。会员期限保存 UTC 秒，界面显示管理员本地时间，续期从当前时间与原到期时间中较晚者起算。新旧账号默认未设置，过期只改变标签，不撤销会话，不影响基本登录。
- 设备页每行是一段登录会话，平台版本取客户端上报，缺少数据标未知。每 60 秒同步一次，180 秒内有联系视作在线，其余有效会话标离线。明确退出、密码重置、停用、撤销和令牌自然到期分开显示。退出时间只记录明确结束的时间，设备断网不伪造退出。单设备撤销按账号和会话序号查找安装实例，撤销该账号在此实例的全部令牌，全端退出使该账号所有令牌失效，均不主动切断独立授权的远控。
- 消息管理只编辑草稿，发布前校对标题、正文和范围，已发布内容只能撤回。全员包括未登录的客户端，指定账号只能由服务端按有效令牌匹配。操作记录展示最近 200 条，保留原审计事件。管理员继续使用同源、Secure、HttpOnly、SameSite=Strict 的独立 cookie，禁止在响应和审计中返回登录令牌、凭据摘要或安装标识。
- POST /admin/list 返回 users、history、devices、notices、events、now。/admin/membership 接受 name、until（null 为未知，0 为永久，正整数为 Unix 到期时间），/admin/device 接受 name、seq，/admin/revoke 接受 name。/admin/draft 接受 title、body、target（全员必须显式传 null）及可选 id。/admin/publish 必须提交 id 及完整预览内容，/admin/withdraw 接受 id。
- POST /api/miaodesk/messages 接受空对象或 revision，可带客户端 Bearer 令牌。无令牌只返回全员消息，无效令牌返回 401。按发布时间、ID 降序返回最近 100 条可见消息。已发布内容不可修改，按可见 ID 序列计算摘要，未变化只返回 revision，变化时返回可替换快照，撤回无需额外墓碑。客户端启动、切换账号、打开和每 30 秒检查。公开正文缓存到本地，定向正文仅留在当前会话内存，已读集合按服务来源与账号分开。断网只能显示上次可用结果，重新联网后的首次同步才能感知撤回和撤销。GitHub 更新检测独立运行。

### 迁移和回退

1. 仅授权上线后，在维护窗口暂停写入，用 SQLite 的 backup 接口备份到权限 0600 的站点外目录。保存原服务代码、静态文件和反代配置。副本运行 PRAGMA integrity_check、foreign_key_check，核对账号和有效会话数。
2. 在副本先调用 app.init(db)，补齐 profiles、visits、notices 等表，在 sessions 中增加 uuid_hash 和 controllable，创建 device_routes 视图和路由索引。旧会话仅导入当前可见字段，历史创建和登录时间不推算。重复执行验证幂等后，在正式库执行同一迁移。同步更新 operations.py、app.py、directory.py 及所需后台文件，检查配置再重载。先验证账号服务及旧版客户端，再发布实例化客户端。
3. 回退时须使用兼容新增列和实例绑定的服务代码。旧版本按列顺序插入 sessions，新增列后直接切换旧代码会导致登录失败。若发生数据损坏，停写并核对备份后再恢复，单独核对备份后新增的停用和撤销，避免旧会话重新有效。禁止在服务写入时直接覆盖数据库。
4. 隔离验收运行 python3 -m unittest，检查账号 A 与 B、未登录和错误令牌隔离，发布前预览一致性、撤回、会员期限、单设备和全端撤销。发布前另验多端重启、离线退出和客户端心跳超时。

同步快照的 membership 包含 state（unknown、permanent、active、expired）和 expires_at（Unix 秒或 null）；旧数据未设置期限时为 unknown。devices 的 seen 为 Unix 秒，online 同时考虑心跳、可控状态和路由冲突。
