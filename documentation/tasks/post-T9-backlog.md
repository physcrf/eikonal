# T1–T9 之后的缺口队列（P8 候选）

> 状态：draft（提案，2026-10-29，未排期、未登记）；最后核对：2026-10-29。
>
> 本文只回答一个问题：**document-first（T1–T9b）跑完之后还缺什么、按什么顺序做。**
> 能力与缺口的**事实**仍只在 [status.md](../status.md) 维护；本文是**队列**，不是
> 状态表，也不复制能力矩阵。合入前由集成者决定是并入
> [tasks/README.md](README.md) 还是另开 P8 段。
>
> 缺口来源三类：
>
> - **(a) 显式排除**：[tasks/README.md](README.md) §8、[document-first-plan.md](../document-first-plan.md) §8；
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
| T8 | 删 fundamental view/syntax、旧聊天窗格、重复折行实现 |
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

剩余步骤（与 [T8](T8-remove-legacy.md) 的「下一步」一致）：删死分支 → 删兼容层与
导出 → `mode.lisp` 不再造 fundamental view → 删聊天旧窗格 →
删 `view/fundamental` 与 `syntax/fundamental`。做完再进 C1–C6。

### 1.1 收口波次（C1–C6）

T8 删完旧栈、T9b 合入后**先做这一波，不要立刻开新功能**。

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| C1 | 性能阈值进 `make audit`：20k 行键入、120 条聊天一帧、滚动；基准已有，差"失败即红" | 规划 §3.7；T1 bench | 0.5 轮 |
| C2 | parity 退场：旧实现删除后 shadow 对照不可用，改成"冻结 fixture + 随机编辑 property"常态化 | 规划 §3.7；T4/T5b 已有雏形 | 0.5 轮 |
| C3 | 行索引仍每次同步重建前缀和（O(行数)）；Fenwick 只在实测需要时上 | tasks/README §7.3 | 0.5 轮（含实测） |
| C4 | 文档/版本收口：`status.md` 矩阵、`CHANGELOG.md`、规划阶段状态、`releases/0.2.0.md`、六包 `:api-version` 对齐 | tasks/README §8；T9a | 0.5 轮 |
| C5 | 兼容层清单：`inline-object-metrics` 保留期、`eikonal.api` 旧入口、`C-c C-r` 新语义（D1=A） | T9a；D1 | 0.5 轮 |
| C6 | 发布清单固定：四套门禁 + `dev/build-package-archive.sh` + 归档安装；无 CI 是刻意的 | tasks/README §5/§8 | 0.5 轮 |

## 2. 编辑内核（P8.1）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| K1 | **公式节点写路径**：公式节点仍是原子 item，跨行/块布局仍按行；升级为真实节点，参与事务与断行 | status §3.1「直接编辑的下一层」、矩阵两处 🟡 | 3–4 轮 |
| K2 | 直接编辑（不在命令里）与跨缓冲区编辑仍走 Cluffer 回落；T7 只扫命令层 | status §3.1 | 1–2 轮 |
| K3 | 严格任意乱序 undo：单独立项，不混进迁移 | status §4 | 3–5 轮 |
| K4 | 主编辑区与独立 surface 窗口的窗口位置同步 | status §3.1 | 0.5–1 轮 |
| K5 | 真机 IME 回归（fcitx 实桌面；离屏 Xvfb 不覆盖） | status §3.1/§3.4 | 0.5 轮（人工） |
| K6 | 少数全局命令的 surface 版本 | status §3.1 | 0.5–1 轮 |
| K7 | line view 终局：D1=A 只读源码视图后，命令表删到什么程度、`C-c C-r` 还留不留 | 规划 §8-3；D1 | 0.5 轮（T8 时定） |
| K8 | Markdown：表格列宽/合并/跨行未做；源码 span 是否升级为树 | status §3.1；规划 §8-1 | 2–3 轮（按需求） |
| K9 | Cluffer 是否换 rope / piece table | 规划 §8-2 | 远期，不排期（替换点单一） |

