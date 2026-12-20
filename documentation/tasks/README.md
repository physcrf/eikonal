# 任务

> 状态：current；最后核对：2026-12-21。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消留档）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [DE1 generic 文档元素集](DE1-document-elements.md) | completed | 2026-12-19 DE1.1/DE1.2 已实现；DE1.3 核心对象/页面/编号/标记/LaTeX 导出、文末只读注文区、正文 object-edit、注文内引用源与带 label 行内/块级目标已实现（待作者确认；`:footnote-marker` 槽已由 DE2.6 提供，两面 inline 样式进入绘制/注文区，LaTeX 自定义标记使用局部 thefootnote），DE1.4 EX1 前六片 + EX2 定理 + EX3 主题索引 + EX4 术语表 provider 样例已实现（自定义 block/inline kind 的引用/编号、导出/生成块/页面形式 hook、theorem 7/0、thematic-index 7/0、glossary 6/0、provider 实框样张 7/0、provider 前缀 4/0；其余 provider 与作者确认待做）；make test 388/0、typesetting 6424/0、eikon footnote 29/0、book 77/0、format 61/0、figure 48/0、front-matter 19/0、cross-reference 30/0、include 52/0、theorem 7/0、thematic-index 7/0、glossary 6/0、provider 实框样张 7/0、provider 前缀 4/0、export/latex tests 15/0；footnote GUI 8/8、footnote-edit GUI 10/10；待作者效果确认 |
| [DE2 导言纯函数、展示槽与文档构造](DE2-preamble-display-functions.md) | completed | 2026-12-19 DE2.1 运行时/注册表、DE2.2 文档构造/输出校验已实现（`eikonal.display` 65/0）；DE2.3 标题三槽/原始计数器/页面 `:functions`/`:helpers`/TOC、引用、布局接入/缓存/style 切换/带样式 inline 标题标签版面与 TOC 及交叉引用运行样式（含 script/strikethrough、stream 字体宽度）、函数/helper 编辑命令（含离屏 frame 验收）、展示 helper provider `:requires` 推导、缺 provider 字段页面只读打开及页面/style 标题显示/`:levels` 覆盖导出显式报错已实现（待作者效果确认；删除线/交叉引用视觉待确认）；DE2.6 脚注 marker 槽已实现（默认/覆盖/内部显示；reference/text 两面 marker 的 inline 样式均已进入绘制/注文区；LaTeX 自定义 marker 使用局部 thefootnote）；DE2.4 列表 marker、公式编号/label、交叉引用 reference-label、图表/代码 object-name/number/caption-prefix 槽已实现（待作者效果确认；列表 marker、caption-prefix 与公式 label 的 inline 样式已进入版面，LaTeX 自定义列表/公式标记已支持；旧 :caption 兼容路径的题注前缀也保留 inline 样式）；DE2.5 front-matter-label/metadata-label/toc-entry/list-of-entry 已实现（待作者效果确认；front-matter label 与 metadata label 的 inline 样式已进入版面/标题页；只读 snapshot 对象与显式 revision token 已实现）；DE2.7 citation-label numeric/author-year（含 inline 样式 runs）、bibliography-entry、bibliography-content、LaTeX 文献条目导出、title-page-content 与 TOC/图表目录/索引 generated-block-content 整体生成已实现（`check-eikon-display-slots` 78/0、figure 48/0；待作者效果确认与生成槽 schema 确认） |
| [DD1 绘图 DSL 数据源、映射与刷新](DD1-drawing-dsl-data-sources.md) | completed | DD1.1–DD1.3 已实现：数据声明/CSV/TSV/表达式/for-each、文件快照+内容哈希缓存、活动绘图 watcher 与 `sweep-drawing-data`、GUI watch tick 自动刷新、错误恢复、手动重读、导出依赖/数据身份哈希（`check-drawing-data` 34/0、watch 15/0、自动刷新探针 4/0、export 6/0）；待作者效果确认（子秒 stamp/异步读取为已知限制） |
| [SE1 自修改与自扩展](SE1-self-modification-extension.md) | in-progress | 2026-12-19 工具/进程层实现完成：边界清单/审计、pending-restart 与 supervisor、能力目录/事务/工具桥、lisp-inspect 自我模型、FASL 隔离/provenance、定义快照回滚、样例开发扩展；`make self-modification` 42/0 + supervisor 通过；外部 OS 隔离与 GUI 效果确认待做 |
| [MF1 数学字符分类缩放规则](MF1-math-character-scaling.md) | completed | 2026-12-19 §7 清点、§8 接入设计、§9 数据层、§10 第一片 simple/fallback、§11 第二片 big-op、§12 alphabet、§13 composite、§14 fence/radical、§15 mode 公式属性/页面往返、§16 离屏 GUI 验收、§17 9/8/6 光学设计已实现：全部 110 个已用字形有模式映射，`.eikon` 可持久化 mode 公式，离屏 editor frame 样张 6/6；9/8/6 按 effective stream text size 重排并保留对象身份（optical probe 11/11）；§19 文档级 preamble `:mnsymbol-p`、插入默认与 §20 UI 切换命令已实现（page probe 21/21）；280/280 mode probe、eikon format 61/0、make test 388/0、typesetting 6424/0、math 678/0；剩余最终 PDF 页面并排视觉验收，作者确认待做/待确认（PDF 清单/源命令 corpus 数据层校验已通过） |
| [MF2 main_v1.tex 公式的 LaTeX 默认字体基准](MF2-latex-default-math-baseline.md) | completed | MF2.1/MF2.4 全量导入；display 142 与 inline 2678 最终重导/重比均 0 失败、0 clipping；CM cmr/cmmi/cmsy/cmex/cmmib/cmbx 与 MSAM/MSBM 真轮廓已接，`\lesssim`/`\gtrsim`/`\mathbb` 不再走 FreeSerif；SVG 导出、cases 30pt 花括号与 `\text` 宿主正文已落地（CM 基准可关闭）；display H/D max 1.000、IoU median 0.578，inline IoU median 0.7707；离屏 frame 样张无缺字；待作者效果确认 |
| [RD2 渲染效率：块记录与整页重录](RD2-rendering-efficiency.md) | completed | RD2.0–RD2.2 已落地；RD2.3 采用“安全恢复页复用”路径完成，页复用默认开启（`check-page-reuse` 6/6，代表样本 retained 13ms vs 强制重录 33ms，同页滚动复用同一 content record、像素一致）；块记录跨页缓存作为后续优化保留；待作者效果确认 |
| [RD3 图片对象绘制与显示缓存](RD3-image-rendering-cache.md) | completed | RD3.0 缩放修复、RD3.1 显示尺寸 pattern 缓存、RD3.2 渲染后端快速路径已落地；RD3.4 与页复用整合通过（Figure 4 图片页首绘 69ms、retained 15ms、强制整帧重录 34ms，均 <500ms）；RD3.3 清晰度复核后保持 96dpi 显示、不改默认 DPI；待作者效果确认 |
| [LQ1 Lisp 惯用法、错误恢复与长期可维护性](LQ1-lisp-idioms-and-maintenance.md) | in-progress | 2026-12-20 开窗；LQ1.1 部分完成（`error-policy.md`、保存/页面加载/命令边界的恢复点、恢复项去重；第六批测试 teardown/post-commit clamp/formula metadata/repair-finish metadata 标注后 `ignore-errors` 829/885，未标注 56（基线约 865）；剩余全部在生产代码，集中在 eval-agent package checkpoint/revert、harness reconcile-permission/capability-gate/repair-attempt/finish verdict、math commit/input 主路径、package initialize/promote、eval-form timeout、verification identity、eikon generated-block/sweep、editor-apply-edit，需要 handler-case/restart 或作者确认）；LQ1.2 完成试点（focus/document/file-io 设计链接）；LQ1.3 完成（`make normal-check` 一条命令、摘要、坏 pin/坏检查验证）；LQ1.4 完成 file-io 试点（删 `*force-save*`，显式 `&key force`）；LQ1.5 完成（SBCL 扩展边界清单 + `focus/manager.lisp` 拆出 543 行 `manager-path.lisp`，manager 1391→849 行） |
| [SE2 自开发模式：活镜像状态、验收独立性与重启闭环](SE2-self-development-workflow.md) | completed | 2026-12-20 SE2.1–SE2.5 全完成（待作者效果确认）：覆盖表与诚实回滚状态（`:COMPLETE`/`:PARTIAL`/`:RESTART-REQUIRED`）、`PROBE-SOURCE` 与 `self-check`/`owner-acceptance`、重启后 `last-restart` 摘要与待验证项（默认只提示）、`make tool-surface` 生成物与去旧计数、本地 `loop-log.sexp` 回滚率/重启/失败分布；探针：`check-repair-attempt` 21/0、`check-probe-provenance` 7/0、`check-restart-continuation` 7/0、`check-tool-surface` 39/0、`check-selfdev-loop-log` 11/0；待作者效果确认（L2/L3 是否强制 owner 探针、是否自动续跑、工具步数未采集） |
| [RD4 显示热路径：脏区、默认端口与输出记录平移](RD4-display-hot-paths.md) | completed | 2026-12-20 开窗；RD4.1 已测（去整 pane 补报，present 面积/p50 不变，性能目标未达）；RD4.2 完成（offscreen/X11/Wayland soft/hw 六组对照：hw 滚动 p50 6ms vs soft 7–9ms，默认搜索顺序改 hw→soft 并回退；eikonal.clim `cebfd3c`、pin 更新；真实 X11/Wayland 与三套件通过）；RD4.4 调查完成（redisplay 来自独立 info 窗格刷新，保留）；RD4.6 完成（背景 alpha=#ff 时用 `%lerp` 快路，glyph 合成采样 108/2910→73/2780，`OCTET-BLEND-FUNCTION*` 采样消失；eikonal.clim `a14c31e`）；RD4.5 完成（轴对齐直线/矩形精确多边形快路 + 像素对照 96/0，`AA-STROKE-PATHS` 194/2843→163/2804，eikonal.clim `29b9c17`）；RD4.3 完成（setter 快路：with-output-record-offset 直接读 bounding rect、displayed 非 redisplay 跳过 bbox、gs-ink 常量 design 跳过 transform-region；translate 314/2804→268/2831、setter 339→286；eikonal.clim `5ade304`；交互/页复用/像素探针通过，两个 click 探针失败为基线既有） |

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在上表登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
- 任务效果确认后（或 `dropped`）：从本目录删除任务页、在本表移除，
  不建 `archive/`、不打包；历史查 git 提交历史。
