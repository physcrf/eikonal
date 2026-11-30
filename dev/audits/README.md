# dev/audits

> 2026-11-23 大幅收缩：门禁只保留 **8 条核心行为审计**（`make check` 跑其中 3 条）。
> 其余 `check-*` 脚本已退役、删除；需要时从 git 历史取回，不要重新加回日常门禁。

## 保留的 8 条

| 审计 | 覆盖 |
| --- | --- |
| `document-model` | document 节点/位置/注解协议，run 内编辑与撤销 |
| `document-transaction` | 事务、回滚、undo/redo 边界 |
| `document-paths` | 路径/偏移位置与编辑后映射 |
| `document-bypass` | 写路径旁路表；命令外编辑仍进事务 |
| `document-shape` | text-buffer / tree 的规范 document shape |
| `tree-editing` | tree document 的编辑与只读拒绝 |
| `file-io` | `.eikon` 页面读写、格式版本、缺包占位 |
| `api-surface` | `eikonal.api` 导出分层与签名基线 |

`--quick`（`quick-core.txt`）只跑 3 条：`document-model` / `document-transaction` / `api-surface`。

## 怎么跑

```sh
make check                          # 3 条核心 + 结构 + 构建，约 30s
make audit-weekly                   # 8 条核心，周检/发版
./dev/check-all.sh --only 'document-*,api-*'
./dev/check-all.sh --list
```

单条：

```sh
sbcl --non-interactive --load dev/audits/check-document-model.lisp
```

## 手动审计（不进核心门禁）

- `check-clim-capabilities`（CD1）：离屏 raster 设备（尺寸/scale/背景/alpha/
  像素读写/快照）、dash、cap、medium 级嵌套裁剪、文字缩放/剪切/旋转、
  sheet 变换与 medium clip 缓存、录制入口；20 项。跑法：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/audits/check-clim-capabilities.lisp
```

- `check-caret-repaint`（CR1.2）：真实（可 offscreen）frame 里包住
  `DOCUMENT-SURFACE-REFRESH` / `REPAINT-RECT` / `REPAINT-INLINE-OBJECT` 计数：
  普通右移、Shift+右扩选、公式内右移都必须 `refresh=0`；把局部重画改回整块
  `REFRESH` 时它红。3 项，手动跑：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/audits/check-caret-repaint.lisp
```

- `check-math-glyph-fallback`（GF1）：CM 槽位→Unicode 的整表检查（符号表 + 补充表
  146 条、family 2 小号定界符、箭头上下标、GUI 离屏墨迹、缺字只报一次）；43 项。
  跑法：`./dev/check-all.sh --only 'math-glyph-fallback'` 或
  `sbcl --non-interactive --load dev/audits/check-math-glyph-fallback.lisp`。

- `check-font-size`（2026-11-29）：`set-initial-font-size`、`*font-size*`/
  `*default-text-style*` 同步、`:larger`/`:normal` 折成绝对值、保存块去重；
  9 项（含新旧 config 权限与 load-init-file 集成）。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-font-size.lisp
```

- `check-editor-api-frame`（2026-11-29）：`eikonal.editor.api` 的
  `MAKE-EDITOR-FRAME` 能在运行时解析 `eikonal.editor.base:eikonal` 类并造出
  frame；3 项。防的是“收死 import 时连 frame 类名一起删掉”。跑法：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/audits/check-editor-api-frame.lisp
```

- `check-noted-errors`（2026-11-29）：`WITH-NOTED-ERRORS` 的去重表现在带次数；
  验 `CLEAR-NOTED-ERRORS`、`NOTED-ERROR-SUMMARY`、`NOTED-ERROR-COUNT` 与
  `:once` / `:all` / `:quiet` 三种策略，以及 M-x 命令注册、最近错误的 context/class/message。18 项。跑法：

```sh
sbcl --non-interactive --load dev/audits/check-noted-errors.lisp
```

