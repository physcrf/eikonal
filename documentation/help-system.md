# 帮助系统（仿 Emacs 的 C-h）：设计

> 状态：current；最后核对：2026-11-30（补 A2 Info 阅读器；`help-buffer` 是 `base:text-buffer` 的子类）。

> 2026-10-30。这套 `C-h` 命令同时是运行时的**人类侧自省面**：自省规划要求它的数据层先于
> agent 工具存在，并作为同一服务的第一个消费者（见
> [2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz) P1）。
> 
> 2026-10-25。这份文档只讲帮助系统本身：帮助缓冲区、主题与链接、按键、命令如何发现，
> 以及审计覆盖到哪里。命令系统、模式系统各自的文档见 `mode-system.md` 等。

## 0. 一句话

**帮助是一块只读的 `*Help*` 缓冲区**：里面每一段可点的文字都挂着一个「主题」plist；
`C-h` 一族只是把不同的主题写进这块缓冲区，`RET` / 鼠标沿主题走，`l` / `r` 在主题历史里
后退前进，`TAB` / `S-TAB` 在链接之间移动。

## 1. 对照 Emacs

| Emacs | eikonal | 备注 |
| :--- | :--- | :--- |
| `C-h f` `describe-function` | 用户命令 `describe-function` | 签名/文档/按键/源码 |
| `C-h v` `describe-variable` | 用户命令 | 当前值/文档/源码 |
| `C-h o` `describe-symbol` | 用户命令 | 函数/变量/类/模式 |
| `C-h k` `describe-key` | 用户命令 | 读键序列后查当前表 |
| `C-h c` `describe-key-briefly` | 用户命令 | 只报迷你缓冲 |
| `C-h w` `where-is` | 用户命令 | 扫所有命令表 |
| `C-h b` `describe-bindings` | 用户命令 | 当前缓冲区的有效表 |
| `C-h m` `describe-mode` | 用户命令 | 复用 `MODE-SUMMARY` 的字段 |
| `C-h a` `apropos-command` | 用户命令 | CL-PPCRE 正则 |
| `C-h i` `info` | 用户命令 `com-info` | 列 Info 手册；`n`/`p`/`g`/`l`/`i`/`q` |
| `C-h l` `view-lossage` | 用户命令 | 命令循环收到的键 |
| `C-h C-h` / `C-h ?` | `help-for-help` | 帮助总览 |
| help-mode `q` / `ESC` / `RET` / `TAB` / `S-TAB` / `l` / `r` / `s` | 同名行为 | `q` / `ESC` 都关闭帮助；`l` / `r` 后退/前进；`s` = 打开当前主题源码 |

帮助页的 `Shift+方向键` 从当前光标扩选区（与编辑区、聊天面板共用
`COM-DOCUMENT-SURFACE-EXTEND-SELECTION`）；换主题时清掉上一页的 mark/选区。

`C-h` 没有另造前缀表：`TBL:SET-KEY` 对多手势序列会自动建 CLIM 子表（和 `C-x` 一族一样）。
帮助缓冲区自己有一张 `help-table`（继承 `document-surface-table`）：帮助页显示在主编辑区的
document surface 上，方向键/翻页走 `COM-DOCUMENT-SURFACE-*`，移动的是屏幕上那根光标
（继承 `fundamental-table` 时移动的是 CLUFFER point，屏幕上不动）。`q` / `ESC` / `RET` /
`TAB` / `l` / `r` / `s` 只在帮助缓冲区里盖掉 surface 的默认键。帮助是只读的，插入/删除键
本来也用不上。

**前缀键会在迷你缓冲回显 `C-h-` / `C-c-`**：命令循环在内层等下一个键时也会立刻重画
迷你缓冲（`COMMAND-PROCESSING` 的 `ECHO-PENDING-GESTURES`），下一条命令执行/前缀结束时
擦掉。`MINIBUFFER-PANE` 的显示函数直接画消息文本，所以回显不会被下一轮重画清掉。

## 2. 帮助缓冲区

