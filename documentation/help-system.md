# 帮助系统（仿 Emacs 的 C-h）

> 状态：current；最后核对：2026-12-30。这套 `C-h` 命令同时是运行时的**人类侧自省
> 面**；命令系统、模式系统的文档见 mode-system.md 等。

## 0. 一句话

**帮助是一块只读的 `*Help*` 缓冲区**：每段可点文字都挂着一个「主题」plist；`C-h` 一族
把不同主题写进这块缓冲区，`RET` / 鼠标沿主题走，`l` / `r` 在主题历史里后退前进，
`TAB` / `S-TAB` 在链接间移动。

## 1. 对照 Emacs

`C-h f/v/o/k/c/w/b/m/a/l` 分别对应用户命令 `describe-function` / `describe-variable` /
`describe-symbol` / `describe-key` / `describe-key-briefly` / `where-is` /
`describe-bindings` / `describe-mode` / `apropos-command` / `view-lossage`；`C-h i` 开
`info`（`com-info`，手册内 `n`/`p`/`g`/`l`/`i`/`q`），`C-h ?` / `C-h C-h` 是
`help-for-help`，`M-x describe-hook` 看钩子签名/文档/handler。help-mode 的 `q`/`ESC`
关闭、`RET`/`TAB`/`S-TAB` 跟随与移动链接、`l`/`r` 后退/前进、`s` 打开当前主题源码。

帮助页 `Shift+方向键` 扩选区（共用 `COM-DOCUMENT-SURFACE-EXTEND-SELECTION`）。`C-h` 没有
另造前缀表（`TBL:SET-KEY` 自动建 CLIM 子表）；帮助缓冲区有 `help-table`（继承
`document-surface-table`），帮助页显示在主编辑区 document surface 上，方向键/翻页走
`COM-DOCUMENT-SURFACE-*`。前缀键在迷你缓冲回显 `C-h-` / `C-c-`。

## 2. 帮助缓冲区与主题

`help-buffer` 是 `BASE:TEXT-BUFFER` 的子类，多四个槽：`help-current-topic`、
`help-back-stack` / `help-forward-stack`、`help-link-spans`（本页链接坐标与目标，按起点
排序）。`make-help-buffer` 造空缓冲区、设为 `help-mode` 并打开 `base:read-only-mode`。

帮助默认在当前页打开：`*HELP-DOCUMENT-VIEW-P*` 初值 NIL，`HELP-SHOW-TOPIC` 直接
`SHOW-BUFFER` 切到只读 `*Help*` 页；命令、链接与 `l`/`r` 历史都在这一页工作。独立
document 窗口目前只能从内部命令 `com-show-help-document` 打开（`M-x` 无入口），探针可绑
`*HELP-DOCUMENT-VIEW-P*` 为 T。帮助页替换整个窗口时记录原布局；`q`/`ESC` 关闭后由 timer
观察者还原原布局再 `CLOSE-BUFFER` 摘掉帮助缓冲区，替换目标是打开帮助前那一页；布局只在
第一次打开时动，沿链接换主题只重写正文。源码链接先还原布局并保证编辑区可见再打开。

`HELP-RENDER-OUTPUT` 清空并重写正文，再沿 `HELP-SPAN` 补上
`:presentation (make-help-link target)` + `:ink` 装饰；`PRESENT-TEXT-SPAN` 把它记成 CLIM
presentation，鼠标点击与键盘跟随同路。写帮助缓冲区与审计读正文都拿
`*HELP-BUFFER-LOCK*`。

主题是 plist，第一个元素是种类：`(:help)`；`(:function 符号)` / `(:variable 符号)` /
`(:symbol 符号)`；`(:mode 模式对象 [缓冲区])`；`(:bindings 表 标签)` / `(:key 表
手势序列)`；`(:where-is 符号)`；`(:apropos 图案 范围)`；`(:lossage)`；`(:source 路径 偏移
行)`（只被 `HELP-FOLLOW` 直接处理，不渲染成页）。

链接对象 `help-link` 只装一个目标；`inline-object-presentation-type` 对结构体默认按类名找
presentation 类型，`help-link->com-help-follow-link-at` 把它接到鼠标左键。`HELP-FOLLOW` 是
唯一跟随入口：`:source` 打开文件并落行，其余交 `HELP-SHOW-TOPIC`；`HELP-SHOW-TOPIC` 在
`RECORD` 为真时压后退栈并清空前进栈，后退/前进传 NIL 不再记历史。

## 3. 命令发现与补全

帮助不维护第二份命令名册：

- **命令名与显示名**问 CLIM 命令表：`COMMAND-LINE-NAMES-OF-TABLE`、
  `COMMAND-LINE-NAME-FOR-COMMAND`、`FIND-COMMAND-BY-NAME`（`extended-command.lisp`）；
- **文档**问 `(DOCUMENTATION 符号 'FUNCTION/VARIABLE)`；`define-command` 展开成 `DEFUN`，
  首字符串就是文档字符串；
- **定义来源**问 `*COMMAND-SOURCES*`（`command-source.lisp`）：命令优先用它记的顶层
  `DEFINE-COMMAND` 形式所在文件，再按「含 DEFINE 与符号名」找行；其它函数用
  `sb-introspect` 的路径/字符偏移，`help-line-at-character-offset` 转行号；
- **补全候选**来自所有命令表 + 本编辑器自己的包（包名以 `EIKONAL` 开头）里有函数/变量/
  类/模式定义的符号。包限定名（`clim:draw-line*`）也能直接敲。

