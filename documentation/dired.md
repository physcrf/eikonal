# Dired（仿 Emacs 的目录编辑器）

> 状态：current；最后核对：2026-12-21。相关：mode-system.md、[architecture.md](architecture.md)、
> help-system.md（只读列表与 presentation 的先例）。

## 0. 一句话

**dired 是一块只读 document**（session backend `:tree`，document 本身是
`simple-document`）：标题区 + 条目，`dired-mode` 声明 document 能力；`dired-ops` 负责
文件系统操作与 document 构造，`dired` 放 session、打开/刷新/导航，`dired-actions` 放
标记、文件操作与用户入口，`dired-info` 是临时页底部详情的 dired 数据源
（宿主见 [detail-pane.md](detail-pane.md)）。它在 `eikonal.editor` 里，
不新开包/系统。删除默认永久删除 + 确认；wdired/鼠标未做；排序默认目录优先再按名；缓冲区
命名 `Dired ~/path/`，一个目录一块 session。`C-x d` / `C-x C-d` / `C-x j` 是入口；`C-x C-f`
打开目录时进 dired **主 frame 临时整页**（`open-dired-page`）；`open-dired` 保留为独立
document-editor frame。

## 1. 数据模型

加载顺序：`dired-ops` → `dired` → `dired-actions` → `detail-pane` → `dired-info`（见
[`eikonal.editor.asd`](../code/gui/clim-esa/eikonal.editor.asd)）。`dired-entry` 结构记
name/path/kind/mode/nlink/uid/gid/size/mtime/target；`dired-document` 是 **struct，不是
buffer 类**，把列目录条目表、显示开关（`columns`/`header-lines`/`sort-key`/`reverse`/
`details-p`/`show-hidden-p`）、标记哈希和只读 document 放一起；document 本身是
`simple-document`。
- `document → dired-document` 走 `*dired-by-document*`（弱键哈希）；标记按条目名存在
  `marks` 哈希（`*` / `D`）；`dired-rebuild` 按名字保留仍存在的标记。
- 节点到条目映射是显式 `entry-spans` 向量（条目 → 节点下标 + 字符区间）；紧凑网格
  一行多个条目，详情模式一行一个；标题是一张 `:card` 块，本身不对应条目。

`dired-ops` 用 `uiop:directory-files` / `uiop:subdirectories`（含 dotfiles），每条目走
`sb-posix:lstat`，符号链接用 `sb-posix:readlink` 取 target；路径用
`uiop:parse-native-namestring` / `merge-pathnames` 保持字面文件名。元数据：mode / nlink /
uid / gid / size / mtime；权限串十位 `drwxr-xr-x`（拿不到时 `??????????`）；时间固定
`YYYY-MM-DD HH:MM`。排序键 `:name`（`string-lessp`，目录优先可开关）、`:size`、`:mtime`，
同键再按名字；`s` 轮换 name → size → date，`S` 反向；标题卡第二行用 chips 显示
排序、详情/紧凑、隐藏 dotfiles、标记数。目录读不了时迷你缓冲报错；单条目 `lstat` 失败保留条目、元数据列
显示 `?`。

## 2. 渲染、重建与摘要面板

- dired 不往缓冲区插字符：`dired-rebuild` 按排序/详情/隐藏开关与标记重新
  `dired-build-document`，用新节点重建同一块 `simple-document`，再重画；光标按条目名找回。
  标记操作（`dired-set-mark-at-point` / `-clear-marks` / `-invert-marks`）也是改哈希后
  整篇重建，没有「只改第 0 列」的快速路径。
- `dired-mode` 不声明视图类，`dired-table` 继承 `document-surface-table`。超长文件名由
  surface 在窗格边缘裁剪；没有横向滚动，标题给完整路径。
- **详情/紧凑**：详情一行一条目（标记列 + 类型字符 + 权限/大小/时间/名字/链接目标）；
  默认紧凑网格一行放多个「名字 + 补白」单元格，宽 10–28 个显示列，超长截断成 `…`，选中
  详情在摘要面板看完整名字；`(` 切换。