`help-buffer` 是 `BASE:TEXT-BUFFER` 的子类，多四个槽：

- `help-current-topic`：当前主题（plist，见下）；
- `help-back-stack` / `help-forward-stack`：后退/前进历史；
- `help-link-spans`：本页所有链接的坐标与目标，按起点排序。

`make-help-buffer` 造一块空缓冲区，设成 `help-mode`，并打开 `base:read-only-mode`。
**2026-10-25 起帮助默认在当前页打开，不再弹新窗口**：`*HELP-DOCUMENT-VIEW-P*` 初值是
NIL（`help.lisp`），`HELP-SHOW-TOPIC` 直接 `SHOW-BUFFER` 切到只读的 `*Help*` 页
（`q` / `ESC` 关闭它并回到打开前的页面）；`C-h` 的命令、链接与 `l` / `r` 历史都在这一页里工作。
独立的 document 窗口目前只能从内部命令 `com-show-help-document` 打开；它没有用户
命令包装，所以 `M-x` 里没有入口。帮助页里不再绑
`C-c C-h`。审计/测试可以绑定 `*HELP-DOCUMENT-VIEW-P*` 为 T 来验 document 路径。
`HELP-SHOW-TOPIC` 在默认（非 document）路径下让帮助页**替换整个窗口**：收起聊天列，
编辑区占满；同时记下打开前的聊天/编辑布局和**打开前编辑区里的那块缓冲区**。帮助页不再
显示时（`q` / `ESC` 关闭、或切到别的缓冲区），一个 0.05 秒的 timer 观察者把原布局还原。
`q` / `ESC` 不在命令体内直接关缓冲区：那样 `CLOSE-BUFFER` 会先把 `*scratch*` 换到右侧
编辑区，看起来先回编辑面板、再回聊天面板。timer 先还原布局（聊天列回来、编辑区收起），
再 `CLOSE-BUFFER` **真的摘掉帮助缓冲区**（Emacs `C-x k` 语义，`C-x b` 里不会再看到
`*Help*`），替换目标是打开帮助前那一页，而不是 `FRAME:BUFFERS` 的第一块（否则会掉到
一块空 `*scratch*`，看起来就是「空白页」）。`q` / `ESC` 都直接关闭帮助；要看上一页
按 `l`（或 `C-c C-b`），不要靠 ESC。
从「只聊天」打开时还走一条快速路径：聊天列不拆窗格树，只把 sheet 几何压成 0 宽；
q 时恢复几何并重画一页聊天（实测 20 条消息约 90ms），不再跑 `SET-CHAT-VISIBLE` 的
拆/接树与 `SYNC-PANE-WIDTHS`（那要 500ms 以上）。布局恢复不在 `q` 命令体内直接做：
命令执行中的重排会通过命令循环非局部退出，timer 在命令之间跑才安全。
**布局只在第一次打开帮助时动**：沿链接换主题只重写正文，不再重复
`SET-CHAT-VISIBLE` / `SET-EDITOR-VISIBLE`；否则快速路径的几何状态会被拆树覆盖，
关帮助时对不上原布局。
源码链接（`定义于` / `s`）要先离开帮助布局：还原原布局后**保证编辑区可见**，再打开
源码；不这样做，观察器会把从「只聊天」打开的编辑区重新收起，源码开在隐藏窗格里，
用户看起来像链接无效。
`HELP-RENDER-OUTPUT` 拿 `BASE:*ALLOW-READ-ONLY-EDIT*` 清空、重写正文，再沿 `HELP-SPAN`
补上装饰：

```lisp
(list :presentation (make-help-link target) :ink eikonal.clim:+blue+)
```

`PRESENT-TEXT-SPAN`（`BASE/INLINE-OBJECT.LISP`）把这段文字记成 CLIM presentation，于是
鼠标点击和键盘跟随走同一条路。写帮助缓冲区与审计读正文都拿 `*HELP-BUFFER-LOCK*`；
后者不是给编辑器日常用的（编辑器只在命令循环线程里碰帮助），是给探针/审计的多线程读留的。

## 3. 主题与链接