`help-command-tables` 运行时按名字找表，不按包内变量引用。`help-table-bindings` 把命令表
展开成叶子绑定：前缀子表递归、把 `C-x` 与 `C-f` 拼回 `C-x C-f`；**子表不沿父表走**（默认
父表 global-table）；顶层继承按 `command-table-inherit-from` 走并用 `(表 . 前缀)` 去重防
环；同一序列来自自己表与父表时保留先遍历到的。`describe-key` 用 `READ-GESTURE` 逐键读，
按「精确命中 / 仍可能是前缀 / 完全没绑定」三态判断，C-g/Esc 取消；手势写法由
`HELP-GESTURE-STRING` 产生。

## 4. Apropos 与 lossage

`C-h a` / `M-x apropos-symbols` 用 `cl-ppcre:create-scanner :case-insensitive-mode t`；正则写坏
退回字面子串。匹配符号名、命令显示名和文档；`C-h a` 只看命令，`M-x apropos-symbols` 看所有符号；
空图案匹配全部。`C-h l` 靠 `PROCESS-GESTURE :before` 把命令循环收到的键盘手势记进
`*HELP-LOSSAGE*`（最多 300 条）；迷你缓冲正文由 `READ-MINIBUFFER-LINE` 直接读，不经过
命令循环，**不会**出现在 lossage 里。

## 5. 已知边界

- 没有 `C-h e`（echo-area 消息历史）；lossage 不记迷你缓冲正文；`C-h` 在迷你缓冲读行
  过程里不打开帮助；
- 帮助链接是缓冲区装饰 + CLIM presentation，不是 text properties；帮助缓冲区只读，链接
  坐标不会因编辑漂移；
- 源码行号依赖 SBCL `sb-introspect`，拿不到时只报文件名或「没有记录来源」；
- 引用扫当前 image 已加载系统的源文件（ASDF 组件）加同级 checkout 目录（表在
  `code/gui/clim-esa/xref-data.lisp` 的 `*help-xref-sibling-repos*`；表含
  pdf/ebib/latex/loom 与 `eikonal.knowledge` 的 ebib/wiki/rag（嵌套路径）、
  `eikonal.clim`、`eikonal.harness`；core Markdown 作为已加载系统参与）：
  `_reference/`、`dist/`、`_eikonal-fasl/`、`.git/`
  不在内；一次最多 400 条（`*help-xref-limit*`）。

## 6. xref（M-. 跳定义）

- **数据**：`xref-definition` 复用 `help-symbol-source-info`（SBCL
  `sb-introspect:find-definition-source`；命令走 `command-source` 注册表），返回
  `(VALUES 路径 偏移 行号)`；引用扫描与回跳栈的数据函数在 `xref-data.lisp`。
- **行号换算**：SBCL 偏移是 UTF-8 **字节**且常落在前一个顶层形式末尾/注释块；
  `help-line-at-character-offset` 按字节跳过空白与整行 `;` 注释，落到第一个代码字节再数
  换行。
- **跳转**：`M-.`（`xref-find-definition`）打开文件并把光标放到那一行，复用
  `help-open-source`。
- **引用（M-?）**：`help-xref-references` 扫已加载系统 ASDF 源文件 + 同级 checkout（表在
  `*help-xref-sibling-repos*`；未加载的包也查），按符号 token 匹配（大小写不敏感、判边界；
  限定名也算），渲染成 `:xref` 主题页，每行 `文件:行` 链接；不建索引。
- **回跳（M-,）**：`help-open-source` 跳前把（缓冲区 行 列）压进
  `*help-xref-position-stack*`（上限 64），`xref-pop` 弹出回位，空栈只 beep + 提示。
- **边界**：只认当前 image 里加载过的定义；未加载的包/未编译源码不在内。

## 7. 运行时自省与构建图查询

`PLATFORM-*`（`code/gui/clim-esa/platform.lisp`）把 `C-h` 的数据层整理成 plist 给 agent
工具与审计用，不自己解析帮助文本：`platform-command-plist` 的显示名/按键/来源/行号直接
调 `help-data` 的函数，`platform-where-is` 同组；`platform-modes` /
`platform-buffer-state` 直接读 `base` 注册表与缓冲区访问器；`platform-selection` /
`platform-node-at-point` 读 session view state 与 `document-node-at`，坐标一律是 document
position。每个结果带 `:schema-version`（`+PLATFORM-SCHEMA-VERSION+`，增删字段 +1）。
`editor-document` 默认只给 `count/revision/modified/format`，整棵树须显式 `:full t`。

`eikonal.project`（`code/project/`，只依赖 `eikonal.conditions` + ASDF/UIOP）回答「构建上
在哪、归谁、改它影响谁」；不进启动依赖，平台 `:project` 查询第一次调用时才
`asdf:load-system`。查询返回 plist（复数带 `:total` / `:truncated`，默认 `:limit 20`，
不返回正文）：`project-systems` / `project-system`、`project-file`、`project-find-definition`
/ `project-search`、`project-dependents`、`project-closure`、`project-check`（未声明 import、
组件描述漂移、外部路径、缺文件头，只报告）。入口：平台查询 `:project`、harness 工具
`lisp-project`、`M-x project-describe-file`。快照是进程缓存
`_eikonal-fasl/project-index.sexp`（按 git commit + 文件 mtime/size 失效，不入库）。边界：
`project-check` 只报不自动修；vendored 树只作依赖边界；同级 checkout 只记系统名。帮助页、
Info、引用页与回跳栈按本页场景手工验收，没有自动计数。
