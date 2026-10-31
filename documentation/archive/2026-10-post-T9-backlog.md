# T1–T9 之后的缺口队列（P8 候选）

> **归档**：2026-10-31 从 `documentation/tasks/post-T9-backlog.md` 移入。
> 0.2.0 已收掉其中大部分（T8、K1、I5、A2、R1）；本文作为当时的排队依据保留，
> 不再逐条更新。未完成项以 [../status.md](../status.md) §3 为准。
>
> 状态：draft（提案，2026-10-29，未排期、未登记）；最后核对：2026-10-29。
>
> 本文只回答一个问题：**document-first（T1–T9b）跑完之后还缺什么、按什么顺序做。**
> 能力与缺口的**事实**仍只在 [status.md](../status.md) 维护；本文是**队列**，不是
> 状态表，也不复制能力矩阵。合入前由集成者决定是并入
> [tasks/README.md](../tasks/README.md) 还是另开 P8 段。
>
## 进度（2026-10-30）

- **已完成**：C1–C6（收口）；I1–I4（图片 P0–P3：默认可用、上限/缓存、尺寸/insert-image/
  image-open、SVG）；I5 的"聊天图片按会话锚点解析"；L1（`:line-break :optimal`）；
  L2 的"两端对齐"；A7（聊天首帧）；T8 的 layout 兼容层删除与 L8 样式/注解。
- **剩余大项**：T8 聊天旧窗格与 fundamental view 迁移；K1 公式节点写路径；
  I5 异步解码/剪贴板；L2 连字符/CJK 间距；A1 dired（设计需先改：是否改用 document
  surface，避免给待删的 fundamental view 添新依赖）；A4 LSP；K3 乱序 undo；P1/P2。

> 缺口来源三类：
>
> - **(a) 显式排除**：[tasks/README.md](../tasks/README.md) §8、[迁移期规划（归档）](../archive/2026-10-document-migration.md) §8；
> - **(b) 最小/只读/可选残留**：任务只做到"能用/先只读/可选"，如 T9a/T9b；
> - **(c) 文档承认但没排进任何任务的技术债**：status §3 与各任务「已知坑」。

## 0. 先划清：这些不算"规划之后"

以下仍是 T1–T9 自己的目标，只是还没做完；不要当成新缺口重复立项。

| 任务 | 还差什么 |
| --- | --- |
| T5b | 删 `document-layout.lisp` / `draw-document` 侧信道；消费者迁移（document-editor、isearch、聊天 caret、补全浮层）；D1=A 的 `C-c C-r` 只读源码视图接线 |
| T5c | 聊天 surface viewport/钉尺寸/跟底，默认重新打开；旧窗格留 T8 |
| T6 | 主编辑区走 typeset 的交互回归 + 性能门禁（不是"再切一次路径"） |
| T7 | 命令层扫描：表达式变换/transpose/多行局部替换改走 `session-edit`；undo 只留一条历史 |
| T8 | 删 fundamental view/syntax、旧聊天窗格、重复折行实现（**进度**：T8a 表迁移、T8b-1 行缓存并入 base、T8c-2①/② 聊天摊平投影 + GUI 切换已落地；旧窗格删除（T8c-3）待手工冒烟） |
| T9a | `typesetting.md`、API v6、盒协议、math 适配器 |
| T9b | 分页查询、最小 `.eikon`→PDF 示例、块盒（先只读、一种块） |

## 1. 收口波次（P8.0，约 1 轮）

### 1.0 前置：T8 收尾（进行中，2026-10-30）

T8 是计划内唯一没结的任务：旧栈（fundamental view/syntax、聊天旧窗格、
`draw-document` / `layout-document` 兼容层）还在。第一步已完成（commit `989622f`）：
对象点击失败的根因是**审计的 x 少加了 inset**，命中代码本身正确；surface 与
document-window 现在只走 typeset，`*document-surface-typeset-p*` 开关已删，
`check-document-surface` 57/0、`check-document-window` 34/0、
`check-document-editor-window` 15/0、`check-typeset-surface` 16/0。

进度：死分支、`layout-document`/`draw-document` 兼容层与导出已删（`document-layout-box`
命中框留在 surface），相关审计迁到 typeset 或删除。剩余：`mode.lisp` 不再造
fundamental view → 删聊天旧窗格 → 删 `view/fundamental` 与 `syntax/fundamental`。
做完再进 C1–C6。