一个**主题**就是 plist，第一个元素是种类：

| 主题 | 内容 |
| :--- | :--- |
| `(:help)` | 帮助总览 |
| `(:function 符号)` | 函数/命令 |
| `(:variable 符号)` | 变量 |
| `(:symbol 符号)` | 符号全说 |
| `(:mode 模式对象 [缓冲区])` | 模式（缓冲区用来取变量当前值） |
| `(:bindings 表 标签)` | 按键表 |
| `(:key 表 手势序列)` | 一条按键 |
| `(:where-is 符号)` | 一条命令的按键 |
| `(:apropos 图案 范围)` | apropos 结果 |
| `(:lossage)` | 最近的按键 |
| `(:source 路径 偏移 行)` | 源码位置（只被 `HELP-FOLLOW` 直接处理，不渲染成页） |

链接对象 `help-link` 只装一个目标。`inline-object-presentation-type` 对结构体默认按类名找
presentation 类型，所以类名 `help-link` 与 `DEFINE-PRESENTATION-TYPE HELP-LINK` 对上即可；
`help-link->com-help-follow-link-at` 把它接到鼠标左键。帮助总览里「`C-h C-h` / `C-h ?`」
两行描述的是当前页本身，因此只写普通文字，不挂成点了不换页的链接。

`HELP-FOLLOW` 是唯一的跟随入口：`:source` 打开文件并落行，其余交给 `HELP-SHOW-TOPIC`。
`HELP-SHOW-TOPIC` 在 `RECORD` 为真时把当前主题压后退栈并清空前进栈；后退/前进自己传
`NIL`，重新渲染时不再记一笔。

## 4. 命令发现与补全

帮助系统不维护第二份命令名册：

- **命令名与显示名**问 CLIM 命令表：`COMMAND-LINE-NAMES-OF-TABLE`、
  `COMMAND-LINE-NAME-FOR-COMMAND`、`FIND-COMMAND-BY-NAME`（`extended-command.lisp`）；
- **文档**问 `(DOCUMENTATION 符号 'FUNCTION/VARIABLE)`；`define-command` 展开成
  `DEFUN`，首字符串就是文档字符串；
- **定义来源**问命令表外面的 `*COMMAND-SOURCES*` 注册表（`command-source.lisp`）：
  命令优先用它记的**顶层 `DEFINE-COMMAND` 形式**所在文件，再按「含 DEFINE 与符号名」找行
  （宏展开出来的 `DEFUN` 用 `sb-introspect` 会落到文件末尾附近，见
  `help-command-source-line` 的注释）；其它函数仍用 `sb-introspect` 的路径/字符偏移，
  字符偏移用 `help-line-at-character-offset` 换成行号；
- **补全候选**来自所有命令表 + 本编辑器自己的包（包名以 `EIKONAL` 开头）里有函数/变量/
  类/模式定义的符号。包限定名（`clim:draw-line*`）也能直接敲。

`help-command-tables` 在运行时按名字找表，不按包内变量引用：帮助文件加载时
`FUNDAMENTAL-TABLE` 在另一个系统里、`COMPLETION-TABLE` 可能还没定义；运行时它们都在。

## 5. 按键扫描

`help-table-bindings` 把一张 CLIM 命令表展开成叶子绑定：

- 前缀子表递归进去，把 `C-x` 与 `C-f` 拼回 `C-x C-f`；
- **子表不沿父表走**：`ENSURE-SUBTABLE` 给子表的默认父表是 global-table，沿下去会把全局键
  错拼成 `C-x C-…` 这种不存在的序列；
- 顶层的继承按 `command-table-inherit-from` 走，用 `(表 . 前缀)` 去重防环；
- 同一个序列从自己的表与父表各来一条时，保留先遍历到的那条（查找顺序靠前）。

`describe-key` 用 `READ-GESTURE` 逐键读，边读边按「精确命中 / 仍可能是前缀 / 完全没绑定」
三态判断；C-g / Esc 取消。手势写法统一由 `HELP-GESTURE-STRING` 产生：
`(#\x :control)` → `C-x`、`(:left)` → `<left>`、`#\Return` → `RET`。