- **现代卡片（2026-12-21）**：标题是一张圆角卡（`choice-card` / `choice-card-border`，
  随窗口撑满）；每个视觉行是一条 `surface-1` 圆角底色的 text-run，当前条目再加一条
  `choice-selected` 底色的 `:dired-selection` 注解。目录名用强调色加粗、元数据弱化，
  头部 chips 用 `list-chip` / `list-chip-muted`；颜色和圆角都走主题与设计 token。
- **摘要面板**（`dired-info.lisp` 的 detail source + 共享
  [detail-pane.lisp](../code/gui/clim-esa/detail-pane.lisp) 宿主）：临时页上半列表，下半
  普通窗格显示目录统计、光标条目的权限/大小/时间/类型、目录内容预览（最多先取 400 个
  名字，按目录 mtime 缓存，不逐个 stat）；窄窗口改单列。宿主负责底部挂载、卡片壳、圆角、
  内边距、高度策略与关闭/重挂，`dired-info` 只画内区；内容仍是一张圆角卡，打开临时页时
  挂上、关闭时摘掉。
- 代价：标记一次 = 重建整篇 document，条目多时 O(n) 节点与字符串分配；没有单独基准断言。

## 3. 键位与交互

| 键 | 命令/行为 |
| :--- | :--- |
| `C-x d` / `C-x C-d` | `dired`，问目录，默认 cwd |
| `C-x j` | `dired-jump`：文件缓冲区 → 父目录并落在该文件；dired → 上一层并落在当前目录 |
| `C-x C-f` | `open-path`；打开目录时进 dired（`open-dired-page`；不可用时退回旧路径） |
| `RET` | 目录 → 打开独立 dired frame（`open-dired`）；文件 → `open-path`；坏链接 → 提示 |
| `^` | 上一层，光标落在刚才的子目录上 |
| `n` / `p` / `←` / `→` | 下/上一条目录项（`:entry` 单位，跳过表头/空行；方向键同 `n`/`p`） |
| `↓` / `↑` | 下一行/上一行（当前列数 × `:entry`，紧凑网格一次跨 `COLUMNS` 条） |
| `q` / `g` | 关闭临时页（独立入口则关窗）/ 重读目录，保留光标条目与仍存在的标记 |
| `m` / `u` | 标/取消 `*`，下移一条 |
| `U` / `t` | 取消全部标记 / 反转 `*`（不动 `D` 删除旗标） |
| `d` / `x` | 打 `D` 删除旗标 / 执行所有 `D`（删前确认） |
| `D` | 立即删除（有 `*` 标记删标记的，否则当前条目） |
| `C` | 立即复制（同上），问目标目录 |
| `R` | 立即改名/移动；多选时目标必须是目录 |
| `+` | 建目录（相对当前目录；已存在不报错） |
| `s` / `S` | 排序字段轮换 name → size → time / 反向 |
| `(` / `.` | 显示/隐藏权限等详情 / 点文件 |

方向键走 `DOCUMENT-SURFACE-MOVE` 的 `:entry` 单位：`dired-motion-target` 只回答目标条目
的 document 节点，写入/选区/局部重画由 `DOCUMENT-SURFACE-APPLY-CARET` 统一处理；`n`/`p`
也是普通命令，但落在同一套条目映射上，不直接写 session caret。**标记语义对齐 Emacs**：
只有 `d` 是“打旗标、稍后 `x` 执行”；`D`/`C`/`R` 立即操作；`t` 只反转 `*`，不清 `D`。
**没有的键**：`w`/`W`/`y`/`?`、`C-x C-r`；`C-x C-q` 没有可写缓冲区，wdired 未实现。

## 4. 文件操作层

命令只负责提示与确认；`dired-ops.lisp` 提供可审计函数：

