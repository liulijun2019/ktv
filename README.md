# K歌投屏（KaraokeCast）— iPad mini 2 · iOS 12.5.6 · Objective-C

依据《iPad mini 2 K歌投屏 App — 开发需求文档 v2.0》实现的完整 Xcode 工程：**纯原生零依赖**（不引入任何第三方库 / CocoaPods），arm64、竖屏、Deployment Target 12.0。

> 文档在 4.4.4 处中断，缺失部分（歌词屏、蓝牙话筒说明、设置页、完整 UI 流程等）已按项目定位合理补全，补全清单见下文「七、文档缺失部分补全清单」。

---

## 一、快速开始

1. 在 Mac 上安装 Xcode（建议 Xcode 10 ~ 15 均可打开，工程为经典 `objectVersion = 46` 格式）。
2. 双击打开 `KaraokeCast.xcodeproj`。
3. 选择 Target **KaraokeCast** → Signing & Capabilities → 选择你的 Apple ID Team（免费的 Personal Team 即可，Bundle ID 可改）。
4. 连接 iPad mini 2（iOS 12.5.6），选择真机运行 ⌘R。
   - 老设备侧载也可以用爱思助手 / AltStore 安装打包好的 ipa（`Product → Archive → Export`，或直接 Xcode 真机运行）。
   - 首次在设备上运行免费证书 App，需要在 iPad「设置 → 通用 → 描述文件与设备管理」中信任开发者证书。
5. 首次打开会自动创建 `Documents/vocal、inst、lrc、covers` 目录与 `karaoke.db`。

> 当前源码在 Windows 环境生成，未在 Xcode 中实际编译；所有代码仅使用 iOS 12 及以下 API。

### 没有 Mac？用 GitHub Actions 云打包

仓库已内置 `.github/workflows/build-ipa.yml`，在 GitHub 免费提供的 macOS 云端机器上编译出**未签名 ipa**，再在 Windows 上自签安装：