## 3. 排版（P8.2）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| L1 | **Knuth-Plass 断行**：规划说"放到 P7"，但 P7（T9a/T9b）没有这个任务，实际落空 | 规划 §3.4 vs §4 表 | 2–3 轮 |
| L2 | 两端对齐、连字符、CJK 间距：T9b 标"可选"，默认不会做 | T9b §3 | 1–2 轮（按需） |
| L3 | 块盒完整化：T9b 按优先级只要求"先只读渲染、挑一种块盒"；表格/引用/代码/列表的完整盒模型与结构编辑联动没接 | T9b「已知坑」；规划 §8-4 | 2–3 轮 |
| L4 | 分页/打印产品化：T9b 只做最小 `.eikon`→PDF 示例；正式导出、打印、页眉页脚未做 | T9b 目标 1；eikonal.pdf 只读查看器 | 2–3 轮 |
| L5 | 公式参与正文断行（共享盒协议） | 规划 §3.8 远期 | 等 K1 |
| L6 | 图片盒适配器：T9a 只承诺 math，image/link 是"可选" | T9a 目标 4 | 1 轮 |
| L7 | 表格语义进断行器 | 规划 §8-4 明确不在 P2 | 等 L3 |
| L8 | **typeset 样式/注解**：`typeset-document` 没有 `style-context` 调用方，text-box 的 `style`/`ink` 是 NIL；`node-attributes` 与 annotation（Markdown 标记、搜索高亮、链接色）在 surface 上不生效；`check-render-nodes` 的注解像素检查在 typeset 路径上失败。这是旧 `draw-document` 兼容层还不能删的原因 | T8 审计迁移时发现（2026-10-30） | 2–3 轮（引擎按 span 切 style + paint 用 ink/背景） |

## 4. 图片（P8.3，独立仓 `../eikonal.image/`）

T1–T9 完全不碰这条线；现状只有"懒解码 + FIFO(32) + 占位"。

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| I1 | P0 默认可用：懒加载 bitmaps、显式 `:format`、魔数 sniff、占位写原因 | image.md §4 P0 | 0.5–1 轮 |
| I2 | P1 正确性与资源：归一化 8-bit RGBA、大小/像素上限、共享 LRU 缓存 | image.md §4 P1 | 1 轮 |
| I3 | P2 尺寸与入口：`width`/`max-width`、`M-x insert-image`、后缀查看器、alt 进 undo | image.md §4 P2 | 1 轮 |
| I4 | P3 SVG 后端：`rsvg-convert`、超时/上限、缓存键 | image.md §4 P3 | 1–2 轮 |
| I5 | P4 体验：异步解码/缩略图、聊天图片相对路径、Markdown 图片对象化、剪贴板/拖放 | image.md §4 P4 | 2 轮 |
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
| A1 | **dired**：设计文档完整（数据模型/键位/文件操作/P0–P3），代码为零 | dired.md §9 | 4–6 轮 |
| A2 | Info 阅读器：status 标 ⛔，建议只做最小解析器 | status 矩阵 | 0.5–1 轮 |
| A3 | 其他语言包：⛔，等 Markdown 模板稳定（T5b/T9a 之后可重估） | status 矩阵 | 每语言 2–3 轮 |
| A4 | LSP 客户端：补全 provider/浮层/异步源已有，LSP 未接 | status 矩阵「补全」 | 2–4 轮 |
| A5 | 链接：文档内锚点与反向链接，目前是非目标 | link-system §2 | 按需 |
| A6 | 主题：warning 等少量绘制点未接 face | status §3.3；theme.md §5.3 | 0.5 轮 |
| A7 | 聊天长会话首帧仍线性（800 条约 0.8s，1600 条约 1.5s） | status §3.2 | 1–2 轮 |
| A8 | 聊天产品化之外的其它面板 | tasks/README §8 | 按需求 |

## 7. 发布（P8.6）

| 编号 | 缺口 | 来源 | 估计 |
| --- | --- | --- | --- |
| R1 | 0.2.0 版本号、tag、发布说明（各包清单仍标 0.1.0：六包之外还有 pdf/ebib/latex） | tasks/README §8；remaining-work §0 | 0.5 轮 |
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
| [tasks/README.md](README.md) §8 | 显式排除清单 |
| [document-first-plan.md](../document-first-plan.md) §3.4/§3.7/§3.8/§8 | 断行、门禁、盒互操作、未决问题 |
| [tasks/T5b](T5b-surface-consumers.md)–[T9b](T9b-pagination-blocks.md) | 各任务的「已知坑」「已知边界」 |
| [image.md](../image.md) | 图片 P0–P4 |
| [dired.md](../dired.md) | dired P0–P3 |
| [command-layer.md](../command-layer.md)、[mode-system.md](../mode-system.md)、[package-system.md](../package-system.md)、[architecture.md](../architecture.md) | 包/命令/模式侧的未做项 |
| `../eikonal.pdf/README.md` | PDF 查看器现状（只读、无注解/搜索/表单） |