```lisp
(dired-execute-deletions paths)   ; -> (values 删除数 错误列表)
(dired-copy-files paths target)   ; -> (values 复制数 错误列表)
(dired-rename-files paths target) ; -> (values 改名数 错误列表)
```

- **删除**：文件与符号链接直接删；目录只删**空目录**（`delete-empty-directory`），不
  递归；`.` / `..` 不在条目表里。
- **复制**：只复制普通文件（`uiop:copy-file`）；目录复制报错「尚未实现」；目标已存在报错、
  不询问覆盖；不保留 mode/时间。
- **改名/移动**：单条目可改新名；多选目标须为目录；目标已存在报错；用 `rename-file`，跨
  设备失败直接报错（不做 copy+delete 回退）。
- **建目录**：`com-dired-mkdir` 用 `ensure-directories-exist`；已存在不报错。
- **确认**：`D`/`x` 删前读 `yes`/`no`（默认 `no`）；`C`/`R` 只问目标。
- **错误**：逐条继续，最后汇总「N 项成功，M 项失败」并只显示第一条错误，然后
  `dired-rebuild`。删除/复制/改名/建目录后都 `dired-rebuild`，保留光标条目（按名，消失则
  夹到最近一行）与按名保留的标记。

## 5. 与现有系统的接缝

`open-path`（[files.lisp](../code/gui/clim-esa/files.lisp)）：目标是目录且 dired 已加载
时进 dired 临时页（主 frame），否则退回原路径；从 dired 页打开文件会先关临时页、恢复原
session，再打开文件。`dired-mode` 能力 `(:document.read-only :selection :copy)`，
`base:mode-document-capabilities` 是唯一判据。dired 没有可写 buffer、`buffer-modified-p`
/ `save-buffer` 语义；`C-x C-s` 没有内容可存；临时页状态在
`*TEMPORARY-DOCUMENT-STATES*`（frame 为键），关闭时恢复原 session。`g` 是唯一刷新入口，
没有 `C-x C-r` 分支。加载顺序 `dired-ops` → `dired` → `dired-actions` → `detail-pane`
→ `dired-info`，都在 `packages` 之后；没有 `dired-commands.lisp`。

## 6. 测试与限制

手动探针：`dev/probes/check-dired-confirm.lisp`（确认框）与 `check-dired-paths.lisp`（路径
补全），都在 `dev/probes/run-all.sh`。改 dired 后按需跑 `make test` / `make smoke`，再手工
进目录、排序、标记、删除、复制、改名、`q`、`C-x d`；窗口层手工验。代码内已覆盖条目数/
顺序、目录优先、隐藏/详情开关、排序/反向、mode 串、节点 ↔ 条目映射、标记与重建保留、
批量删除/复制/改名、错误汇总、入口与命令表存在性。

限制：每次标记/刷新重建整篇 document（O(n)，无基准断言）；没有横向滚动，长名字由
surface/单元格裁剪，标题给完整路径；全程 `lstat`，只删链接本身、目录只删空的、不递归；
跨设备 rename 报错不回退；外部改动只靠手动 `g`（无自动 revert）；文件名用
`parse-native-namestring` / `merge-pathnames` 保持字面 pathname；属主/组名宽字符可能
轻微错位列；wdired/鼠标/w-W-y/递归复制未实现。

明确不做：`!`/`&` shell 命令、TRAMP/远程目录、书签、缩略图、双栏文件管理器、wdired、
回收站、chmod/touch/压缩、鼠标 presentation 与逐行着色、目录树递归 `i` 插入。

## 7. 参考

[files.lisp](../code/gui/clim-esa/files.lisp) 的 `open-path`、
[detail-pane.lisp](../code/gui/clim-esa/detail-pane.lisp) 详情宿主、
[dired-info.lisp](../code/gui/clim-esa/dired-info.lisp) 的 dired 详情源、
[document-surface.lisp](../code/gui/clim-esa/document-surface.lisp) 的行宽与折行。