- `check-hyperlink`（HX1）：`eikonal.hyperlink` 的对象/序列化/节点/度量/绘制、
  document 查询与 follow 目标、每窗状态、open/nav、Markdown resolver，以及
  “旧 eikonal.link 页面落占位、新页面往返”的硬切检查（53 项）。跑法：

```sh
sbcl --non-interactive --load dev/audits/check-hyperlink.lisp
```

- `check-presentation`（CP1 P0/P1）：节点 kind -> CLIM 类型、handle 失效（编辑/undo）、
  可见盒 record 数、点击路径模拟、stale handle 拒绝，以及 500 节/宽表的记录与耗时
  数字。尚未进 8 条核心门禁：它保护的是新脊柱的契约，等 P2/P3 的 translator/公式
  类型落地后，再按「抓到真实回归」的标准评估是否进场。

```sh
sbcl --non-interactive --load dev/audits/check-presentation.lisp
```

- `check-structured-presentation`（CP2）：list-item / code-block / quote / link 的
  kind 与 CLIM 类型、link 目标、标题升降/列表缩进/块移动/代码语言/表格行列/排序的
  节点结果与 Markdown 写回、stale link handle。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-structured-presentation.lisp
```

- `check-block-fold`（CP2b）：heading/list-item 折叠的 view-state 状态、隐藏范围、
  layout 行数、文档字节不变、光标自动展开。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-block-fold.lisp
```

- `check-chat-focus-keys`：输入框/对话区的 M-方向键必须解析到窗口焦点命令，不能被
  `document-surface-table` 继承下来的块结构键盖住；同时覆盖对话区跟底开关和
  “向下移动不能往回跳”的空行落点，确认修复没有删掉文档页面的块移动键。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-chat-focus-keys.lisp
```

- `check-eval-auto-approval`：`lisp-eval` / `eval-batch` / `lisp-load-system` /
  `lisp-load-file` 直接放行并记会话授权，`lisp-compile` 仍走审批。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-eval-auto-approval.lisp
```

- `check-export-pane-svg`（EX2/EX3）：`export-pane-svg` 命令/元数据、页面几何
  （宽高/margins/y0/y1/viewBox）、无 style 公式号不崩、三个固定公式逐字 `<g>` +
  `<path>`（无 `<text>` 回退）、CFF 轮廓（Noto CJK）与连续 20 次导出的活跃
  raster 设备归零。真实窗格在 headless 进程里显式 `@@@ 跳过`。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-export-pane-svg.lisp
./dev/check-all.sh --only 'export-pane-svg'
```

- `check-approval-choice`（AQ1）：选择框状态机（有选项才摆、上下移、多选打勾）、
  等待审批的状态文案，以及面板抛错时 `com-answer-user-question` 必须把这一问标为
  取消并清空 frame 队列。真实窗口的「1 帧内可见」仍需现场验收。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-approval-choice.lisp
./dev/check-all.sh --only 'approval-choice'
```

- `check-eikon-latex-compile`（EX4）：仓库内最小样例（6/24 两级标题、希腊/关系符、
  引用）导出 `:pdflatex`/`:cite`，两遍 `pdflatex` 断言 0 error、页数、层级计数、
  非 ASCII 只剩正文标点、`:cite` 与 `thebibliography` 一致；`:xelatex` 默认路径与
  中文拒绝也覆盖。没有 `pdflatex` 时打印 `@@@ 跳过`，不假绿。它**不随日常 8 条跑**，
  只在 `--only` 点名时登记：

```sh
sbcl --non-interactive --load dev/audits/check-eikon-latex-compile.lisp
./dev/check-all.sh --only 'eikon-latex-compile'
```

- `check-command-recovery`（ER1）：命令边界的 `:recoveries`（文件保存冲突的
  `:overwrite` / `:save-as` / `:cancel`）、agent 读线格式并重调，以及包安装
  `:skip`、聊天回合 `:retry-turn` / `:abandon-turn`、eval 与 session-edit 的
  restart 枚举。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-command-recovery.lisp
