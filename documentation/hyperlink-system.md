# 超链接系统（打开 / 跟随 / 编辑）

> 状态：current；最后核对：2026-12-21。`eikonal.hyperlink` 是 core 组件；follow 协议覆盖
> cross-reference。相邻设计见 [document-model.md](document-model.md)、
> [eikon-mode.md](eikon-mode.md)、help-system.md。

## 0. 一句话

超链接是 **URI 目标**的 document 对象；cross-reference 是**文档对象 identity** 的交叉
引用。两者共用一条 `open-link` follow 协议、一套每窗历史与 `M-n`/`M-p`，但数据与 provider
分开：`eikonal.hyperlink`（core）与 `eikonal.eikon`。

## 1. 三种数据形态

| 形态 | 数据 | 产生方式 | 渲染 |
| :--- | :--- | :--- | :--- |
| `hyperlink-object` | label / url / title，kind `:link` | `make-hyperlink`、`.eikon` 页面、聊天/Markdown resolver | `link` face + 下划线（`draw-inline-object`） |
| text-run `:link` | 节点属性里的 URL 或 `kill-ring-origin` | Markdown 链接/自动链接、kill ring 来源 | 蓝字 |
| `help-link` | 帮助主题目标 | `help-render-output` 的 span | presentation，由 `help-follow` 处理 |

`hyperlink-object` 只是数据：命中、选中、编辑草稿与历史都在 view state（每窗一份），不在
对象里，也没有全局 `*active-link*`。

## 2. core 位置与来源

`eikonal.hyperlink` 是 **core 组件**，由 `eikonal.editor.base` 默认构建
（`code/gui/clim-esa/base/hyperlink-commands.lisp` 等）；不是运行时包，没有
`eikonal-package.sexp`。`eikonal.editor` 依赖它的渲染/命令层，反向不依赖。旧
`eikonal.link` 包、系统、仓库与清单已删除；旧名字（`link-object`、`make-link`、
`link-view-state`、`link-back` …）没有 alias/子类/转发层。`.eikon` 仍是 v1：新页面写
`(link "label" "https://…")`（Lisp 构造器仍是 `eikonal.hyperlink:hyperlink`），导言写
`(preamble :version 1 :requires ("eikonal.hyperlink"))`；旧 `(eikonal.link:make-link ...)`
页面落占位。

## 3. 打开 / 跟随协议

核心入口是 `eikonal.editor.base:open-link`（经 `eikonal.editor.api` 暴露）。
`register-link-scheme` / `unregister-link-scheme` 让包接管自己的 scheme（如
`eikonal.wiki.ui` 的 `wiki:Page#anchor`），在通用外部打开器之前分派；handler 拿到完整 URL，
返回真表示已处理。

- `(open-link "https://example.com")`：字符串走外部打开器或复制到 kill ring；对
  `hyperlink-object` 取 URL 再递归；对 cross-reference 导航到目标、对嵌入文档打开页面、对
  公式进入结构编辑、对图片打开文件（eikon 的方法）。
- 成功打开后调用 `*link-opened-hook*`（参数是原始目标）；`eikonal.hyperlink` 把它接到
  `note-followed`，记进当前窗格历史。
- `hyperlink` 与 `cross-reference` 共用 `followable-p` / `follow-target-of`：前者是泛型
  （hyperlink、cross-reference、嵌入文档、公式、图片给方法）；后者是 `M-n`/`M-p` 与点击的
  宽口径；`hyperlink-at-position` / `hyperlinks-in-document` 只认 URI 超链接。
- 字符串链接默认复制到 kill ring；外部打开器由 `*open-link-function*` 显式配置，不偷偷起
  进程。只读 surface 点击链接走 `open-link`；可编辑 surface 点击只提示 `C-c C-o`。

## 4. 每窗状态与命令

`hyperlink-view-state` 存在 `document-view-state` 的包私有槽（键 `:hyperlink`）：`hit`
（当前命中链接）、`selected`（选中的 `hyperlink-object`）、`edit`（编辑草稿 plist）、
`history`/`forward`（历史，存 URL **或** cross-reference 等对象）。两个窗格看同一份
document 时各有各的状态；`clear-hyperlink-state` 只清一个窗格。

| 命令 | 键 | 行为 |
| :--- | :--- | :--- |
| `link-open`（core `document-structure-code.lisp`） | – | 右键/`M-x` 打开光标处链接/对象 |
| `hyperlink-back` / `hyperlink-forward` | – | 本窗格 follow 历史后退/前进 |
| `hyperlink-goto-next` / `hyperlink-goto-previous` | `M-n` / `M-p` | 按节点顺序走可打开目标（hyperlink + cross-reference） |
| `eikon-insert-link` | `C-c C-l` | 读 label/URL 插入 `hyperlink-object` |
| `eikon-open-at-point` | `C-c C-o` | 统一 `open-link` follow（链接/对象/嵌入文档/公式/图片） |

## 5. 渲染、聊天与边界

渲染（`inline-object-p` / `inline-object-metrics` / `draw-inline-object` /
`inline-object-presentation-type` / `insert-document-object`）都在
`hyperlink-render.lisp`；颜色走主题 `link` face，缺 face 回退蓝色下划线。聊天 Markdown
行内链接由 `:link` inline resolver 解析成 `hyperlink-object`；没有 resolver 时回落 text-run
+ `:link`，不报错。`make-load-form` 写 `eikonal.hyperlink:link`，页面写 `(link …)`，
`.eikon` roundtrip 与 `requires` 都由页面 codec 从同一 provider 推导。

`hyperlink` 只表示 URI 目标；cross-reference 的 identity/编号/题注在 `eikonal.eikon`
（[eikon-mode.md](eikon-mode.md) §10），不在本包。xref（源码符号定义/引用导航）是另一条线，
`M-.` 不走 `open-link`。不做任意 Lisp 对象链接基座；`document-object-link-target` 仍是
协议，具体类由 core 的 hyperlink 与各包特化。`open-link` 名字保留为 follow 协议动词。

## 6. 测试

手动覆盖对象/序列化/节点/度量/绘制、查询与 follow 目标、每窗状态、open/nav、Markdown
resolver、旧页面占位与新页面往返（原 `check-hyperlink` 审计已退役）；
`code/eikon/tests/check-eikon-cross-reference.lisp` 覆盖 cross-reference。
