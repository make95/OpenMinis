# iOS 15.4 移植版更新日志

每次构建成功后，工作流会自动把本文件中对应条目写入 GitHub Release 的
发布说明（`gh release create --notes-file`）。

**构建号在构建前不可知**（容量取消的 run 也会消耗编号），所以新条目
按以下格式写在最上面（倒序）：

```
## ios15.4-b<待分配构建号>（提交 <完整40位sha>）— 日期 — 主题
- 要点……
```

工作流匹配顺序：① 标题里的构建号 == 本次 run_number → 直接用；
② 标题含「待分配构建号」且正文/标题含本次提交 sha → 用该条目；
③ 都没有 → 回退通用说明（不阻塞发布）。

构建成功且发布后，可把占位符标题改成实际构建号（可选，不影响匹配）。

## ios15.4-b<待分配构建号>（提交 batch17-本次提交）— 2027-01-01 — 语音设置统一 + 多 Key（batch 17）

- 架构整理：纯语音服务商（ElevenLabs、Fish Audio、FineVoice、Deepgram、Azure TTS、讯飞）从「添加 AI 服务商」列表移除，统一在语音服务的「添加语音服务」里添加，音色库/试听/参数/额度/导入/克隆都在语音设置；AI+语音混合厂商（阿里百炼、MiniMax、豆包、MiMo）在 AI 列表只保留对话、在语音列表保留语音。旧实例不删、不丢 Key，仅展示位置调整，不可达时仍保留在 AI 列表兜底。
- Key 通用：同一服务商 AI 与语音共用一个 API Key 只填一次即可，添加/详情页可一键复用同厂商已有 Key，也可两边分别设置不同 Key 并在两页切换使用（豆包等对话/语音 Key 不通的厂商有明确提示）。
- 多 Key：每个 AI 服务商与语音接口都可添加多个 API Key 并加备注区分，点选快捷切换、只有选中一个生效，保额度充足；Key 全部存钥匙串，旧单 Key 自动迁移为“默认”条目不丢失。

## ios15.4-b<待分配构建号>（提交 batch16-本次提交）— 2027-01-01 — 更多语音合成接口补齐（batch 16）

- 新增/补齐语音输出接口（选中音色加入 Voice Output 组后，朗读/试听都真实走该接口）：小米 MiMo（预置音色、风格指令、voicedesign 描述设计、voiceclone 样本克隆）、MiniMax（官方音色库 get_voice、emotion/pitch、国内站 endpoint、修正 speed/vol 倍率）、ElevenLabs（官方音色库含预览、模型/语速/稳定性/相似度、订阅额度查询）、OpenAI TTS（13 预置音色、tts-1/tts-1-hd/gpt-4o-mini-tts 模型选择与 instructions，兼容中转 base URL）、阿里 CosyVoice/Qwen（系统音色库与模型版本匹配、国际站 endpoint）、字节豆包（base URL 可改、老控制台鉴权拆分、speech_rate/loudness、静态音色表扩充）、Azure Speech（官方音色列表、prosody 语速、中国云 host）。
- 额度：ElevenLabs 订阅字符额度真实查询；阿里/豆包/Azure 官方无 Key 级额度 API，显示不支持说明与控制台链接，不再发无意义探针；语音页额度区对所有语音服务显示。
- 说明：豆包音色列表官方需火山 AK/SK 签名、阿里克隆音色列表需 workspace 域名，未做空壳，分别用静态音色表与手动添加覆盖。

## ios15.4-b<待分配构建号>（提交 batch15-本次提交）— 2027-01-01 — 中断横幅/模型分组修复 + FineVoice 与 Fish Audio 语音输出（batch 15）

