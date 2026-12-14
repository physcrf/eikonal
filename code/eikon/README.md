# eikonal.eikon

`eikonal` 的全量文档模式：`.eikon` 页面、`eikon-mode`、嵌入文档引用、图片对象、sketch 演示与绘图。

> 状态：current；最后核对：2026-12-11（SK2）。
>
> UD3 起并入 core 的 eikonal 源码树（`code/eikon/`），不再是同级可安装包；版本/API/
> 系统见 [包索引](../../documentation/package-index.md)。

- `.eikon` 默认格式，页面版本 v1（EF1）；没有旧版本迁移分支。
- 页面构造器有去掉 `MAKE-` 的短别名：`block-page`、`image`、`drawing`、
  `hyperlink`、`citation`、`pdf-image`、`tex-block`、`latex-document`、
  `embedded-document`（`math-formula`/`figure`/`cross-reference` 一直是短名）。
  保存写短名；`make-…` 仍是 Lisp 构造器，但不再登记为页面操作符，
  旧页面里的 `make-…` 形式落占位（`.eikon` 没有历史兼容层）。
- 旧 `.eik` 后缀已退役（2026-11-14）：不再登记为文档格式，按普通纯文本打开；
  需要保留对象结构时，把文件改名为 `.eikon` 再打开。
- 公式来自 `eikonal.math`；超链接来自 core 的 `eikonal.hyperlink`（HX1），
  本包不再依赖 `eikonal.link`。
- **图片（MG1，2026-12-03）**：`eikonal.image` 子系统随本包分发（源码 `image/`，
  系统定义 `eikonal.image.asd`），系统名与 Lisp 包名保留；清单的 `:systems` 含
  `eikonal.image`，原先 image 包的 14 条命令与 teardown 一起并进 `eikon`
  运行时包，不再有独立的 `image` 可安装包。图片对象、SVG/DSL/PDF provider、
  APNG 播放与 LaTeX assets 的细节见 [image/README.md](image/README.md)。
- **Sketch 演示动画（SK1，2026-12-10；SK2 收进 image 子系统）**：页面里写
  `(sketch "demos/wave.lisp" :class "WAVE" :width 480 :height 320 :fps 20)`，
  只存来源/类名/盒/参数，**不存 Lisp 代码**；打开文档是惰性占位，`M-x
  sketch-run-at-point` 确认后才 `load` 并播放。编程模型是 `eikonal.image` 的
  子系统 `eikonal.sketch`（源码 `image/sketch/`，系统定义 `eikonal.sketch.asd`
  在包根，只依赖 CLIM）：`defsketch` 的 body 是每帧
  `draw`，帧时钟由 document surface 的动画 tick 推进，鼠标/键盘事件送进 demo，
  `Esc` 退出键位、`C-x`/`M-x` 仍归编辑器。附 `demos/wave.lisp` + `demos/wave.eikon`。
- 缺包/未登记/运行时失败走核心 `placeholder-object`，保存写回源码；页头 `eikonal-requires` 从内容推导。
- **Style（BK1 P1）**：页头新增 `eikonal-style`（旧页按 `generic` 解释；保存规范写入）。
  style 是数据（注册表/继承/契约），核心在 `eikonal.eikon`；`eikonal.eikon.generic`
  是第一个 style 系统（heading 1–6、`1`/`1.1` 编号）。页面声明了未加载的 style 时
  **只读打开**，`M-x eikon-load-style` 按 `eikonal.eikon.<name>` 加载后重开。
  页头已知字段（style/title/author/date/edition）进 document，未知 `eikonal-*` 字段原样写回。
- **Include / 生成块（BK1 P2）**：`:include` 块只存 `:path`（相对包含它的文件）和
  可选 `:title`，打开默认加载；缺文件/循环是块级占位 + 原因，整本书仍可编辑。保存
  只写声明、只重写脏章；`:toc`/`:title-page` 生成块只存声明。`M-x
  eikon-insert-include` 插入，`M-x eikon-load-include-blocks` 重新加载。
- **流式页面写（EL1 P2）**：保存逐元素写、每行一个元素，不先构造整份
  `(DOCUMENT …)` form；19k 段 4.26MiB 保存从 206ms 降到 80ms，页面仍可正常读回。