## 6. Apropos 与 lossage

`C-h a` / `M-x apropos` 用 `cl-ppcre:create-scanner :case-insensitive-mode t`；正则写坏了
退回字面子串。匹配范围包括符号名、命令显示名和文档；`C-h a` 只看命令，`M-x apropos`
看所有符号。空图案匹配全部（`help-read-name` 的 `:ALLOW-EMPTY`）。

`C-h l` 靠一个 `PROCESS-GESTURE :before` 方法把命令循环收到的键盘手势记进
`*HELP-LOSSAGE*`（最多 300 条）。迷你缓冲里的正文由 `READ-MINIBUFFER-LINE` 直接读，
不经过命令循环，**不会**出现在 lossage 里；这是有意写明的边界，不是遗漏。

## 7. 已知边界

- 没有 `C-h e`（echo-area 消息历史）：迷你缓冲目前只有「当前一条消息」；
- lossage 只记命令循环，不记迷你缓冲正文（见上）；
- `C-h` 在**迷你缓冲的读行过程**里不打开帮助（`read-minibuffer-line` 只处理输入/补全/
  取消）；读完一行回到编辑区后照常可用；
- 帮助链接是缓冲区装饰 + CLIM presentation，不是 Emacs 的 text properties；帮助缓冲区
  只读，所以链接坐标不会因为编辑漂移；
- 源码行号依赖 SBCL `sb-introspect`；拿不到时只报文件名或「没有记录来源」，不假装知道。
- **引用扫当前 image 已加载系统的源文件**（ASDF 组件）**加同级 checkout 的目录**
  （六个可安装包 + `eikonal.clim` + `eikonal.harness`）：`_reference/`、`dist/`、
  `_eikonal-fasl/` 和 `.git/` 不在内；一次最多 400 条（`*help-xref-limit*`）。

## 8. xref（M-. 跳定义）

`xref.lisp` 是帮助来源数据的第二个消费者，不另建索引：

- **数据**：`xref-definition` 复用 `help-symbol-source-info`（SBCL 的
  `sb-introspect:find-definition-source`；命令走 `command-source` 注册表），返回
  `(VALUES 路径 偏移 行号)`。引用扫描与回跳栈的数据函数在 `xref-data.lisp`
  （从 `help-data.lisp` 拆出，ratchet 25 定义上限）。
- **行号换算**：SBCL 的偏移是 UTF-8 **字节**（不是字符），而且落点常在前一个顶层
  形式的末尾/注释块上。`help-line-at-character-offset` 按字节跳过空白与整行 `;` 注释，
  落到第一个代码字节再数换行——中文注释的文件才不会跳到 177 行。
- **跳转**：`M-.`（`xref-find-definition`）打开文件并把光标放到那一行；复用
  `help-open-source`，与帮助缓冲区里「定义于」链接是同一条路。
- **引用（M-?）**：`help-xref-references` 扫**已加载系统的 ASDF 源文件 + 同级 checkout**
  （六个可安装包 + `eikonal.clim` + `eikonal.harness`，表在
  `*help-xref-sibling-repos*`；未加载的包也能查到），按符号 token 匹配
  （大小写不敏感、判边界；`api:editor-window` 这种限定名也算，token 字符集不含冒号），
  结果渲染成 `:xref` 主题页；每行是 `文件:行` 链接（`:source`），RET 跳到
  `help-open-source`。同级 checkout 当前约 2480 个 `.lisp`/`.asd`，扫描一次约 0.9s
  （文件表逐层遍历，不建索引；`**` 展开更慢，见 `help-xref-package-files`）。
- **回跳（M-,）**：`help-open-source` 在跳之前把（缓冲区 行 列）压进
  `*help-xref-position-stack*`（上限 64），所以 M-.、引用页 RET、帮助里的 `s` 都能
  原路返回；`xref-pop` 弹出并回位，空栈只 beep + 提示。
- **边界**：只认当前 image 里加载过的定义；没加载的包/未编译的源码不在内。