- 修复：会话手动/自动中断时重试/继续红色（橙色）区域偶尔错位、按钮点不动。根因与 batch 14 同源但未被覆盖：横幅显隐由 bridge 原地翻转，形状变化只清高度缓存、不触发 collection view 重测（hug 不变时零失效），footer cell 帧高冻结在 typing/安静高度，横幅被裁剪、按钮下半截落在 cell 帧外无法命中。现在形状翻转（含错误文案行数变化）异步 reconfigure footer 强制实测，失效时同步清 precalc/估计回退，种子高按横幅真实高度分档（52/两行错误 56）。
- 修复：重试/继续按钮点击区只有约 59×24pt。命中区扩大到至少 44pt 高，整条继续横幅可点，错误横幅右侧整片可点（左侧长按复制保留），typing 行重试小图标命中区扩到约 44pt。V3 与旧副本同步。
- 修复（降级 bug，上游同写法在新系统正常）：设置 → 模型分组点＋新建分组弹窗没有输入框。SwiftUI alert 内嵌 TextField 在 iOS 15 不可靠且与同页删除确认 alert 冲突；改为 sheet 表单输入（自动聚焦、空名禁用创建）。同页分组列表「编辑」无反应：EditButton 依赖的 editMode 环境绑定在 iOS 15 导航栈回退后传不到 section header；改为显式状态 + 自定义编辑/完成按钮并注入 List，红减号删除确认与拖拽排序恢复。
- 新增语音输出：FineVoice（官方 https://apis.finevoice.ai，base URL 可改、Key 自填存 Keychain）与 Fish Audio 增强（音色条目走官方原生 POST /v1/tts，模型条目保持原 compat 路径）。选中音色加入 Voice Output 组后，所有朗读入口（会话朗读/流式分段/试听）都经现有 VoiceOutputPlayer 队列实际合成播放，替代系统离线语音；无 Key/占位音色/接口失败明确报错。
- 新增：官方音色库浏览/搜索/分页/试听/选用（Fish GET /model、FineVoice GET /v1/voice/pagevoices）；导入音色 JSON 文件（分组字典格式，按 type 分发 FineVoice/Fish，合并去重、可删除组，vid 即官方音色 ID）；本地音色克隆（Fish 本地音频文件上传 POST /model；FineVoice 官方只收远程 audioUrl，提供 URL 训练入口）；训练状态查询。
- 新增参数：Fish 模型（s2-pro/s1）、合成语速（与播放倍速相乘）、音量、temperature、top_p、chunk_length、normalize、latency；FineVoice 默认情绪标签（也可写进文本），语速走播放端。
- 额度/签到：Fish 额度走官方 GET /wallet/self/api-credit 进页自动刷新显示；FineVoice 官方无额度 API，诚实说明。两家签到/兑换均无官方 API，提供打开官方奖励/领取网页的入口（网页登录，消耗与到账以官网为准），不伪造积分。
- 优化：删除 iOS 15 兼容层与语音/媒体里确证无引用的死代码与过期注释；媒体图片缓存加字节上限（与 batch 13 同类 jetsam 风险）；云端 mp3 时长估算不再误读 WAV 头。

## ios15.4-b<待分配构建号>（提交 batch14-本次提交）— 2027-01-01 — 会话排版遮挡根因修复（batch 14）

