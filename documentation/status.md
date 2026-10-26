# 当前状态

> 状态：current；最后核对：2026-10-26。
> 2026-10-26。**本文是状态的唯一事实源**：能力矩阵、已知缺口、验证结果只在这里维护。
> 其他文档只写设计与做法，不复制状态表。
> 基线：eikonal `718db21`、eikonal.clim `7c94e48`、eikonal.harness `896cf5b`。

## 0. 一句话

核心编辑器可用；document 模型 Phase 0–5 已落地；聊天、帮助、包运行时、主题、包管理与
数学排版都已接上。
编辑区的**布局**仍按 Cluffer 行画，是 document 迁移的最后一层过渡。

## 1. 验证

```sh
make check                              # style + eikonal 闭包：结构 + 构建
make audit                              # 另跑 66 个 headless 审计
make workspace                          # 另跑 harness 全量伞（186 核心 + 22 宿主）
(asdf:test-system "eikonal.editor")     # 等价于 make audit
```

2026-10-26 现跑：`make check`、`make audit`、`make workspace` 全部通过。
审计结论以脚本的 `@@@` 行为准，本文不复制逐项数字。

`--workspace` 是跨仓集成检查，加载的是整个 `eikonal.harness`，不属于编辑器的依赖闭包；
它失败时应先看 harness，而不是先怀疑编辑器。两个 scope 分开正是为了避免互相遮挡。