### 1.1 收口波次（C1–C6）

T8 删完旧栈、T9b 合入后**先做这一波，不要立刻开新功能**。

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| C1 | **已完成**（2026-10-30）：`check-layout-perf` 8 项进 `make audit`；旧 `layout-bench` 删除 | 规划 §3.7；T1 bench | 已完成 |
| C2 | **已完成**：冻结 fixture（`check-typesetting-parity`）+ 随机编辑 property（`typesetting/test/incremental.lisp` 的 `random-edits-match-fresh`）都在门禁里；旧实现不再参与对照 | 规划 §3.7 | 已完成 |
| C3 | **已实测，暂不需要**：20k 行改一行 17ms（阈值 400ms），前缀和重建不是瓶颈；Fenwick 留到 10 万行级再评估 | tasks/README §7.3 | 已完成 |
| C4 | **已完成**（2026-10-30）：`status.md` API v6/清单版本、规划头、`releases/0.1.9.md`（进行中）对齐 | tasks/README §8；T9a | 已完成 |
| C5 | **已完成**：剩余兼容层清单（聊天旧窗格、fundamental view/syntax、inline-object-metrics、命中框）写进 T8 文件 | T9a；D1 | 已完成 |
| C6 | **已完成**：清单固定在 `releases/0.1.9.md` §3；`make packages` 2026-10-30 通过（删 `draw-document` 后六包仍可加载）；workspace/归档留到发布前 | tasks/README §5/§8 | 已完成 |

## 2. 编辑内核（P8.1）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| K1 | **K1a + K1b-1 + K1b-2a/2b 已落地**（2026-10-30，`eikonal.math/formula-nodes.lisp`，`check-formula-nodes` 33 项）：只读节点树、文本位置 ↔ 子式路径、节点替换原语、命令提交换节点（旧对象退回 BEFORE、编辑状态跟到新对象、无 `:inline.object` 能力时退回 object-edit、按节点下标在 undo/redo 后重新解析）。剩余 K1c-2b 的命中/绘制递归与断行单元；K1b-2c、K1d 已落地，K1c-2b 的 math 侧（子式盒带路径）与 core 侧（版面接住子盒树）也已落地；K1c-1（断点单元 + 公式编辑增量排版）、K1c-2a（core 盒提供者 + 公式 TeX 盒）与 K1c-2b 第 1 步（core 打包原语 + API 导出）已落地 | [formula-nodes.md](../formula-nodes.md) §3.1–§3.3 | 剩余 2 轮 |
| K2 | 直接编辑（不在命令里）与跨缓冲区编辑仍走 Cluffer 回落；T7 只扫命令层 | status §3.1 | 1–2 轮 |
| K3 | 严格任意乱序 undo：单独立项，不混进迁移 | status §4 | 3–5 轮 |
| K4 | 主编辑区与独立 surface 窗口的窗口位置同步 | status §3.1 | 0.5–1 轮 |
| K5 | 真机 IME 回归（fcitx 实桌面；离屏 Xvfb 不覆盖） | status §3.1/§3.4 | 0.5 轮（人工） |
| G0 | **审计契约**（2026-10-30）：`check-all.sh` 的 `run_audit` 现在同时看**退出码**与**输出**（`@@@ 失败`/`失败数 = N`/`@@@ FAILED`），任何一个审计红了整条门禁就红；新增静态审计 `check-audit-contract`（每个脚本必须有失败退出路径），36 个脚本补上 `uiop:quit`，`check-package-runtime` 的 API 版本断言从 6 改回 7 | `make audit` 不再有「红着但全绿」 | 0.5 轮 |
| K6 | **进行中**（2026-10-30）：`C-_`/`C-?` 走 session 的 document 历史；`C-x C-w` 在 surface 上另存 buffer document；`M-r` 查询替换在 surface 上对 session 的 document 做（`query-replace-session`，事务/撤销同一套）；`check-isearch` 21 项 | status §3.1 | 0.5–1 轮 |
| K7 | line view 终局：D1=A 只读源码视图后，命令表删到什么程度、`C-c C-r` 还留不留 | 规划 §8-3；D1 | 0.5 轮（T8 时定） |
| K8 | Markdown：表格列宽/合并/跨行未做；源码 span 是否升级为树 | status §3.1；规划 §8-1 | 2–3 轮（按需求） |
| K9 | Cluffer 是否换 rope / piece table | 规划 §8-2 | 远期，不排期（替换点单一） |