## 9. 审计

旧 `check-help` / `check-xref` 审计已随 2026-11-23 门禁收缩退役；帮助页、Info、引用页
与回跳栈当前按本页场景手工验收（手势/按键绑定、`C-h f/v/o/k/c/w/b/m/a/l` 页面、
定义行号、`:xref` 文件:行链接、空栈/往返/缺 buffer 不压栈），没有自动计数。

## 10. 运行时自省同源与 schema

`PLATFORM-*`（`code/gui/clim-esa/platform.lisp`）把 `C-h` 的数据层整理成 plist 给
agent 工具与审计用，不自己解析帮助文本：

- `platform-command-plist` 的显示名/按键/来源/行号直接调 `help-data` 的
  `help-command-display-name` / `help-command-bindings` / `help-command-source-line`，
  `platform-where-is` 用同一组函数；
- `platform-modes` / `platform-buffer-state` 直接读 `base` 的注册表与缓冲区访问器；
- `platform-selection` / `platform-node-at-point` 读 session view state 与
  `document-node-at`，坐标一律是 document position。

每个结果都带 `:schema-version`（`+PLATFORM-SCHEMA-VERSION+`，增删字段时 +1）。
`editor-document` 默认只给 `count/revision/modified/format`，整棵树必须显式
`:full t`（审计断言默认不返回 `:node-list`）。

原 `check-platform-same-source` 已随 2026-11-23 门禁收缩退役；它当时对**全部**用户
命令、全部模式、3 种缓冲区、selection 与 node-at-point 做逐字段相等断言，并检查
schema 版本与「harness 渲染层没有从文本反解析」。当前没有独立审计，按本条手工抽验。

## 11. 构建图查询（`eikonal.project`，PJ1）

`C-h` 回答「运行时是什么」；构建图查询回答「构建上在哪、归谁、改它影响谁」。
两者同源但不互相依赖：

- 系统：`eikonal.project`（`code/project/`，只依赖 `eikonal.conditions` + ASDF/UIOP）。
  **不**进 `eikonal.base` / `eikonal.editor` 的启动依赖：平台 `:project` 查询第一次
  调用时才 `asdf:load-system`，失败只返回结构化错误。
- 查询（都返回 plist，复数查询带 `:total` / `:truncated`，默认 `:limit 20`，不返回
  文件正文）：
  - `project-systems` / `project-system`：ASDF 图、层、文件数、正向/反向系统边；
  - `project-file`：`path` / `system` / `layer` / `lines` / `purpose` / `packages` /
    `imports` / `definitions`（名字/种类/行号/签名）；
  - `project-find-definition` / `project-search`：按名字或 glob 找 `path:line`；
  - `project-dependents`：系统级反向 ASDF + 文件级 `defpackage :import-from`，
    标 `:declared-p`；
  - `project-closure`：`asdf:required-components` 的 `load-op`/`compile-op` 闭包；
  - `project-check`：未声明的 import、组件描述漂移、外部路径、缺文件头（只报告）。
- 入口：
  - 平台查询 `:project`（参数 `:query` / `:system` / `:path` / `:symbol` /
    `:pattern` / `:limit`），harness 工具 `lisp-project` 是它的薄封装；
  - 人：`M-x project-describe-file`，迷你缓冲一行显示当前文件的
    system/layer/行数/用途。
- 快照：`documentation/project-index.sexp` 由 `make index` 用同一份 Lisp 生成，
  `make docs` / `make release-check` 跑 `--check` 查漂移；快照不写绝对路径，省略
  逐文件层与定义（层可由系统/路径表恢复，定义按需重建）。进程缓存
  `_eikonal-fasl/project-index.sexp` 按 git commit + 文件 mtime/size 失效，不入库。
- 边界：ASDF `:depends-on` 漏写由 `project-check` 报、不自动修；vendored 树
  （`esclados/`、`text-editing/`、`utilities/print-items/`）只作为依赖边界，不索引
  文件元数据；同级 checkout 只记系统名，不读源码树。