- 修复（根因）：长/短会话、已完成/进行中都概率性出现正文多行互相重叠压叠。iOS 16 之前 `UIHostingController` 不会自动上报 `intrinsicContentSize`（`sizingOptions=.intrinsicContentSize` 与 `UIHostingConfiguration` 均为 iOS 16+），而 iOS 15 兼容层的 hosting 视图此前只靠四边 Auto Layout 约束 + 默认 `systemLayoutSizeFitting` 测高——SwiftUI 内容内部是 frame 式布局、没有约束可推导高度，测得高度取决于当时的 bounds/估计值，首次进入、cell 复用、流式时序不同就概率性偏小，偏小值再被同宽高度缓存与内容 memo 冻结复用。现在按 iOS 16 前的标准路径用 `host.sizeThatFits(in:)` 按提议宽度实测高度（纯测量，不 `layoutIfNeeded` 重入布局），并补 `intrinsicContentSize`、宽度/内容变化时失效、入窗后把 hosting controller 正确挂为 child VC（此前 init 时视图未入层级，父 VC 查找恒为 nil）。
- 修复（自愈兜底）：markdown 文本实际排版底边超出宿主 cell 超过 8pt 时，重置尺寸指纹并走既有单元格纠正路径重测（此前只有 DEBUG 版表格探针记录日志、不纠正）。无论错误高度来自哪层缓存，渲染出来的文字本身就是判定依据；按（长度、cell 高、溢出量）去重，不会布局循环。
- 修复：底部工具预览小窗 + 胶囊条遮挡少量会话正文（已完成会话明显）。浮层高度来自 iOS 15 的 GeometryReader 垫片，此前无零值防护、无下限，最后一次回调若是 0 或只量到状态条的 38，底部内边距就少 65/27pt 且已完成会话没有重渲染来纠正。现在忽略非正高度报告，并按预览开关给浮层高度下限（开启 65 / 关闭 38），传给列表时同样取有效高度，覆盖首帧未测量阶段。
- 修复：iOS 15 上禁用 PreviewTuck（把底部内边距回收 27pt 的优化）。它的输入来自三路独立的几何垫片、帧不对齐，配套的胶囊限宽在 iOS 15 本就是 no-op；瞬态错误 dock 会缩小内边距并把尾行停在预览窗下。iOS 15 保持全额底部内边距。
- 修复：顶部一行文字被导航栏压住半行。`toolbarBackground` 是 iOS 16+，iOS 15 垫片是 no-op，导航栏保持半透明、正文从栏下透出。现在 iOS 15 直接设置不透明 `UINavigationBarAppearance`（iOS 13+ 可用）。

## ios15.4-b<待分配构建号>（提交 batch13-本次提交）— 2027-01-01 — 排版遮挡自愈 + 保活加固（batch 13）

- 修复：已完结会话偶发「文字排版遮挡」、要多次退出重进才恢复。文本视图宽度变化时只重报了自身的 intrinsic 高度，宿主单元格的宽度仍被 `SelfSizingCell` 那个无上限的同宽缓存冻结在「旧宽度下测得的高度」上，于是文字被裁剪或压到下一行。现在宽度变化同时走既有的单元格纠正路径（延迟一个 runloop 执行，避免重入正在进行的布局）。
- 修复：进行中会话一旦排版错误，重进多少次都不恢复。流式单元格不参与高度 memo，而它的纠正路径同时被 `deferSelfSizing` 和指纹去重把门——两者都可能拒绝纠正，回复结束后再没有人重新问一次高度；重进一个仍在运行的会话也不会重建任何东西。现在在流式结束（内容定型、列表静止）的那一刻主动丢弃可见单元格的缓存高度并重测一次（仅 iOS 15；滚动进行中跳过，避免把流式单元格挤进其他单元格）。
- 修复：已完结（非进行中）会话里工具预览缩略图少量遮挡正文。流式期间给出的底部内边距，在回复结束后如果尾部行再也无法测量就会被一直保留——画面静止后再没有布局回调去重新评估它。现在静止状态下最多重试 3 次，仍无法验证就把这块空间收回（无法验证的内边距比没有内边距更糟）。
- 修复：工具胶囊的限宽边缘在 iOS 15 上来自 `minisOnGeometryChange` 的 GeometryReader 垫片，首次真实布局前它会报一个零尺寸帧的值；据此算出的上限会把胶囊压到 96pt 并截断标题，而此刻列表侧的 room 是 nil、无法用 tuck 补偿。现在忽略没有真实宽度的边缘，等缩略图真正量到之后再限宽。
- 加固保活：音频中断 `began` 之后 iOS 并不保证送来配对的 `ended`，而这时引擎仍报告 `isRunning == true`，看门狗于是判定「已标记活跃且引擎在跑：无需干预」——保活腿实际已经死了，且整个进程剩余时间都不会再被检查。设备日志实锤：中断开启 3633 秒后，被杀前的快照仍写着 `Keep-alive: audio=playing`，随后进程被 Jetsam 终止。现在中断开启超过 20 秒、且 `isOtherAudioPlaying` 为假（没有通话或外部播放在继续占用）时，判定会话已丢失并重启保活引擎；每次中断只尝试一次，不会变成 5 秒一次的重启循环。
- 降内存（后台被杀的主因）：聊天图片缓存只有条数上限（50 条），没有字节上限、也不响应内存警告——而转写图片按最长边 2048px 解码，单张位图可达约 16MB。设备上 7 次终止记录里 4 次是 Background Jetsam，footprint 156–370MB 的同时系统仍有 2.7–2.9GB 空闲，即「因自身占用而被杀」而非系统缺内存。现在加 128MB 总成本上限（写入时上报真实字节数），并在收到内存警告时清空；图片未命中只是从磁盘重解码，不影响正确性。
- 工程：发布说明匹配新增一级回退——更新日志与代码同在同一个提交里时，条目写不下「本次提交自己的 sha」，因此 sha 匹配只在日志单独成提交时才可能命中；现在回退到取最靠前的占位条目（每批次只在最上面新增一条）。同时把 batch 12 的占位条目改为实际构建号 b74。