## 3. 排版（P8.2）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| L1 | **已完成**（`67beebf`）：`:line-break :optimal` 的 DP 断行（空白/CJK/对象断点、余量平方和、超长退回贪心）；默认仍是贪心；surface 已暴露 `*document-surface-line-break*` 可切，等视觉验收再定默认 | 规划 §3.4 | 已完成（opt-in） |
| L2 | **大部分完成**：两端对齐（`84c8f6d`）、CJK/拉丁间距（`a93db16`，`:cjk-spacing`/surface 开关）；只剩连字符（需要词典/模式） | T9b §3 | 剩余按需 |
| L3 | 块盒完整化：T9b 按优先级只要求"先只读渲染、挑一种块盒"；表格/引用/代码/列表的完整盒模型与结构编辑联动没接 | T9b「已知坑」；规划 §8-4 | 2–3 轮 |
| L4 | 分页/打印产品化：T9b 只做最小 `.eikon`→PDF 示例；正式导出、打印、页眉页脚未做 | T9b 目标 1；eikonal.pdf 只读查看器 | 2–3 轮 |
| L5 | 公式参与正文断行（共享盒协议） | 规划 §3.8 远期 | 等 K1 |
| L6 | 图片盒适配器：T9a 只承诺 math，image/link 是"可选" | T9a 目标 4 | 1 轮 |
| L7 | 表格语义进断行器 | 规划 §8-4 明确不在 P2 | 等 L3 |
| L8 | **typeset 样式/注解**（**已完成 `8582199`**）：引擎按注解端点切 text-box、合成节点/注解属性，text-box 带 context，paint 用 ink/底色/删除线；`check-render-nodes` 在 typeset 路径 27/0 | T8 审计迁移时发现（2026-10-30） | 已完成 |

## 4. 图片（P8.3，独立仓 `../eikonal.image/`）

T1–T9 完全不碰这条线；现状只有"懒解码 + FIFO(32) + 占位"。

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| I1 | **已完成**（`eikonal.image` `f2f2108`）：懒加载 bitmaps、显式 `:format`、文件头 sniff、占位写原因；测试 25+16 项 | image.md §4 P0 | 已完成 |
| I2 | **已完成**（`eikonal.image` `79caf42` + `eikonal.clim` `b1b99a1`）：16 位/浮点归一化、文件/像素上限（PNG/GIF/JPEG 头）、缓存字节预算 | image.md §4 P1 | 已完成 |
| I3 | **已完成**（`a7f61af`、`70050e6`）：显示尺寸、`insert-image`、`image-open` 只读查看器、alt 进 undo；页宽自适应/预缩放缓存留到 P4 之前的实测再定 | image.md §4 P2 | 已完成 |
| I4 | **已完成**（`1d4b819`）：固有尺寸（px/pt/pc/mm/cm/in/viewBox）、`rsvg-convert -w`（≤4096、20s）、缓存键带目标宽、缺工具占位 | image.md §4 P3 | 已完成 |
| I5 | **大部分完成**：聊天图片相对路径（`333fd8f`/`d783181`）、页宽自适应等比缩小（`ac7b4b3`/`6184f16`）；异步解码/缩略图、Markdown 图片对象化、剪贴板/拖放待做 | image.md §4 P4 | 剩余 1–2 轮 |
| I6 | 远程 URL 抓取 | image.md §2 | 不做 |

## 5. 包与运行时（P8.4）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| P1 | autoload 生成、包索引增量 | status §3.3 | 2 轮 |
| P2 | 锁文件 v2：恢复/同步、参与求解；现在只有快照与漂移告警 | status §3.3 | 2 轮 |
| P3 | 运行时加载器不做依赖检查（只有安装层做） | architecture §4.4 | 1 轮 |
| P4 | 第三方包命令按 user/internal 约定迁移；`DEFINE-MODE :keys` 未强制校验 | command-layer §6 | 1 轮 |
| P5 | 设置持久化未做；ASDF 无 unload，只能撤注册表 | architecture §1.2/§4.4 | 按需 |
| P6 | HTTP 归档/签名/tar/`package-vc` | package-system §1.2 | 不做 |

