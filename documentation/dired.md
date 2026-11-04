# Dired（仿 Emacs 的目录编辑器）设计与实现规划

> 状态：current（P0–P2 已完成、P3 部分）；最后核对：2026-11-04。
>
> **2026-10-31 实现备注**：显示形态改为 **document surface**（只读 session），不再用
> fundamental view——T8 正要删后者。**P0 已完成**：`dired-ops`（列举/排序/行格式/
> document 构造）、`dired-mode`、命令表（RET/^/g/q/n/p）、`M-x dired` / `C-x d`、
> `check-dired`（25 项，含离屏 frame）。**P1 已完成**：`s`/`S` 排序轮换与反向、
> `(` 详情/简略、`.` dotfiles 开关；`g` 沿用状态并按条目名恢复光标，`^` 落在子目录上。
> **P2 完成**：标记（`m`/`u`/`U`/`t`/`d`）、`x` 批量删除（确认 + 错误汇总，只删
> 文件/链接/空目录）、`D` 立即删、`C` 复制、`R` 改名/移动（多选目标须为目录）、
> `+` 建目录。**P3 基本完成**：`C-x C-j`（dired-jump）、`C-x C-f` 打开目录进 dired（`open-path`
> 转 `open-dired`，dired 未加载时退回旧锚点标签页）。剩余鼠标、逐行着色、wdired。
>
> **2026-11-04 复核（本备注优先于下面正文）**：下面 §2–§5、§7、§9、§10 里仍按
> 「Cluffer 文本缓冲区 + dired-view」写，那是 P0 前的设计基线，**没有照此实现**。
> 实际形状：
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
> - `check-dired` 现在是 38 项，含离屏 frame 的打开/导航/排序/`open-path` 段。
> 本文是 dired 的设计与落地规划：目标行为、数据模型、键位、文件操作、与现有系统的
> 接缝、分阶段验收与已知限制。实现落地后，能力与缺口以 [status.md](status.md) 为准。
> 相关文档：[mode-system.md](mode-system.md)（模式/视图/命令表）、
> [architecture.md](architecture.md)（分层）、[help-system.md](help-system.md)（只读
> 文本列表与 presentation 的先例）。

## 0. 一句话

**dired 是一块只读 document**（tree 后端）：标题两行 + 一行一个目录条目，列 0 是标记
字符，节点下标按 `entries` 向量映射到条目；`dired-mode` 声明 document 能力，
`dired-ops` 负责文件系统操作与 document 构造，`dired-actions` 放命令与用户入口。
它不新开包、不新开 ASDF 系统，放在 `eikonal.editor` 里。

## 1. 已确认的决策

| 决策 | 结论 |
| --- | --- |
| 代码位置 | `eikonal.editor` 核心，`dired-ops.lisp` / `dired.lisp` / `dired-actions.lisp`；不新开 `eikonal.dired` 包 |
| 显示形态 | 只读 document session + document surface（tree 后端）；不做专用 `dired-view`（T8 后视图层已删） |
| `C-x C-f` 打开目录 | 改为进入 dired，替代原来的“目录锚点标签页”；AI 锚点语义由 dired 缓冲区的 `filepath` 保留 |
| wdired | 不进第一版；`C-x C-q` 先拒绝并提示。P4 再做“在列表里改文件名” |
| 删除 | 默认永久删除 + 确认；回收站以后做成可选变量，不默认依赖 `gio` |
| 排序默认 | 目录优先，再按名字；`s` 轮换 size/date，`S` 反向 |
| 鼠标 | 第一版以键盘 `RET` 为主；鼠标点击/双击放 P3 |
| 缓冲区命名 | `*Dired* ~/path/`，一个目录一块缓冲区 |

## 2. 为什么是普通文本缓冲区（P0 前的设计基线，已被 document surface 取代）

### 2.1 与现有实现对齐

