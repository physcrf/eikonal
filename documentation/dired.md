# Dired（仿 Emacs 的目录编辑器）设计与实现规划

> 状态：current（P0–P2 已完成、P3 部分）；最后核对：2026-12-06（方向键走 `:entry` 单位、块内光标 path 收口后的复核）。
> 
> **2026-10-31 实现备注**：显示形态改为 **document surface**（只读 session），不再用
> fundamental view——T8 正要删后者。**P0 已完成**：`dired-ops`（列举/排序/行格式/
> document 构造）、`dired-mode`、命令表（RET/^/g/q/n/p）、`M-x dired` / `C-x d`、
> `check-dired`（42 项，含离屏 frame；该审计已随 2026-11-23 门禁收缩退役）。**P1 已完成**：`s`/`S` 排序轮换与反向、
> `(` 详情/简略、`.` dotfiles 开关；`g` 沿用状态并按条目名恢复光标，`^` 落在子目录上。
> **P2 完成**：标记（`m`/`u`/`U`/`t`/`d`）、`x` 批量删除（确认 + 错误汇总，只删
> 文件/链接/空目录）、`D` 立即删、`C` 复制、`R` 改名/移动（多选目标须为目录）、
> `+` 建目录。**P3 基本完成**：`C-x j`（dired-jump）、`C-x C-f` 打开目录进 dired（`open-path`
> 转 dired 临时页，dired 未加载时退回旧锚点标签页）。剩余鼠标、逐行着色、wdired。
> 
> **2026-11-16**：用户入口 `C-x d` / `C-x j` / `C-x C-f` 打开目录改为**主 frame
> 的临时整页**（像 list-chats）：编辑区铺满、聊天列收起，`q` / `Esc` 关闭并销毁，
> 恢复打开前的 session/布局/命令表。`open-dired` 仍保留“独立 document-editor frame”
> 作为内部/兼容入口，原 `check-dired` 的离屏 frame 段仍走它（审计已退役）。
> 
> **2026-11-04 复核；2026-11-10 按实现改写（本备注优先于下面正文）**：§2 与 §9 是
> P0 前的设计基线与计划，**没有照此实现**；§3、§5、§6.2、§7、§10 已按当前实现
> 对齐。实际形状：
> - 文件是 `dired-ops.lisp` / `dired.lisp` / `dired-actions.lisp`（没有
>   `dired-commands.lisp`），加载顺序也是这个次序。
> - 数据结构是 `dired-document` struct（`header-lines` 3、`entries` 向量、`marks`
>   哈希），显示是**只读 document session**，`dired-mode` 声明
>   `'(:document.read-only :selection :copy)`；`dired-table` 继承
>   `document-surface-table`。
> - 标记不是「只改第 0 列」：`dired-set-mark-at-point` 改哈希后调 `dired-rebuild`
>   重建整篇 document。
> - 键表实际只有 `RET`/`^`/`g`/`q`/`n`/`p`/`s`/`S`/`(`/`.`/`m`/`u`/`U`/`t`/`d`/`x`/
>   `D`/`C`/`R`/`+` 等；没有 `w`/`W`/`y`/`?`，没有 dired 专用的 `C-x C-q` 保护。
> - 文件操作：删除只删文件/链接/空目录（不递归）；**复制目录未实现**（直接报错）；
>   没有符号链接按链接复制、保留 mode、覆盖询问；错误只报第一条。
> - `check-dired` 现在是 42 项，含离屏 frame 的打开/导航/排序/`open-path` 段。
> 本文是 dired 的设计与落地规划：目标行为、数据模型、键位、文件操作、与现有系统的
> 接缝、分阶段验收与已知限制。实现落地后，能力与缺口以 [status.md](status.md) 为准。
> 相关文档：[mode-system.md](mode-system.md)（模式/视图/命令表）、
> [architecture.md](architecture.md)（分层）、[help-system.md](help-system.md)（只读
> 文本列表与 presentation 的先例）。

## 0. 一句话

**dired 是一块只读 document**（session backend `:tree`；document 本身是
`simple-document`）：标题两行 + 一行一个目录条目，列 0 是标记
字符，节点下标按 `entries` 向量映射到条目；`dired-mode` 声明 document 能力，
`dired-ops` 负责文件系统操作与 document 构造，`dired-actions` 放命令与用户入口。
它不新开包、不新开 ASDF 系统，放在 `eikonal.editor` 里。