1. 注册/登录 GitHub，新建一个仓库（public 免费无限时长；private 也可用免费额度），把本项目全部文件上传（网页端 "Add file → Upload files" 直接拖入整个文件夹即可，或 `git push`）。
2. 打开仓库的 **Actions** 页 → 选择 “Build Unsigned IPA” → 点 **Run workflow**。
3. 约 5 分钟后在本次运行页面底部 **Artifacts** 下载 `KaraokeCast-unsigned-ipa.zip`，解压得到 `KaraokeCast-unsigned.ipa`。
4. 在 Windows 上安装 [Sideloadly](https://sideloadly.io) 和 iTunes（微软商店版或官网版，Sideloadly 需要它提供驱动和 Apple 服务）：
   - 用数据线连接 iPad → 打开 Sideloadly → 把 `KaraokeCast-unsigned.ipa` 拖进 IPA 框 → 填你的 Apple ID（普通免费账号即可）。
   - 点 Start，按提示输入 Apple ID 密码（仅本机发送给苹果用于签名）。
   - 免费账号签名的 App **7 天后过期**，到时重新点一次 Start 即可；首次安装后在 iPad「设置 → 通用 → 描述文件与设备管理」里信任证书。
5. （可选）爱思助手「工具箱 → IPA 签名」也能用 Apple ID 对未签名 ipa 自签后安装，流程类似。

> 该 workflow 使用 `macos-26` 镜像上的 Xcode 26.x（仍允许 iOS 12.0 部署目标）。如果 GitHub 以后下线该镜像，或 Xcode 版本变化导致 `IPHONEOS_DEPLOYMENT_TARGET=12.0` 报错，需要改用带旧版 Xcode 的云 Mac（如 MacInCloud 选择 Xcode 14/15）。

---

## 二、功能总览

| Tab | 功能 |
|---|---|
| **曲库** | 顶部搜索（中文/歌手/专辑走 FTS5、拼音首字母前缀如 `zjl`、数字字母 LIKE，三种同时匹配合并去重，300ms 防抖）；「全部 / 最近播放 / 最常播放」切换；歌手二级列表筛选；封面 + 歌名 + 歌手 + 时长 + 原唱/伴奏/歌词/在线标签；右上「扫描」重新导入；左滑删除；点击歌曲 → 选择电视 → 投屏并进入歌词屏 |
| **在线** | 视频（酷狗 MV，含 UGC KTV 伴奏视频，mp4/mkv）与音频（酷我音乐、网易云音乐，含 KTV 版伴奏）两种模式；按设置中的源顺序依次尝试，第一个成功的返回；下载按钮实时显示 下载 / 下载中 / 继续 / 重试 / ✓ 已下载 |
| **下载** | 进度条 + 状态；单条暂停/继续/重试、左滑移除；全部暂停 / 全部继续 / 清空已完成；最多同时下载 2 个任务；App 被杀后重启自动恢复未完成任务与断点续传 |
| **设置** | 缓存上限（512MB / 1GB / 2GB / 无限制）、当前占用、剩余空间（<500MB 红色预警）、立即按 LRU 清理；API 源管理（增删改、拖拽排序、启用停用、恢复默认）；投屏设备选择；内置 HTTP 服务地址；蓝牙话筒说明；重新扫描曲库；文件导入说明 |
| **歌词屏（NowPlaying）** | 深色全屏，大号歌词按电视返回的播放进度逐行高亮居中；原唱/伴奏切换；播放/暂停、停止、重唱（回到开头）、切歌（停止并返回曲库）；拖动进度条 Seek；投屏失败弹窗可「重新选择设备」；屏幕常亮 |
| **底部迷你播放条** | 任何 Tab 上方悬浮显示当前歌曲、电视端状态（正在播放/已暂停/已停止/缓冲中/出错）、播放/暂停按钮，点击进入歌词屏 |

---

## 三、目录结构

```
ktv/
├── KaraokeCast.xcodeproj/            # 手写生成的 Xcode 工程（含共享 Scheme）
├── KaraokeCast/
│   ├── main.m / AppDelegate.h/.m     # 启动：建目录 → 打开 DB → 恢复下载队列 → 扫描曲库 → LRU 检查
│   ├── Info.plist                    # 竖屏 iPad、文件共享、UIBackgroundModes(fetch,remote-notification)、ATS
│   ├── LaunchScreen.storyboard
│   ├── Assets.xcassets               # AppIcon（脚本生成的黄底 K 字母图标）
│   ├── Resources/pinyin_initials.txt # 20507 个汉字 → 拼音首字母（来源：开源 pinyin-data，已做多音字姓氏覆盖）
│   ├── Models/                       # Song / OnlineSong / APISource / DownloadItem / DLNADevice / SongNameUtil
│   ├── Core/                         # AppPaths / NetworkUtils / MD5Util / PinyinHelper / DatabaseManager / LibraryScanner / CacheManager
│   ├── Search/SearchEngine           # 本地三路搜索合并去重
│   ├── Online/                       # APISourceManager / KuwoAdapter / KugouMVAdapter / NeteaseAdapter / OnlineSearchService / DownloadManager
│   ├── DLNA/                         # HTTPServer / SSDPDiscovery / UPnPSoapClient / DLNAManager
│   ├── Playback/                     # LyricsParser（LRC）/ LyricsView（自绘歌词）
│   └── UI/                           # MainTabBarController / MiniPlayerView / Library / Online / Download / Settings / API 源管理 / 设备选择 / NowPlaying / CoverLoader
└── README.md
```

---

## 四、铁律与硬约束的落实

| 约束 | 实现位置 |
|---|---|
| 视频绝不 `NSData dataWithContentsOfURL:` 读入内存 | 下载全用 `NSURLSessionDownloadTask`；网络请求只接收小 JSON；MD5 用 256KB 分块流式（`MD5Util`）；HTTP Server 用 256KB `pread + send` 流式发送；封面/歌词只读小文件 |
| 内置 HTTP 服务必须支持 Range | `HTTPServer`：支持 `GET/HEAD`、`Range: bytes=start-end / start- / -suffix` → `206 Partial Content` + `Content-Range`，非法 Range 返回 416；返回 `transferMode.dlna.org: Streaming`、`contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000`、`realTimeInfo.dlna.org: DLNA.ORG_TLAG=*`；支持绝对 URI 请求行、URL 编码中文文件名、防目录穿越 |
| 下载必须用 `NSURLSessionDownloadTask` | `DownloadManager`：background session（identifier `com.karaoke.download`）、`HTTPMaximumConnectionsPerHost = 2`、`timeoutIntervalForResource = 600`、`taskDescription = itemId`、`didFinishDownloadingToURL` 内立刻 move 到 `Documents/vocal|inst`、进度回调切主线程节流刷新、错误时保存 `resumeData` 支持断点续传、队列 JSON 持久化 + 重启后 `getAllTasksWithCompletionHandler` 核对恢复 |
| arm64 only | 工程设置 `ARCHS[sdk=iphoneos*] = arm64`，`TARGETED_DEVICE_FAMILY = 2`，仅竖屏（`UISupportedInterfaceOrientations~ipad` 只有 Portrait） |
| 1GB 内存 | 无大图/大文件常驻；歌词自绘只画可见行；封面后台缩放为 240px 并 NSCache(80)；并发下载 2、HTTP 单连接 256KB 缓冲 |
| 蓝牙话筒不处理音频 | App 不创建 AVAudioSession、不采集麦克风；设置页明确说明「蓝牙话筒请直接连接蓝牙音箱/功放」 |

SQLite 表结构与文档 4.1.2 完全一致（`songs`、`songs_fts`（FTS5 unicode61）、3 个索引）。若系统 SQLite 未编译 FTS5，会自动降级为 LIKE 搜索（`ftsAvailable = NO`）。

---

## 五、文件命名与导入规则

- **目录**：`Documents/vocal/`（原唱）、`Documents/inst/`（伴奏）、`Documents/lrc/`（歌词）、`Documents/covers/`（封面）。
- **配对**：按「清洗后的基础名」配对（忽略大小写）：
  - `inst/晴天.mp4` + `vocal/晴天.mp4`
  - `晴天_vocal.mp4` + `晴天_inst.mp4`（也支持 `-vocal` / `-inst` / `_原唱` / `_伴奏` 后缀）
  - `周杰伦 - 晴天.mp3`：自动拆出歌手「周杰伦」、歌名「晴天」
- **歌词/封面**：与基础名同名的 `.lrc`（UTF-8 或 GB18030）/ `covers/<基础名>.jpg|png` 自动关联。
- **伴奏识别**：标题含 `伴奏 / 伴唱 / KTV / 消音 / 去人声 / 无人声 / 纯音乐 / 卡拉OK / karaoke / instrumental / 演奏版 / 静音版 / 音乐版 / (inst)` 的判为伴奏；清洗歌名时会去掉这些括号修饰（如 `晴天 (KTV版伴奏)` → `晴天`），因此酷我的「晴天 (KTV版伴奏)」与网易云的「晴天」会自动落成同一基础名并配对。
- **下载落地**：伴奏特征标题 → `inst/`，其余 → `vocal/`；文件名 `歌手 - 歌名.扩展名`。下载完成自动：MD5 → SQLite 入库 → FTS 同步 → 拉取歌词（`lrc/<基础名>.lrc`）与封面（`covers/<基础名>.jpg|png`）→ LRU 缓存检查。
- **重复文件**：同一 MD5 的文件不会重复入库；已存在文件跳过。
- **导入方式**：iTunes（Win / macOS 10.15-）文件共享、Finder（macOS 10.15+）、爱思助手，或 App 内「在线」下载。

---

## 六、在线源（已实测可用，2026-12 验证）

公共接口均为第三方逆向整理，随时可能失效或改版；已在设置页做成可编辑模板 + 可排序 + 可启停：

| 顺序 | 源 | 类型 | 搜索接口 | 下载地址解析 | 歌词 |
|---|---|---|---|---|---|
| 1 | 酷狗MV | 视频 | `http://mvsearch.kugou.com/mv_search?keyword={keyword}&page={page}&pagesize={count}&...` → `data.lists[]`（MvName/MvHash/Duration/Pic/MvHashMark） | `http://m.kugou.com/app/i/mv.php?cmd=100&hash={hash}` → `mvdata.hd/sd.downurl`（mp4/mkv，优先高清、>500MB 退回标清） | MV 自带字幕，不拉取 |
| 2 | 酷我音乐 | 音频 | `https://search.kuwo.cn/r.s?all={keyword}&ft=music&itemset=web_2013&client=kt&pn={offset}&rn={count}&rformat=json&encoding=utf8` → 单引号伪 JSON `abslist[]`（内置容错解析器） | `http://antiserver.kuwo.cn/anti.s?type=convert_url3&rid=MUSIC_{id}&format=mp3&response=url` → JSON `url`（兼容纯文本 URL） | `http://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId={id}` → lrclist 转 LRC |
| 3 | 网易云音乐 | 音频 | `https://music.163.com/api/search/get/web?s={keyword}&type=1&offset={offset}&limit={count}` → `result.songs[]`（含封面、时长、mvid） | `https://music.163.com/song/media/outer/url?id={id}.mp3`（302 外链；VIP/版权受限会 404 → 提示「资源不可用（可能受版权保护或需要付费）」） | `https://music.163.com/api/song/lyric?id={id}&lv=1&kv=1&tv=-1` → `lrc.lyric` |

模板占位符：`{keyword}`（已 URL 编码）`{count}` `{page}`（从 1 开始）`{offset}`（=(page-1)*count）`{id}` `{hash}`。

> 说明：
> - 视频源只有酷狗 MV（官方 MV + 用户上传的 KTV 伴奏视频，搜索关键词可加「KTV伴奏」）。酷我 / 网易云只有音频（含 KTV 版伴奏、纯音乐），没有可用的公开 MV 直链接口。
> - 网易云 VIP 歌曲外链会被拒绝；酷我个别歌曲可能提示需要付费/无版权。失败原因会直接显示在下载列表。
> - `Info.plist` 关闭了 ATS 限制（`NSAllowsArbitraryLoads = YES`），因为音频/视频 CDN 大量使用 http 且 LAN 内 SOAP 为 http。
> - 请仅下载你有权使用的内容，公共接口的合规风险由使用者自行承担。

---

## 七、文档缺失部分补全清单

| 模块 | 补全内容 |
|---|---|
| DLNA（4.4.5+） | 设备选择页（SSDP 4 秒扫描、多轮 M-SEARCH、按 UDN 去重、记住上次设备）；`GetTransportInfo` 每 2 秒校验状态、`GetPositionInfo` 每秒驱动歌词；电视不支持 `GetPositionInfo` 时自动降级为本地时钟；刚起播 4 秒内忽略 STOPPED 防止慢电视误判；SOAP Fault 与超时中文提示；投屏前 MD5 校验失败标记损坏并提供删除；原唱/伴奏切换即重新 `SetAVTransportURI` |
| 歌词屏 | 深色渐变背景、当前行 30pt 金色高亮居中、上下行半透明；无歌词占位提示；进度条拖动 Seek；重唱/播放暂停/停止/切歌；屏幕常亮；投屏失败弹窗含「重新选择设备」 |
| 迷你播放条 | 全局悬浮条，任意 Tab 可见，点按进入歌词屏，播放键按状态暂停/继续/重新投屏 |
| 蓝牙话筒 | 不采集、不混音（按用户确认）；仅设置页说明 + 不做 AVAudioSession 配置 |
| 设置页 | 缓存上限 4 档选择（持久化）、占用/剩余实时显示、立即 LRU 清理、API 源管理（与文档 4.3.1 对应并扩展 type/lyricURL/video 字段）、投屏设备、HTTP 服务地址、重新扫描、导入说明 |
| 缓存策略细节 | 只淘汰 `source = 'online'` 的歌曲，本地导入的不自动删除；从未播放的按入库时间参与排序；始终保留最新的一首（刚下载的不会被自己立刻淘汰）；`file_size` 为歌曲本地媒体文件总大小；`file_md5` 为当前主文件（有原唱取原唱，否则伴奏）的 MD5 |
| 搜索细节 | FTS5 前缀查询 `"词"*`；拼音首字母由 `PinyinHelper` 入库时生成（无名歌手也生成）；歌手筛选与三种范围可叠加；300ms 防抖 |
| 错误与边界 | 无设备/无网络/超时/416/404/HTML 错误页（网易云不可用歌曲）/缓存满/空间不足 500MB 等均有中文提示 |

---

## 八、已知限制

- **未编译验证**：源码在 Windows 上生成，请在 Mac 上用 Xcode 首次编译；如遇极少数 SDK 版本差异警告按提示处理即可。`CC_MD5`、`AVURLAsset.duration` 在新 SDK 上为弃用警告（不影响 iOS 12 运行）。
- SSDP 组播需真机 + 电视与 iPad 同一 Wi-Fi；模拟器下组播通常不可用。若无线路由器开启了 AP 隔离，设备互相不可见。
- 酷狗 MV 多为 MKV 容器，部分老电视的 DLNA 渲染器只认 MP4，能否播放取决于电视；App 不做转码（文档禁止）。
- 视频源不含逐句字幕歌词（歌词屏显示「暂无歌词」），音频源下载后会自动拉取 LRC 歌词。
- 在线接口为公开逆向接口，可能随时失效；失效时在「设置 → API 源管理」修改模板或停用。

---

## 九、联调自检清单

1. 放入 `inst/晴天.mp4` 与 `vocal/晴天_vocal.mp4` → 曲库出现 1 首「晴天」带「原唱 伴奏」标签。
2. 搜索 `zjl` / `周杰` / `2000` 均能命中；输入立即出结果的延迟约 300ms。
3. 在线 → 视频模式搜「晴天 KTV」→ 出现带「视频 · 伴奏」标签的结果 → 下载 → 下载列表进度 → 完成后 `Documents/inst/周杰伦 - 晴天.mkv` 并出现在曲库。
4. 设置 → 投屏设备 → 显示电视名 → 曲库点歌 → 电视开始播放；歌词屏与迷你条状态同步；拖动进度条电视跟随跳转；切原唱/伴奏重新起播。
5. 断开电视电源后点播放 → 弹出「投屏失败」并可重新选择设备。
6. 设置 → 缓存上限调为 512MB → 超额时自动按最久未播放淘汰并弹窗提示。