- **Book style / 生成块（BK1 P3 第一片）**：`eikonal.eikon.book` 继承 generic，把
  level 1–3 解释成章/节/小节，`:toc`/`:title-page` 是生成块（打开/切 style 时按页头
  与标题骨架算在内存，保存只写声明）。`M-x eikon-switch-style` 只换解释、不重写树，
  目标表达不了现有层级就报错不改；`M-x eikon-new-book` 建带标题页 + TOC 的书；
  `M-x eikon-refresh-generated-blocks` 重算；普通文档也可用
  `M-x eikon-insert-toc` 插入/刷新可点击目录（已有目录不重复插，深度取 style）。
  `M-x eikon-next-chapter` /
  `eikon-previous-chapter` / `eikon-goto-chapter` 在顶层 include 或 level-1 标题之间跳。
  `M-x eikon-goto-heading` 列出全书标题（含已加载 include 的子标题）按层级缩进选择，
  作为轻量大纲选择器；仍没有独立大纲面板。
- **标题锚点/跨章链接（BK1 P4 第一片）**：标题自动生成 slug id（重复加 `-2`，可用
  `:id` 覆盖）；链接目标 `#intro` 或 `ch1.eikon#intro` 经 core 的 OPEN-LINK 钩子跳到
  目标标题（同页/跨页）。`M-x eikon-goto-anchor` 按 id 跳。
- **预算化 include 加载（BK1 P5 第一片）**：`EIKONAL.EIKON::*EIKON-INCLUDE-LOAD-BUDGET*`
  按字节限制一次加载；放不下的章变 `:budget` 占位，`M-x eikon-load-include-blocks`
  无预算强制补齐。默认不限，现有书行为不变。`M-x eikon-unload-chapter` 把一章退回
  未加载声明；文档有未保存改动时拒绝，`FORCE` 才丢弃。`M-x eikon-unload-all-chapters`
  一次卸下所有已加载章（有改动先问 yes/no）。
  TOC 条目带 `#锚点` 链接，点条目跳到对应标题；层级用空格缩进（仍无页码）。
- **LaTeX 结构导出（BK1 P4 第一片 / EX4）**：`M-x eikon-export-book-latex` 把 book
  写成 `\documentclass{book}` 主文件 + 每章一个 `.tex`（主文件 `\include` 它们），
  内联内容按文档顺序写入；公式/链接/图片/代码/引用有基本映射，表格写成 `tabular`，
  未覆盖形式留注释。
  - `eikon-export-latex` 的 `:engine` 有两个值：`:xelatex`（默认）保留 `ctex` +
    Unicode 数学，中文题注/引用可直接编；`:pdflatex` 用 T1/`inputenc`/`lmodern`/
    `amssymb`/`geometry`/`microtype`，数学走 `:ascii` 符号通道（`\alpha`、
    `\langle`…）。**含中文标题/caption 的文档在 `:pdflatex` 下会被明确拒绝**，
    不产出半坏的 PDF。
  - 前置条件：本机有 `pdflatex` / `xelatex`。复现 quapi：
    `(eikonal.eikon:eikon-export-latex document #p"out/" :basename "quapi"
    :engine :pdflatex :citations :cite)`，再在 `out/` 里跑两遍
    `pdflatex -interaction=nonstopmode -halt-on-error quapi.tex`；回归审计是
    `sbcl --non-interactive --load dev/audits/check-eikon-latex-compile.lisp`。
  - `M-x eikon-export-book-pdf` 与 `eikon-export-latex` 共用同一份前导，默认跑
    两遍 XeLaTeX；`*EIKON-LATEX-ENGINE*` 可改。
  - **IMG1（2026-11-30）**：`figure` 接受 `eikonal.image:image-object`（SVG/PDF/DSL
    都行）；导出前统一把所有图写进 `out/assets/`，`.tex` 用相对路径。PDF 复制原文件
    并写 `\includegraphics[page=N]`，不先栅格化；SVG/DSL 生成矢量 PDF，缺矢量工具
    时退回 PNG 并在 stderr 记明。导出的目录可直接 XeLaTeX 编译。