## 1. 已确认的决策

| 决策 | 结论 |
| :--- | :--- |
| 代码位置 | `eikonal.editor` 核心，`dired-ops.lisp` / `dired.lisp` / `dired-actions.lisp`；不新开 `eikonal.dired` 包 |
| 显示形态 | 只读 document session + document surface（session backend `:tree`）；不做专用 `dired-view`（T8 后视图层已删） |
| `C-x C-f` 打开目录 | 改为进入 dired，替代原来的“目录锚点标签页”；AI 锚点语义由 dired 缓冲区的 `filepath` 保留 |
| wdired | 不进第一版；`C-x C-q` 先拒绝并提示。P4 再做“在列表里改文件名” |
| 删除 | 默认永久删除 + 确认；回收站以后做成可选变量，不默认依赖 `gio` |
| 排序默认 | 目录优先，再按名字；`s` 轮换 size/date，`S` 反向 |
| 鼠标 | 第一版以键盘 `RET` 为主；鼠标点击/双击放 P3 |
| 缓冲区命名 | `*Dired* ~/path/`，一个目录一块缓冲区 |

## 2. 为什么是普通文本缓冲区（P0 前的设计基线，已被 document surface 取代）

### 2.1 与现有实现对齐

- [packages-menu.lisp:25](../code/gui/clim-esa/packages-menu.lisp#L25) 的 `package-menu-mode`
  已经证明“只读文本列表 + 标记 + `x` 执行 + `g` 刷新”这套在行视图里成立。
- [help-document.lisp:19](../code/gui/clim-esa/help-document.lisp#L19) 的 `help-buffer` 证明了
  自定义 buffer 类、只读渲染、`*ALLOW-READ-ONLY-EDIT*` / `with-undo-suppressed`
  的写法。
- 文本缓冲区直接白拿：光标移动、选区、`C-s`/`C-r` 搜索、kill ring、标签页、多窗格。

### 2.2 不做的原因

- **document surface** 面向富文本文档与节点排版；dired 的核心是“行 + 光标 + 标记”，
  放进 surface 要重新实现一套行命令、选区与命中，收益为零。
- **不按文本反解析条目**。文件名可以包含空格、`->`、甚至换行；用内存里的 `entries`
  向量按行号取条目，永远认不错。

### 2.3 一个必须绕开的性能陷阱

[decorations.lisp:156](../code/buffer/decorations.lisp#L156) 的 `line-decoration-list`
**每行都扫描全部 decoration**。如果给 1 万个条目每行加两个 decoration，布局就是
O(n²)。所以：

> **第一版不给每个条目加 decoration。** 目录靠名字末尾 `/`、类型列 `d`/`l`、符号
> 链接的 `-> target` 区分；标记靠列 0 的 `*`/`D`。逐行字体/颜色放到 P3，先做
> “按行的 ink 钩子”或 decoration 的按行索引，再谈着色。

### 2.4 行不换行

> **2026-10-31 更新**：dired 现在显示 document surface，旧 `dired-view` /
> `fundamental-view` 已随 T8 删除。行宽由
> [document-surface.lisp:245](../code/gui/clim-esa/document-surface.lisp#L245) 的
> `document-surface-wrap-width` 决定，折行策略由同文件开头的
> `*document-surface-line-break*`（[document-surface.lisp:27](../code/gui/clim-esa/document-surface.lisp#L27)）控制（默认 `:greedy`，会折行）。dired 的“每条目一行”
> 目前靠节点里显式 `line-break` 保证条目结构；长文件名在窄窗格里仍会折行，真正的
> no-wrap 留给 P3。当时的 fundamental view 方案见 git 历史与
> [T8 删除旧栈（归档包）](archive/2026-11-archive-docs.tar.gz)。

## 3. 数据模型

### 3.1 文件

```text
eikonal/code/gui/clim-esa/
  dired-ops.lisp       # 文件系统层：列目录、lstat、排序、行格式、document 构造
  dired.lisp           # 只读 session、打开/刷新/导航/排序（document surface）
  dired-actions.lisp   # 标记、删除/复制/改名/建目录、用户入口
```

加载顺序：`dired-ops` → `dired` → `dired-actions`（见
[`eikonal.editor.asd`](../code/gui/clim-esa/eikonal.editor.asd)），都在 `packages` 之后。

### 3.2 对象

```lisp
(defstruct dired-entry
  name path kind mode nlink uid gid size mtime target)

(defstruct dired-document
  directory entries document
  (header-lines 3) (sort-key :name) reverse details-p show-hidden-p
  (marks (make-hash-table :test #'equal)))
```

- `dired-document` 是 **struct，不是 buffer 类**：它把一次列目录的条目表、显示开关、
  标记和那块只读 document 放在一起；document 本身是 `simple-document`。
- `document → dired-document` 走 `*dired-by-document*`（弱键哈希）；命令从当前
  session 的 document 找回条目表。
- 标记按条目名存在 `marks` 哈希里（`*` / `D`）；`dired-rebuild` 按名字保留仍存在的
  标记。
- 一个目录一块只读 session；`dired-mode` 声明
  `(:document.read-only :selection :copy)`。

### 3.3 节点 ↔ 条目

标题 2 行 + 一个换行节点，然后每条一行（`text` + 行间 `line-break`）：

```text
  /abs/path/
  排序：name · 详情
<条目行>
<条目行>
```

`dired-entry-node-index` 用 `header-lines + 2 * index` 把条目映射到节点，因为条目之间
隔着一个 `line-break`；标题/空行没有条目。列 0 是标记字符，列 1 是空格，之后是详情
（关掉详情时只留名字）。时间固定 `YYYY-MM-DD HH:MM`，不依赖 locale。

## 4. 读取目录

### 4.1 系统调用

用 `sb-posix:opendir` / `readdir` + `lstat`，**不用 `uiop:directory-files`**：后者会
漏掉悬空符号链接、跟随目录符号链接、把设备/特殊文件过滤掉。注意 `readdir` 结束时
返回 null alien，必须：

```lisp
(loop for e = (sb-posix:readdir dir)
      until (sb-alien:null-alien e)
      do ...)
```

`sb-posix` 已在仓库里大量使用（`stat` / `chmod` / `readlink` 都可用），不新增依赖。
`dirent-name` 在当前环境按 UTF-8 解出中文文件名，审计里要覆盖。

- **路径构造**：用 `(make-pathname :name name :type nil :defaults dir)` 造字面
  pathname，避免文件名里的 `*` / `?` / `[` 被当作 wildcard。
- **元数据**：`lstat` 拿 mode / nlink / uid / gid / size / mtime；符号链接再用
  `readlink` 拿 target。owner/group 用 `getpwuid` / `getgrgid`，按 uid/gid 缓存。
- **权限串**：`drwxr-xr-x` 十位，包含 setuid/setgid/sticky 的 `s`/`S`/`t`/`T`。
- **可执行**：普通文件且有任一执行位时，名字后加 `*`（`ls -F` 风格）。
- **控制字符**：名字里的换行/制表符显示成 `\n` / `\t`，真实名字仍存在 `dired-entry`
  里，操作不用显示名。
- **统计**：表头计数与总大小只统计真实条目，不含 `.` / `..`。

### 4.2 排序

- `:name`：`string-lessp`，目录优先可开关。
- `:size`：按 `size`；`:date`：按 `mtime`；同键再按名字。
- `s` 轮换 name → size → date，`S` 反向；排序状态写进表头第二行。
- 第一版不做自然排序（`file2` < `file10`），P3 可加。

### 4.3 失败

- 目录读不了 / `opendir` 返回空：在迷你缓冲报错，不把错误抛进命令循环（同
  `open-path` 的处理）。
- 单个条目 `lstat` 失败：保留条目，元数据列显示 `?`，不让整张表失败。

## 5. 渲染与视图

### 5.1 重建，不是编辑

dired 不往缓冲区里插字符：`dired-rebuild` 按当前排序/详情/隐藏开关重新
`dired-build-document`，用新节点重建同一块 `simple-document`，再让 surface 重画；
光标按条目名找回。`dired-set-mark-at-point` / `dired-clear-marks` /
`dired-invert-marks` 也是改哈希后整篇重建——没有「只改第 0 列」的快速路径。

### 5.2 视图

显示是只读 document session + document surface；`dired-mode` 不声明视图类
（T8 后视图层已删），`dired-table` 继承 `document-surface-table`。超长文件名由
surface 在窗格边缘裁剪；没有横向滚动，表头给完整路径。

### 5.3 代价

标记一次 = 重建整篇 document。条目多时这是 O(n) 的节点与字符串分配；当前按个人
目录规模接受这个代价，没有单独的基准断言。

## 6. 键位与交互

### 6.1 全局入口

| 键 | 命令 | 说明 |
| :--- | :--- | :--- |
| `C-x d` | `dired` | 问目录，默认 cwd |
| `C-x C-d` | `open-buffer-document-surface` | 把当前缓冲区开进 document surface；`main-surface` 加载后覆盖了旧的 dired 绑定 |
| `C-x j` | `dired-jump` | 文件缓冲区 → 父目录并落在该文件；dired 里 → 上一层并落在当前目录（`C-x C-j` 没有绑定） |
| `C-x C-f` | 现有 `open-path` | 打开目录时改为进 dired（不再造锚点标签页） |

### 6.2 dired 内

`dired-table` 继承 `document-surface-table`，覆盖单字母键。

| 键 | 行为 |
| :--- | :--- |
| `RET` | 目录 → 打开独立 dired frame（`open-dired`）；文件 → `open-path`；坏链接 → 提示 |
| `^` | 上一层，并把光标落在刚才那个子目录上（同样走 `open-dired`；临时页入口只在 `dired`/`open-path` 时用） |
| `n` / `p` | 下一条 / 上一条目录项（`:entry` 单位，跳过表头/空行） |
| `↓` / `↑` | 下一行 / 上一行（当前列数 × `:entry`，紧凑网格一次跨 `COLUMNS` 条） |
| `←` / `→` | 上一条 / 下一条目录项（同 `n` / `p`） |
| `q` | 关闭临时页（独立 document-editor 入口则关窗） |
| `g` | 重新读目录，保留光标所在条目与仍存在的标记 |
| `m` | 标 `*`，下移一行 |
| `u` | 取消当前标记，下移一行 |
| `U` | 取消全部标记 |
| `t` | 反转 `*` 标记（不动 `D` 删除旗标） |
| `d` | 打 `D` 删除旗标，下移一行 |
| `x` | 执行所有 `D` 旗标（删前确认） |
| `D` | 立即删除（有 `*` 标记就删标记的，否则当前条目） |
| `C` | 立即复制（有标记复制标记的，否则当前条目），问目标目录 |
| `R` | 立即改名/移动；多选时目标必须是目录 |
| `+` | 建目录 |
| `s` | 排序字段轮换：name → size → date |
| `S` | 反向排序 |
| `(` | 显示/隐藏权限、属主、大小、时间 |
| `.` | 显示/隐藏点文件 |

方向键走 `DOCUMENT-SURFACE-MOVE` 的 `:entry` 单位：`dired-motion-target` 只回答目标条目的
document 节点，写入/选区/局部重画由 `DOCUMENT-SURFACE-APPLY-CARET` 统一处理；`n` / `p`
仍是普通命令，但同样落在这个条目映射上，不再直接写 session caret。

**标记语义对齐 Emacs**：只有 `d` 是“打旗标、稍后 `x` 执行”；`D` / `C` / `R` 都是
立即操作。`t` 只反转 `*`，不清 `D`，避免误删。

**没有的键**：`w` / `W` / `y` / `?` 未实现；`C-x C-r` 不是 dired 的重新读取键。
`C-x C-q` 在 dired 里没有可写的缓冲区，wdired 未实现。

## 7. 文件操作层

命令只负责提示与确认；`dired-ops.lisp` 提供可审计的函数：

```lisp
(dired-execute-deletions paths)   ; -> (values 删除数 错误列表)
(dired-copy-files paths target)   ; -> (values 复制数 错误列表)
(dired-rename-files paths target) ; -> (values 改名数 错误列表)
```

建目录在 `com-dired-mkdir` 里直接走 `ensure-directories-exist`。

### 7.1 规则

- **删除**：文件与符号链接直接删；目录只删**空目录**（`delete-empty-directory`），
  不递归。`.` / `..` 不在条目表里，不会被删。
- **复制**：只复制普通文件（`uiop:copy-file`）；目录复制明确报错「尚未实现」；
  目标已存在报错，没有覆盖询问；不保留 mode/时间。
- **改名/移动**：单条目可改成新名字；多选时目标必须是目录；目标已存在报错；
  同设备用 `rename-file`，跨设备失败直接报错（不做 copy+delete 回退）。
- **建目录**：`ensure-directories-exist`；已存在不报错（幂等）。
- **确认**：`D` / `x` 删前用迷你缓冲读 `yes` / `y`；`C` / `R` 只问目标。
- **错误**：逐条继续，最后汇总「N 项成功，M 项失败」并只显示第一条错误；
  然后 `dired-rebuild` 刷新。

### 7.2 操作后的刷新

- 删除/复制/改名/建目录后都 `dired-rebuild`。
- 保留光标所在条目（按名字）；消失就夹到最近一行。
- 标记按名字保留；被删/被改名的一侧自然消失。

## 8. 与现有系统的接缝

1. **`open-path`**（[files.lisp](../code/gui/clim-esa/files.lisp)）：目标是目录且
   dired 已加载时进 dired 临时页（主 frame）；否则退回原来的打开路径。从 dired 页
   打开文件会先关闭临时页，恢复原 session，再打开文件。
2. **模式能力**：`dired-mode` 声明
   `(:document.read-only :selection :copy)`，`base:mode-document-capabilities` 是
   唯一判据；dired 不声明视图类，`dired-table` 继承 `document-surface-table`。
3. **不是文件缓冲区**：dired 没有可写 buffer，也没有 `buffer-modified-p` /
   `save-buffer` 语义；`C-x C-s` 没有内容可存。临时页的状态存在
   `*TEMPORARY-DOCUMENT-STATES*`（frame 为键），关闭时恢复原 session。
4. **刷新**：`g` 是唯一的重新读取入口；没有 `C-x C-r` 分支，也没有
   `note-buffer-saved` 之类的“保持未修改”仪式。
5. **加载顺序**：`dired-ops` → `dired` → `dired-actions`，都在 `packages` 之后；
   没有 `dired-commands.lisp`。

## 9. 分阶段

> 阶段表是当时的计划，不是现状。完成度：P0–P2 已完成；P3 只落地排序/详情/隐藏与
> `C-x j`，`w` / `W` / `y` / `?` 未做；P4 未做。现状以文首复核备注和
> [status.md](status.md) 为准。

| 阶段 | 内容 | 验收 |
| :--- | :--- | :--- |
| **P0 骨架** | 三个文件 + asd 接线；`dired-buffer` / `dired-entry`；`readdir` + `lstat`；渲染、表头、只读、`dired-visit`；`C-x d`；`RET` / `^` / `g` / `q` / `n` / `p`；`view-wrap-lines-p` | 打开任意目录，列表正确；进出子目录；长行不折行；结构门与 `check-dired` 通过 |
| **P1 浏览** | 排序轮换/反向、详情/隐藏切换、光标按条目名保留、缓冲区去重、`C-x C-f` 目录接入、`C-x j`、`C-x C-d`、`com-revert-buffer` 分支 | 目录树里来回跳；排序/切换不丢光标；关闭再开会回到原缓冲区 |
| **P2 标记与操作** | `m` / `u` / `U` / `t` / `d` / `x` / `D` / `C` / `R` / `+`；确认；批量错误汇总；安全校验；打开缓冲区警告；快速标记 | 在临时目录里完成删除/复制/改名/建目录；符号链接目标不被误删；审计覆盖 |
| **P3 打磨** | `?` 帮助、`w` / `W` / `y`、鼠标点击/双击（可选）、`i` 插入子目录、`% m` 正则标记、`* *` / `* /`、另一窗口打开、逐行字体/颜色（先做行级 ink 钩子或 decoration 索引）、1 万条目性能 | 常用操作都有键；大目录渲染时间记录在审计输出里 |
| **P4 进阶** | wdired（`C-x C-q` 编辑文件名、`C-c C-c` 应用改名）、回收站、chmod / touch / 压缩、异步复制删除与进度、自然排序 | 按需再排期 |

## 10. 测试与审计

### 10.1 `dev/audits/check-dired.lisp`（不开窗；已退役，下面是当时的覆盖范围）

- 临时目录造：普通文件、子目录、点文件、有效/悬空符号链接、大小不同的文件。
- 断言：条目数/顺序、目录优先、隐藏开关、详情开关、排序/反向、mode 串、
  大小/时间列、节点 ↔ 条目映射（标题 3 节点、条目间隔 1 个 `line-break`）、
  表头不是条目。
- 标记：`m` / `u` / `U` / `t` / `d` 的哈希与行首标记列；重建后标记按名字保留。
- 操作层：复制文件、目标已存在失败、改名、建目录、批量删除、非空目录删除失败
  并进错误列表、删除链接不删目标。
- 入口：`dired-jump` 的文件/目录/NIL 三种；命令表存在与 `RET` / `n` / `p` 绑定。
- 窗口层：离屏 frame 打开并画出内容、`n` 导航、`g` 重列、`s` / `S` / `(` 切换。

### 10.2 窗口层

原 `check-dired` 已退役；命令表、离屏 frame 的打开/导航/重列与鼠标/焦点/真实窗口
尺寸都按 §9 手工验（`./run.sh` 起一个镜像），不要去找并不存在的
`check-dired-window.lisp`。

### 10.3 探针

当前没有 dired 自动探针（原 `check-dired` 已退役）。改 dired 后按需跑 `make test`
与 `make smoke`，再手工在临时目录跑一遍：进目录、排序、标记、删除、复制、改名、
`q`、`C-x d`。探针红是信息，不阻断提交。

## 11. 文档与变更

- 本文实现后从 `design` 改为 `current`，补“已知限制”与审计结果。
- 更新 [documentation/README.md](README.md) 索引。
- 更新 [status.md](status.md) 能力矩阵：新增 Dired 一行；缺口里写 wdired、回收站、
  异步、鼠标等。
- 更新 `CHANGELOG.md`：用户可见变化与按键。
- 如果新增/修改 `eikonal.api` 导出，先跑 `make test`（`api-surface` / `api-manifest` 在内）；本规划不打算动 API。

## 12. 风险与限制

| 风险 / 限制 | 处理 |
| :--- | :--- |
| 1 万条目重建慢 | 每次标记/刷新都重建整篇 document；条目多时是 O(n)，当前没有基准断言 |
| 没有横向滚动 | 长名字由 surface 裁剪，表头给完整路径 |
| 符号链接 / 删除 | 全程 `lstat`；只删链接本身，目录只删空的，不递归 |
| 跨设备 rename | 明确报错，不回退 |
| 外部改动 | 手动 `g`；没有自动 revert |
| 文件名 wildcard 字符 | 用 `parse-native-namestring` / `merge-pathnames` 构造字面 pathname |
| 属主/组名的宽字符 | 列可能轻微错位；名字在最后，不影响条目识别 |
| wdired / 鼠标 / w-W-y / 递归复制 | 未实现（见 §9 的 P3/P4） |

## 13. 明确不做

- `!` shell 命令、`&` 异步命令、TRAMP / 远程目录。
- 书签、缩略图、双栏文件管理器。
- 第一版的 wdired、回收站、chmod / touch / 压缩。
- 第一版的鼠标 presentation 与逐行着色（避免 O(n²)）。
- 目录树的递归 `i` 插入（P3 再评估多段列表的表头与行映射）。

## 14. 参考

- [files.lisp:449](../code/gui/clim-esa/files.lisp#L449) `open-path`
- [files.lisp:331](../code/gui/clim-esa/files.lisp#L331) `make-anchor-buffer`
- [packages-menu.lisp:25](../code/gui/clim-esa/packages-menu.lisp#L25) `package-menu-mode`
- [help-document.lisp:19](../code/gui/clim-esa/help-document.lisp#L19) `help-buffer`
- [decoration 的逐行扫描](../code/buffer/decorations.lisp#L156)
- [surface 的行宽与折行](../code/gui/clim-esa/document-surface.lisp#L245)
- [折行策略 ](../code/gui/clim-esa/document-surface.lisp#L27)[`*document-surface-line-break*`](../code/gui/clim-esa/document-surface.lisp#L27)
- [模式系统的定义形式](mode-system.md)