```

- `check-command-argument-types`（Q3-G1）：枚举所有用户命令声明的参数类型，断言每一
  条要么文本可解析、要么走节点 presentation accept、要么是 presentation-only；并检查
  integer / mode / minor-mode / path / command / buffer 解析成活对象、未知类型报错。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-command-argument-types.lisp
```

- `check-block-arguments`（Q3-G2a/G2b/G5）：块路径参数解析回同一个块、非法路径诊断、
  agent 路径同参、三个块命令的 `:agent-callable`、节点 presentation 的 recording 守卫、
  悬停高亮策略与 `C-h .` 命令绑定。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-block-arguments.lisp
```

- `check-harness-present`（G5 harness 侧）：`editor-present` 工具已登记、带
  `path` 参数。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-harness-present.lisp
```

- `check-present-block`（G5）：`eikonal-block:` 链接执行/失效、持久路径 URL
  编解码、命令存在、普通字符串链接不回归。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-present-block.lisp
```

- `check-link-underline`：`:LINK` / `:UNDERLINE` 属性解析成下划线，普通文字不画。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-link-underline.lisp
```

- `check-l5-scroll`（L5）：滚动偏移后版面整体平移、同一版面两个窗格绘制一致。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-l5-scroll.lisp
```

- `check-l5-selection`（L5）：跨多个子式的选区在 piece 窗口内被裁剪、下一片仍有
  底色。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-l5-selection.lisp
```

- `check-multi-object-copy`（P4）：跨两个公式 / 公式+文本的混合选区复制裁剪。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-multi-object-copy.lisp
```

- `check-ime-composition`：IME preedit 下划线、2px 光标与文字绘制（raster）。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-ime-composition.lisp
```

- `check-l5-raster`（L5）：raster 后端画 piece，逐像素确认裁剪不越界、整条公式
  确实更宽。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-l5-raster.lisp
```

- `check-chat-warning`：聊天打断用 `warning` face、助手正文用 `chat-assistant`
  face、思考仍用折叠灰。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-chat-warning.lisp
```

- `check-block-run-attrs`（块内编辑）：run 内替换后插入 text-run 的 `:attributes`、
  祖先块属性、块内 `:presentation` 注解是否保留并随插入长度平移 offset，以及
  文本顺序与光标落点。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-block-run-attrs.lisp
```

- `check-page-bridge`（页面身份）：tree 页面的 session 描述（kind/path/name/
  format）与序列化，确认 agent 的页面列表/读取面不再只认 buffer。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-page-bridge.lisp
```

- `check-documentation-coverage`（Q3-G4）：命令 / 模式 / face / object kind / 文档格式
  的文档槽覆盖率，任何一类缺说明就红。手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-documentation-coverage.lisp
```

- `check-formula-presentation`（CP3 P0/P1/P2/CP3c）：公式 source box 的 presentation
  记录、子式/算子 internal path、handle/kind/type、公式盒几何、formula-copy、
  wrap/replace 与 session-undo；算子字形（sin/+）也已覆盖。
  手动跑：

```sh
sbcl --non-interactive --load dev/audits/check-formula-presentation.lisp
```

## 跨仓审计（不在核心门禁）

`make packages` 仍调用这三个，它们不属于上面的 8 条：

- `check-package-workspace`
- `check-eikon-cross`
- `check-auto-load`

## 约定

- 只保留能抓“数据坏了/契约断了”的审计；UI 外观、agent 工具、布局、计数和风格不再进日常门禁。
- 新增审计必须先有它抓到的真实 bug，或一条会红的种子；否则不加。
- 连续 30 天没有抓到真 bug 的审计，优先退役。
- `*.log` / `_failure-*` 是本地运行产物，已 gitignore。