## 6. 应用层（P8.5）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| A1 | **P1 完成**（`4e93655`）：P0 的命令/入口 + `s`/`S` 排序、`(` 详情、`.` dotfiles；25 项审计。**P0–P2 完成**（`d06c001`…`fde5aaf`）：列表/命令/排序/详情/标记/删除/复制/改名/建目录。`C-x C-j`、`C-x C-f` 目录进 dired（`6cb3cef`）；38 项审计。剩余鼠标、逐行着色、wdired | dired.md §9 | 基本完成 |
| A2 | Info 阅读器：status 标 ⛔，建议只做最小解析器 | status 矩阵 | 0.5–1 轮 |
| A3 | 其他语言包：⛔，等 Markdown 模板稳定（T5b/T9a 之后可重估） | status 矩阵 | 每语言 2–3 轮 |
| A4 | LSP 客户端：补全 provider/浮层/异步源已有，LSP 未接 | status 矩阵「补全」 | 2–4 轮 |
| A5 | 链接：文档内锚点与反向链接，目前是非目标 | link-system §2 | 按需 |
| A6 | **已完成**（2026-10-30）：缺包对象占位接 `error` face（`foreign-object-ink`），`check-theme` 39 项；其余绘制点此前已接 | status §3.3；theme.md §5.3 | 已完成 |
| A7 | **已完成**（`a05be5b` 起）：surface 首帧 800 条约 14ms，绘制只走视口；旧 0.8s 只在 fallback 路径 | status §3.2 | 已完成 |
| A8 | 聊天产品化之外的其它面板 | tasks/README §8 | 按需求 |

## 7. 发布（P8.6）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| R1 | **已完成**（2026-10-31）：六包 + pdf/ebib/latex + typesetting/主题清单统一 `0.1.9`，`releases/0.1.9.md` 发布说明 | tasks/README §8 | 已完成 |
| R2 | 发布前四门禁 + 归档安装走一遍（无 CI，刻意） | tasks/README §5 | 0.5 轮 |

## 8. 建议顺序

1. **P8.0 收口**（C1–C6，约 1 轮）：先让"删除旧栈之后"的门禁与文档立住。
2. **P8.1 公式节点写路径**（K1，3–4 轮，单窗口）：迁移之后最大的架构台阶；
   T7 的事务 + T9a 的盒协议正好是前置。
3. **P8.3 图片 P0–P2**（I1–I3，约 2–3 轮，可并行）：独立仓，文件不相交，
   且 L6 的图片盒适配器会顺带被需要。
4. **二选一**：A1 dired（4–6 轮，用户可见）或 K3 严格乱序 undo（3–5 轮，内核正确性）。
   若要 0.2 有"新东西"，选 dired；若近期 undo 投诉多，先 K3。
5. **按需求**：L1–L4 排版能力上探、A4 LSP、K8 Markdown 表格、P1–P5 包侧。
6. **不排期**：A2/A3（⛔）、I6/P6（不做）、K9（远期）。

## 9. 来源索引

| 文档 | 提供 |
| --- | --- |
| [status.md](../status.md) | 能力矩阵与已知缺口（唯一事实源） |
| [tasks/README.md](../tasks/README.md) §8 | 显式排除清单 |
| [迁移期规划（归档）](../archive/2026-10-document-migration.md) §3.4/§3.7/§3.8/§8 | 断行、门禁、盒互操作、未决问题 |
| [迁移期任务（归档）](../archive/2026-10-document-migration.md) T5b–T9b | 各任务的「已知坑」「已知边界」 |
| [image.md](../image.md) | 图片 P0–P4 |
| [dired.md](../dired.md) | dired P0–P3 |
| [command-layer.md](../command-layer.md)、[mode-system.md](../mode-system.md)、[package-system.md](../package-system.md)、[architecture.md](../architecture.md) | 包/命令/模式侧的未做项 |
| `../eikonal.pdf/README.md` | PDF 查看器现状（只读、无注解/搜索/表单） |
