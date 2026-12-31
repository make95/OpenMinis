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

## ios15.4-b<待分配构建号>（提交 91f9ce05b1faa7df6d9e4d4ff2020493f1658385）— 2026-12-31 — 排版错位 + 设置页防卡死（batch 12）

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