## ios15.4-b74 — 2026-12-31 — 排版错位 + 设置页防卡死（batch 12）

- 修复：会话内文字排版偶发错位（需多次重进会话才恢复）——iOS 15 上禁用「首显种子高度」机制。该机制用独立测量引擎预算 cell 高度并短路真实测量，与 iOS 15 的 intrinsicContentSize 测量引擎不一致，差半行就把 cell 冻结在错误高度且永不重测；重进会话清空按会话维度的高度缓存才恢复。iOS 16+ 行为不变。
- 修复：markdown 渲染内容 hash 命中提前返回的路径补 invalidateIntrinsicContentSize——iOS 15 上 cell 高度全靠 intrinsic，该路径此前不触发任何尺寸失效，复用视图可能带着过期高度显示。
- 修复：设置 → 外观及其子页偶发卡死（主题/启动会话等）。根因是外观页订阅了流式期间每 0.2–0.5 秒重发布一次的 UnreadSectionModel 单例，底下有会话在跑时整棵视图树被高频重绘，撞上 iOS 15 旧导航栈的 push 转场即挂起。改为 @AppStorage 直连 UserDefaults 键 + 变更时推入模型，设置页不再受流式高频发布影响。
- 修复：外观页返回手势禁用器从 didMoveToWindow（push 转场进行中）延后一个 runloop 再禁用，避开 iOS 15 转场协调器等待手势状态永不完成的挂起路径。
- 修复：更换主题时命令式窗口外观覆写延后到菜单 dismiss 动画结束后执行，避开与 preferredColorScheme 同事务双重写入导致的 iOS 15 trait 失效死锁。
- 调整：图标/语言子页入口的行标签从 MinisLabeledContent（iOS 15 展开为 HStack+Spacer，List 行内测量不稳定）改为纯 Text，消除 push 转场期间单元格高度反复重算。
- 工程：构建工作流改为从仓库 IOS15_CHANGELOG.md 提取本次构建号对应条目作为 GitHub Release 发布说明，方便在仓库发布页直接查阅每次构建的修复/新增内容。

## ios15.4-b62 — 2026-12-31 — batch 11 三项修复

- 修复：聊天消息文字横向溢出、不换行（上游重构丢失 iOS 15 宽度适配，已回迁 intrinsicContentSize 修复）
- 修复：iOS 15 上「应用基础」字体滑块不生效（补挂 .appFontScale() 到 iPhone 单列栈）
- 修复：外观 → 语言页重复点击当前语言导致偶发卡死（加防重复点击守卫）

## ios15.4-b61 — 2026-12-31 — batch 10 会话行点击修复

- 修复：iOS 15 紧凑布局下点击历史会话行无反应（List(selection:) 不写选中值，补显式 onTapGesture + 直接写 selectedSessionId）