## 2. 能力矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| major / minor / global minor 模式 | ✅ | 命令表 / 变量 / 钩子 / 自动选模式 |
| 撤销 / 重做 | ✅ | 按命令分组，装饰进历史 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区；`C-c C-y` 查看来源；系统剪贴板仍只走纯文本（`C-M-y` 可从系统剪贴板粘回） |
| 文件读写 / `.eik` | ✅ | 纯文本 + 可运行页面；由后缀分派 |
| 字面量增量搜索 | ✅ | `C-s` / `C-r`，缓冲区与聊天历史 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`） |
| 补全 | ✅ | provider / 浮层 / 异步源；LSP 客户端未接 |
| 帮助 `C-h` | ✅ | 帮助缓冲区、链接、apropos、lossage；Info 阅读器未做 |
| 多窗口 / 分区 | ✅ | 分/合窗格、窗口位置 |
| 键盘宏 | ✅ | `C-x (` / `C-x )` / `C-x C-k`；命令复用 esclados |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘、minimal/standard 两档 |
| 聊天节点坐标 | ✅ | document 模式折叠/选择/光标统一 `(消息下标 . 偏移)`；折叠行偏移 -1 |
| 内置对象（五类） | ✅ | 文本 / 富文本 / 图片 / 公式 / 链接；显示、指认、复制粘贴都通 |
| 统一 document 模型 | ✅ | Phase 0–5；协议、缓冲区后端、kill-ring fragment、注解与 `.eik`、renderer/Document 窗口、事务/撤销、聊天/帮助 document view、API v3 |
| 包运行时 Phase 1 | ✅ | 发现 / 清单 / API 版本 / 生命周期 / UI |
| face / 主题 | ✅ | `eikonal.theme` + API v3；face 可继承/覆盖，主题可叠加，不动包代码 |
| 包系统 | ✅ | `eikonal.package`：目录归档、版本约束、依赖事务（冲突回溯）、安装/升级/删除、selected、主题包、启动自动加载、可标记包菜单 |
| 包运行时 API 边界 | ✅ | 四个内置包只声明 `eikonal.api`；rich-text 直接使用 Cluffer |
| 包运行时 Phase 2 | ✅ | 钩子归属、禁用状态持久化、命令/键绑定清理（按清单命令） |
| Markdown 包 | ✅ | 行级 decoration → document annotation 投影，视图按 run 绘制；布局仍按 Cluffer 行 |
| 其他语言包 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ✅ | 用户确认真实桌面 fcitx 可用；`check-ime` 覆盖 committed text/组合态管线 |
| Info 阅读器 | ⛔ | 建议不做或只做最小解析器 |
| 长会话重画 | ✅ | 首帧线性（800 条约 0.8s / 1600 条约 1.5s）；二次重画 10–55ms，追加 25–70ms；行度量已缓存 |

## 3. 已知缺口

### 3.1 document / 编辑区

- 编辑区**布局**仍以 Cluffer 行为单位，只共享绘制原语，没有改成按节点布局。
- 聊天 document 模式的折叠/选择/光标已统一成 `(消息下标 . 偏移)`：折叠行用偏移 -1，
  不再用半整数屏幕行；只有 `C-c C-d` 旧分页回退仍用行坐标。
- 编辑器 Markdown 的 decoration 已通过 document adapter 投影成 annotation，视图按 run
  绘制；但**布局**仍按 Cluffer 行，不是 document 节点布局（这是最后一层）。
- 表达式结构变换、transpose、`extract-as-function` 与编辑器工具的**多行**局部替换仍直接驱动
  text.editing/Cluffer；它们由命令级事务记录逆操作，撤销覆盖，但不是 document 写路径。
- 直接编辑（不在命令里）与跨缓冲区编辑仍走 Cluffer 的回落路径。

### 3.2 聊天

- 长会话**首帧**仍线性（800 条 / 96 万字约 0.8 秒，1600 条约 1.5 秒）；收尾追加、
  滚动已增量（二次重画 10–55ms，追加 25–70ms）。基准：
  [`dev/tools/bench-chat-layout.lisp`](../dev/tools/bench-chat-layout.lisp)。
- 渲染缓存已覆盖屏幕行度量；实时尾巴仍要重排，但不再重量整段历史。

### 3.3 包与运行时

- 公共 API 是 v3（v2 的 document/渲染器 + face/主题）；math / rich-text / image /
  markdown 都已声明 `eikonal.api`，不再引用 `eikonal.editor.base` / `eikonal.base`
  内部符号。rich-text 仍直接使用 Cluffer 的缓冲区数据结构。
- `eikonal.package` 的同一个 `package-desc` 同时承载分发与运行时字段；包运行时不再
  是独立系统。依赖冲突会回溯换版本；启动自动加载可配 `:none` / `:selected` / `:all`，
  禁用状态仍落盘到 `~/.eikonal.d/runtime-packages.sexp`；锁文件、autoload 生成还没做。
- 包系统当前**明确只做本地目录归档**；HTTP 归档、签名、tar 包与 `package-vc`
  不在当前范围。
- 本地范围内已补齐：可标记包菜单、依赖冲突回溯、启动自动加载；还缺锁文件、索引增量
  与 autoload 生成。
- 卸载会摘运行时注册与安装目录；钩子只摘包新加的回调，清单里声明的命令会从所有
  已登记命令表里摘掉（含菜单/按键）；ASDF 代码仍在镜像里。
- 主题已接线到正文/光标/链接/补全/Markdown/公式/窗格底色，以及聊天选区、用户气泡、
  代码块、折叠灰、M-x 浮层、顶栏次要文字、代码卡标题/边框、表格表头/外框与输入框
  边框、mode line、isearch 命中、聊天报错；warning 等仍有少量绘制点未接 face，
  见 [theme.md](theme.md) §5.3。

### 3.4 其他

- IME 真键盘按用户确认真实桌面 fcitx 可用；合成事件与组合态管线由 `check-ime`
  覆盖。Xvfb 环境里 SDL2 没接上 fcitx，那只是该测试环境的限制，不再当作阻塞。
- 66 个审计全部进 `--full`；索引见 `dev/audits/README.md`。
- 不接 GitHub Actions；门禁只在本地/自建环境跑：`make check` / `make audit` /
  `make workspace`。

## 4. 下一步（按性价比）

1. 编辑区从 Cluffer 行布局迁到 document 节点布局（Markdown 的 annotation/run 已通）。
2. 包系统本地收口：锁文件、索引增量、autoload 生成（远程归档/签名暂不规划）。
3. 长会话首帧：虚拟化/只布局可见区，把 0.8–1.5 秒的首帧再压下去（重画已增量）。
4. IME 真键盘：真实桌面已确认可用；后续只做回归，不再作为阻塞项。
5. 包菜单/依赖回溯/启动自动加载已就绪；剩余与第 2 项相同。
6. 主题只剩 warning 等少量绘制点未接 face；主体已完成。

## 5. 相关文档

- 架构与决策：[architecture.md](architecture.md)
- document 目标模型：[document-model.md](document-model.md)
- 扩展指南：[extending.md](extending.md)
- 主题与 face：[theme.md](theme.md)
- 包系统：[package-system.md](package-system.md)
- 变更摘要：[../CHANGELOG.md](../CHANGELOG.md)
- 历史进度日志：[history/progress-log.md](history/progress-log.md)