- **引用汇总（BK1 P4 第一片 / EX4.3）**：`M-x eikon-citation-summary` 按 CB1 的
  citation 对象取 key（含已加载 include），汇总次数/缺失。页头
  `eikonal-bibliography` 指向的 `.bib` 在打开时建立**每书数据库**（citation 对象
  携带 database，不覆盖 ebib 全局默认库）；`M-x eikon-load-bibliography` 可显式
  重载。两本不同 `.bib` 的书可以同时打开。
  LaTeX/PDF 导出的 `:citations` 默认是 `:hyperlink`（XR1 语义：字面 `[n]`/作者年
  + `\hyperlink`，不依赖 `\cite` 计数器）；显式给 `:cite` 时改写成
  `\cite{key}`（键序 = 首次引用序），文献表仍由同一索引生成，并在 `\include`
  拆章时回归主文件。
- **安全边界**：`.eikon` 是可执行 Lisp 页面（载入即 `read` + `eval`），不是纯数据
  格式；打开不可信页面等于执行代码。载入时 `*READ-EVAL*` 已关（`#.` 不会在读取阶段
  执行），但顶层形式仍会求值；公式形式带 `:version` 也仍按代码读——只打开来源可信
  的页面。

> **2026-11-25 现状（MC1 已落地）**：页面公式是构造器节点 + 字符算符
> （`(seq (var "a") #\= (var "b"))`，`big` 无 body，上下限走 `sub`/`sup`），
> 页面可用受控 import 省略 `eikonal.math:` 前缀；旧 quoted-list 页面和迁移入口
> 已删除，`.eikon` 没有历史兼容层。见 eikonal
> `eikonal/documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-MC1-math-constructors.md`）。

> **2026-11-27 XR1 已落地**：页面支持 `(reference "label")`、`(figure ...)`、
> table/code `:caption`/`:label`、`(eikonal.ebib.page:citation ...)`、
> `:bibliography` / `:list-of-figures` / `:list-of-tables` / `:label-index`
> 生成块。引用按对象 identity 解析，label 保存前物化；编号由
> `document-numbering` + 引用索引派生；LaTeX/PDF 导出用字面号 +
> `\hyperlink`/`\hyperref`，不依赖 `\ref`/`\cite`。同日第一轮审查修复了
> identity 共享、include 编号、figure 不计公式号、bibliography 时序、numeric
> 缺 key/括号/切 style、XeLaTeX/caption 导出；结果与边界见
> `eikonal/documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-XR1-document-references.md` 与 `2026-11-XR1-review-fixes.md`）。

键位：`C-m` 插入行内公式、`C-M` 插入 display **样式**公式（同一个插入路径，只差
`:style`；仍是 inline-object，不单独成行）、`C-c C-m` 插入空公式并进入输入、`C-c C-l` 链接、
`C-c C-i` 图片、
`C-c C-d` 文档引用、`C-c C-o` 打开、`C-c C-e` 编辑对象（公式内进入结构编辑，
退出用 `C-c C-q` / `C-c C-]`）、
`C-c C-t` 表格、`C-c C-h/j/q/k` 标题/列表/引用/代码；`M-1/M-2/M-3` 分别插入 section/subsection/subsubsection。标题自动编号（1、1.1、2…），改级别后重排。公式输入（含块内公式，document undo/redo 保持对象身份）中
`Tab`/`Shift-Tab` 跳空槽，普通方向键走子式（文本叶内按字符），`C-c C-\` 补全符号名、`C-c C-;` 选模板、`C-c C-'` 选符号、`C-c C-|` 图形符号菜单、`C-c C-}` 模板调色板、`C-c C-@` 选区、`C-c C-A` 选中父节点、`C-c C-+` 多段选区、`C-c C-a/x/v` 子式 copy/cut/paste，`C-c C-]` 退出；
公式中 `C-c C-q` 退出结构编辑，`C-c C-]` 把光标放到公式后；`C-c C-e` 是进入，不是退出；`C-c C-i/t/k/l` 分别委托 math 的
insert/type/delete/last。

设计见 `eikonal/documentation/eikon-mode.md`。