- [packages.lisp:167](../code/gui/clim-esa/packages.lisp#L167) 的 `package-menu-mode`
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

[decorations.lisp:151](../code/base/decorations.lisp#L151) 的 `line-decoration-list`
**每行都扫描全部 decoration**。如果给 1 万个条目每行加两个 decoration，布局就是
O(n²)。所以：

> **第一版不给每个条目加 decoration。** 目录靠名字末尾 `/`、类型列 `d`/`l`、符号
> 链接的 `-> target` 区分；标记靠列 0 的 `*`/`D`。逐行字体/颜色放到 P3，先做
> “按行的 ink 钩子”或 decoration 的按行索引，再谈着色。

### 2.4 行不换行

> **2026-10-31 更新**：dired 现在显示 document surface，旧 `dired-view` /
> `fundamental-view` 已随 T8 删除。行宽由
> [document-surface.lisp:166](../code/gui/clim-esa/document-surface.lisp#L166) 的
> `document-surface-wrap-width` 决定，折行策略由同文件开头的
> `*document-surface-line-break*` 控制（默认 `:greedy`，会折行）。dired 的“每条目一行”
> 目前靠节点里显式 `line-break` 保证条目结构；长文件名在窄窗格里仍会折行，真正的
> no-wrap 留给 P3。当时的 fundamental view 方案见 git 历史与
> [T8 删除旧栈（归档包）](archive/2026-11-archive-docs.tar.gz)。

## 3. 数据模型

### 3.1 文件

```text
eikonal/code/gui/clim-esa/
  dired-ops.lisp       # 纯文件系统操作层：不弹提示、不依赖 frame
  dired.lisp           # dired-buffer / dired-entry / 读取目录 / 渲染 / 视图 / 模式
  dired-commands.lisp  # 命令、按键、全局入口
```

加载顺序：`dired-ops` → `dired` → `dired-commands`，放在 `packages` 之后、
`command-visibility-finalize` 之前；`dired-commands` 在 `help-commands` 之后，保证 `?`
绑得到 `describe-mode`。三个文件都加进
[`eikonal.editor.asd`](../code/gui/clim-esa/eikonal.editor.asd) 的 `:components`。

### 3.2 对象

```lisp
(defclass dired-buffer (base:standard-buffer)
  ((directory      :initarg :directory :accessor dired-buffer-directory)
   (entries        :initform #()       :accessor dired-buffer-entries)
   (marks          :initform (make-hash-table :test #'equal)
                                       :accessor dired-buffer-marks)
   (header-lines   :initform 2         :accessor dired-buffer-header-lines)
   (sort-key       :initform :name     :accessor dired-buffer-sort-key)
   (sort-reverse-p :initform nil       :accessor dired-buffer-sort-reverse-p)
   (dirs-first-p   :initform t         :accessor dired-buffer-dirs-first-p)
   (details-p      :initform t         :accessor dired-buffer-details-p)
   (show-hidden-p  :initform t         :accessor dired-buffer-show-hidden-p)))

(defstruct dired-entry
  name path kind mode nlink uid gid size mtime target)
  ;; kind: :dir :file :symlink :other
```

- 目录身份用 `truename` 规范化（失败则退回 `ensure-directory-pathname`）；按
  `(typep buffer 'dired-buffer)` + `dired-buffer-directory` 查找，一个目录一块缓冲区。
- `buf:filepath` 写目录；这样 `buffer-object` 仍把它识别为目录对象，
  `buffer-anchor` / `find-buffer-for-object` 都不用改。
- 缓冲区名字：`(format nil "*Dired* ~a" (display-directory-name dir))`；先按目录查，
  查不到才用 `unique-buffer-name` 造，避免同目录开出两块。
- `.` / `..` 保留（和 `ls -al` / Emacs 一致），但**不可标记、不可删除**；`..` 的
  `path` 是父目录。

### 3.3 行 ↔ 条目

表头固定 2 行：

```text
  /abs/path/:
  total 12 files, 3 dirs, 4.2 MB · sort: name
```

条目行：

```text
* -rw-r--r-- 1 crf crf 1234 2026-10-28 13:23 README.md
  drwxr-xr-x 5 crf crf 4096 2026-10-28 13:23 src/
  lrwxrwxrwx 1 crf crf    8 2026-10-28 13:23 link -> ../target
```

映射：

```lisp
(defun dired-entry-at-line (buffer line)
  (let ((index (- line (dired-buffer-header-lines buffer))))
    (when (<= 0 index (1- (length (dired-buffer-entries buffer))))
      (aref (dired-buffer-entries buffer) index))))
```

列 0 是标记列（`*` / `D` / 空格），列 1 是空格，之后是详情与名字。详情关掉时只留
`标记 + 空格 + 名字`。所有列对齐靠正文里的空格；名字在最后，所以不需要按显示宽度
补名字。时间用固定的 `YYYY-MM-DD HH:MM`，不依赖 locale，排序也可直接按数字。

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

### 5.1 渲染流程

`dired-render` 每次全量重画；标记变化走快速路径（见 5.3）：

```lisp
(base:with-undo-suppressed
  (let ((base:*allow-read-only-edit* t)
        (cursor (edit:point buffer)))
    (erase-buffer-document buffer)
    (base:clear-decorations buffer)
    (insert-characters buffer cursor text)
    (edit:move-cursor-to-line cursor line 0)
    (base:clear-undo-history buffer)
    (base:note-buffer-saved buffer)))
```

- 先 `setf (buf:filepath buffer) dir`，再 `enable-minor-mode read-only-mode`，再渲染，
  最后 `set-buffer-mode`。
- 重画前记住光标所在条目的名字；重画后按名字找回行；条目没了就夹到最近一行。
- 标记按名字存在 `marks` 哈希里，刷新时保留仍存在的名字，丢掉消失的。
- `note-buffer-saved` 让 dired 始终是“未修改”，这样 `current-page-context` 不会把
  整篇目录列表带进 AI 上下文，标签也不显示未保存。

### 5.2 视图类

dired 的方式是 document surface：`dired-ops` 把目录构造成 document（标题、meta、
每条一行），`dired-mode` 只声明 document 能力，不再声明视图类（T8 后视图层删除）。
超长文件名在窗格边缘会被裁剪/折行；第一版不做横向滚动，用 `w` 复制名字、
`y` 看链接目标、表头看完整路径来补足。

### 5.3 标记的快速路径

`m` / `u` / `d` 不整篇重画：只改该行第 0 列的字符，再 `note-buffer-saved`。这样
1 万个条目按 `m` 不会重建几十万字符，也不会让 dired 变成“已修改”。

```text
move-cursor-to-line(line, 0)
delete 1 item（*ALLOW-READ-ONLY-EDIT* + undo suppressed）
insert 一个标记字符
note-buffer-saved
move 下一条
```

`t` / `U` 会改多行，走全量重画。

## 6. 键位与交互

### 6.1 全局入口

| 键 | 命令 | 说明 |
| --- | --- | --- |
| `C-x d` | `dired` | 问目录，默认当前 dired 目录 / 当前文件所在目录 / cwd |
| `C-x C-d` | `dired` | Emacs `list-directory` 的别名 |
| `C-x C-j` | `dired-jump` | 文件缓冲区 → 父目录并落在该文件；dired 里 → 上一层并落在当前目录 |
| `C-x C-f` | 现有 `open-path` | 打开目录时改为进 dired（不再造锚点标签页） |

### 6.2 dired 内

`dired-table` 继承 `fundamental-table`，覆盖单字母键。

| 键 | 行为 |
| --- | --- |
| `RET` | 目录 → 进入；文件 → `open-path`；`..` → 上一层；`.` → 刷新；坏链接 → 提示 |
| `^` | 上一层，并把光标落在刚才那个子目录上 |
| `n` / `C-n`，`p` / `C-p` | 下一条 / 上一条（逻辑行，不是显示行） |
| `q` | 关闭 dired 缓冲区（复用 `close-buffer`） |
| `g`，`C-x C-r` | 重新读目录，保留光标所在条目与仍存在的标记 |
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
| `w` / `W` | 复制文件名 / 完整路径到 kill ring |
| `y` | 迷你缓冲显示符号链接目标 |
| `?` | `describe-mode`（沿用现有帮助系统） |

**标记语义对齐 Emacs**：只有 `d` 是“打旗标、稍后 `x` 执行”；`D` / `C` / `R` 都是
立即操作。`t` 只反转 `*`，不清 `D`，避免误删。

**保护**：`C-x C-q`（`toggle-read-only`）在 dired 里先拒绝，提示 wdired 未实现。操作
前还要检查缓冲区仍只读、行数仍等于 `header-lines + entries`；被用户改乱就拒绝并提示
先 `g`。

## 7. 文件操作层

命令只负责提示与确认；`dired-ops.lisp` 提供可审计的函数：

```lisp
(dired-copy-entries entries target &key overwrite)
(dired-rename-entries entries target &key overwrite)
(dired-delete-entries entries)
(dired-create-directory parent name)
```

### 7.1 规则

- **删除**：目录递归删，每个节点先 `lstat`；符号链接只删链接本身，绝不跟随。`.`、
  `..`、当前目录自身、越界路径一律拒绝。
- **复制**：目录递归复制，符号链接按链接复制；普通文件保留 mode（`sb-posix:chmod`）。
  目标已存在先收集冲突，问一次是否覆盖；不覆盖就整体不做。
- **改名**：单条目可改成新名字；多条目标必须是目录。同设备用 `rename`；跨设备失败
  直接报错（第一版不做 copy+delete 回退）。
- **建目录**：`ensure-directories-exist`；已存在就报错。
- **打开着的缓冲区**：删除/改名前列出 `filepath` 指向这些文件的缓冲区，二次确认。
- **错误**：逐条继续，最后汇总“成功 N，失败 M，前 3 条错误”，然后 `g` 刷新。
- **确认**：用迷你缓冲读 `yes` / `y`，不引入新对话框。

### 7.2 操作后的刷新

- 删除/复制/改名/建目录后都 `dired-revert`。
- 保留光标所在条目（按名字）；消失就夹到最近一行。
- 标记按名字保留；被删/被改名的一侧自然消失。

## 8. 与现有系统的接缝

1. **`open-path`**（[files.lisp:354](../code/gui/clim-esa/files.lisp#L354)）：目录
   分支改为 `dired-visit`，返回目录对象。`buf:filepath` 仍是目录，AI 锚点、聊天
   会话、`find-buffer-for-object` 全部照旧。
   `make-anchor-buffer`（[files.lisp:268](../code/gui/clim-esa/files.lisp#L268)）
   目前只被这里调用；改为 dired 后没有调用方，建议删除，避免死代码。
2. **防止误走 document surface**：`document-main-mode-p` 只看模式能力，不看缓冲区
   只读。给 `dired-mode` 声明：
   ```lisp
   (defmethod base:mode-document-capabilities ((mode dired-mode))
     '(:selection :copy))
   (defmethod base:mode-document-editable-p ((mode dired-mode)) nil)
   ```
   于是 `auto-surface-buffer-p` 为假；缓冲区名以 `*` 开头是第二道保险。
3. **`buffer-modified-p`**：dired 列表不是文件内容；每次渲染和每次标记后都
   `note-buffer-saved`，保持“未修改”。
4. **`save-buffer`**：`C-x C-s` 在 dired 里提示“Dired 缓冲区没有内容可存”，不落进
   另存为。
5. **`revert-buffer`**：在 `com-revert-buffer` 里加 dired 分支，或在 dired-table 里
   把 `C-x C-r` 覆盖到 `dired-revert`；两者都做更稳。
6. **加载顺序**：dired 三个文件放在 `packages` 之后、`command-visibility-finalize`
   之前；`dired-commands` 在 `help-commands` 之后。

## 9. 分阶段

| 阶段 | 内容 | 验收 |
| --- | --- | --- |
| **P0 骨架** | 三个文件 + asd 接线；`dired-buffer` / `dired-entry`；`readdir` + `lstat`；渲染、表头、只读、`dired-visit`；`C-x d`；`RET` / `^` / `g` / `q` / `n` / `p`；`view-wrap-lines-p` | 打开任意目录，列表正确；进出子目录；长行不折行；结构门与 `check-dired` 通过 |
| **P1 浏览** | 排序轮换/反向、详情/隐藏切换、光标按条目名保留、缓冲区去重、`C-x C-f` 目录接入、`C-x C-j`、`C-x C-d`、`com-revert-buffer` 分支 | 目录树里来回跳；排序/切换不丢光标；关闭再开会回到原缓冲区 |
| **P2 标记与操作** | `m` / `u` / `U` / `t` / `d` / `x` / `D` / `C` / `R` / `+`；确认；批量错误汇总；安全校验；打开缓冲区警告；快速标记 | 在临时目录里完成删除/复制/改名/建目录；符号链接目标不被误删；审计覆盖 |
| **P3 打磨** | `?` 帮助、`w` / `W` / `y`、鼠标点击/双击（可选）、`i` 插入子目录、`% m` 正则标记、`* *` / `* /`、另一窗口打开、逐行字体/颜色（先做行级 ink 钩子或 decoration 索引）、1 万条目性能 | 常用操作都有键；大目录渲染时间记录在审计输出里 |
| **P4 进阶** | wdired（`C-x C-q` 编辑文件名、`C-c C-c` 应用改名）、回收站、chmod / touch / 压缩、异步复制删除与进度、自然排序 | 按需再排期 |

## 10. 测试与审计

### 10.1 `dev/audits/check-dired.lisp`（不开窗）

- 临时目录造：普通文件、子目录、点文件、可执行文件、有效/悬空符号链接、中文名、
  带空格名、带 `*` 名。
- 断言：条目数/顺序、隐藏切换、详情切换、排序/反向、`.`/`..` 不可标记、mode 串、
  大小/时间列、行↔条目映射、表头不是条目。
- 标记：`m` / `u` / `U` / `t` / `d` 旗标、快速标记后文本与“未修改”状态。
- 操作层：复制文件、递归复制目录、保留符号链接、改名、建目录、递归删除、删除链接
  不删目标。
- 拒绝：`..`、把目录复制进自身、文本被改乱后操作。
- 大目录：5000 / 10000 个空文件，记录渲染与 `g` 的耗时（打印，不做硬断言）。

### 10.2 窗口层

窗口层（`dired-visit` 之后 view 是 `dired-view`、`view-wrap-lines-p` 为 nil、`RET`
打开文件后当前缓冲区切换、`^` 回到父目录）**目前没有单独的离屏审计**：
`check-dired.lisp` 只覆盖文件系统层与 document 构造，命令表/`RET` 绑定在里面。
这几条要用真窗口验（`./run.sh` 起一个镜像手工点），别去找并不存在的
`check-dired-window.lisp`。

### 10.3 门禁

- 把两个审计接进 [`dev/check-all.sh`](../dev/check-all.sh) 的 `--full` 列表。
- 更新 [`dev/audits/README.md`](../dev/audits/README.md) 的索引与计数。
- 跑 `python3 tools/check-style.py --tracked`、`./dev/check-all.sh`、
  `./dev/check-all.sh --full`。
- 手工在 `/tmp` 下跑一遍：进目录、排序、标记、删除、复制、改名、`q`、`C-x d`。

## 11. 文档与变更

- 本文实现后从 `design` 改为 `current`，补“已知限制”与审计结果。
- 更新 [documentation/README.md](README.md) 索引。
- 更新 [status.md](status.md) 能力矩阵：新增 Dired 一行；缺口里写 wdired、回收站、
  异步、鼠标等。
- 更新 `CHANGELOG.md`：用户可见变化与按键。
- 如果新增/修改 `eikonal.api` 导出，先跑 `check-package-runtime`；本规划不打算动 API。

## 12. 风险与限制

| 风险 / 限制 | 处理 |
| --- | --- |
| decoration 逐行 O(n²) | 第一版不给条目加 decoration；着色延后 |
| 1 万条目布局慢 | P3 基准测试；必要时让 dired 用 lazy layout 或只画可视行，不承诺第一版 |
| 没有横向滚动 | 长名字裁剪，`w` / `W` / `y` 与表头补足 |
| `C-x C-f` 行为改变 | 旧锚点缓冲区由 dired 的 `filepath` 取代，AI 会话仍按目录走 |
| 标记改文本后变“已修改” | 每次标记后 `note-buffer-saved` |
| 符号链接 / 递归删除 | 全程 `lstat`，绝不跟随；悬空链接单独处理 |
| 文件名 wildcard 字符 | 用 `make-pathname` 构造字面 pathname，测试 `*` / `?` |
| 跨设备 rename | 明确报错，不回退 |
| 用户把 dired 改成可写 | 操作前校验行数 + 只读，拒绝并提示 `g` |
| 外部改动 | 手动 `g`；第一版不做自动 revert |
| 属主/组名的宽字符 | 列可能轻微错位；名字在最后，不影响条目识别 |

## 13. 明确不做

- `!` shell 命令、`&` 异步命令、TRAMP / 远程目录。
- 书签、缩略图、双栏文件管理器。
- 第一版的 wdired、回收站、chmod / touch / 压缩。
- 第一版的鼠标 presentation 与逐行着色（避免 O(n²)）。
- 目录树的递归 `i` 插入（P3 再评估多段列表的表头与行映射）。

## 14. 参考

- [files.lisp:354](../code/gui/clim-esa/files.lisp#L354) `open-path`
- [files.lisp:268](../code/gui/clim-esa/files.lisp#L268) `make-anchor-buffer`
- [packages.lisp:167](../code/gui/clim-esa/packages.lisp#L167) `package-menu-mode`
- [help-document.lisp:19](../code/gui/clim-esa/help-document.lisp#L19) `help-buffer`
- [decoration 的逐行扫描](../code/base/decorations.lisp#L151)
- [surface 的行宽与折行](../code/gui/clim-esa/document-surface.lisp#L166)
- [折行策略 `*document-surface-line-break*`](../code/gui/clim-esa/document-surface.lisp#L16)
- [模式系统的定义形式](mode-system.md)
