# 超链接系统（打开 / 跟随 / 编辑）

> 状态：current；最后核对：2026-12-04（退役审计状态复核；HX1：`eikonal.link` 并入 core 的
> `eikonal.hyperlink`，旧包/旧类/旧构造器/旧命令全部删除；follow 协议覆盖
> cross-reference）。当前能力与缺口以 [status.md](status.md) 为准。
> 相邻设计见 [document-model.md](document-model.md)（document 对象）、
> [eikon-mode.md](eikon-mode.md)（cross-reference）与
> [help-system.md](help-system.md)（帮助链接）。

## 0. 一句话

超链接是 **URI 目标**的 document 对象；cross-reference 是**文档对象 identity**
的交叉引用。两者共用一条 `open-link` follow 协议、一套每窗历史与 `M-n`/`M-p`，
但数据与 provider 分开：`eikonal.hyperlink`（core）与 `eikonal.eikon`。

## 1. 三种数据形态

| 形态 | 数据 | 产生方式 | 渲染 |
| :--- | :--- | :--- | :--- |
| `hyperlink-object` | label / url / title，document kind `:link` | `make-hyperlink`、`.eikon` 页面、聊天/Markdown resolver | `link` face + 下划线（`draw-inline-object`） |
| text-run `:link` | 节点属性里的 URL 或 `kill-ring-origin` | Markdown 链接/自动链接、kill ring 来源 | 蓝字 |
| `help-link` | 帮助主题目标 | `help-render-output` 的 span | presentation，由 `help-follow` 处理 |

`hyperlink-object` 只是数据：命中、选中、编辑草稿与历史都在 view state
（每窗一份），不在对象里，也没有全局 `*active-link*`。

## 2. core 位置与硬切（HX1）

- 包 `eikonal.hyperlink` 是 **core 组件**，由 `eikonal.editor.base` 默认构建
  （`hyperlink-packages/objects/render/commands.lisp`）；不是运行时包，没有
  `eikonal-package.sexp`、没有独立安装清单、也不在 `eikonal-package.sexp` 里。
- `eikonal.editor` 依赖它的渲染/命令层；它不反向依赖 `eikonal.editor`。
- 旧 `eikonal.link` 包、系统、仓库与清单已删除（仓库快照在
  [archive/2026-11-HX1-eikonal-link-repo.tar.gz](archive/2026-11-HX1-eikonal-link-repo.tar.gz)）；
  旧名字（`link-object`、`make-link`、`link-view-state`、`link-back` …）没有
  alias/子类/转发层。
- `.eikon` 仍是 v1：新页面写
  `(eikonal.hyperlink:hyperlink "label" "https://…")`（`make-hyperlink` 的短别名），
  头部写 `;;; eikonal-requires: eikonal.hyperlink`。旧
  `(eikonal.link:make-link ...)` 页面按 EF1 现有的缺 provider/未知操作符路径落占位，
  不是兼容目标。

## 3. 打开 / 跟随协议

核心入口是 `eikonal.editor.base:open-link`（经 `eikonal.editor.api` 暴露）：

```lisp
(register-link-scheme "wiki" #'open-wiki-link) ; package-owned scheme
```

`register-link-scheme` / `unregister-link-scheme` 让包接管自己的 scheme（例如
`eikonal.wiki.ui` 的 `wiki:Page#anchor`），在通用外部打开器之前分派；handler
拿到完整 URL，返回真表示已处理。

```lisp
(open-link "https://example.com")        ; 字符串：外部打开器或复制到 kill ring
(open-link hyperlink-object)             ; 文档对象：取 URL 再递归
(open-link cross-reference)              ; eikon 的方法：导航到目标
(open-link embedded-document-object)     ; eikon：打开嵌入页面
(open-link formula)                      ; eikon：进入公式结构编辑
(open-link image-object)                 ; eikon：打开图片文件
```

- 成功打开后调用 `*link-opened-hook*`，参数是原始目标（URL 字符串或对象）；
  `eikonal.hyperlink` 把它接到 `note-followed`，记进当前窗格历史。
- `hyperlink` 与 `cross-reference` 共用 `followable-p` / `follow-target-of`：
  - `followable-p` 是泛型；hyperlink、cross-reference、嵌入文档、公式、图片给方法。
  - `follow-target-at-position` / `follow-targets-in-document` 是 `M-n`/`M-p`
    与点击的宽口径；`hyperlink-at-position` / `hyperlinks-in-document` 只认
    URI 超链接（含 text-run 的 `:link`）。
- 字符串链接默认复制到 kill ring；外部打开器由 `*open-link-function*` 显式配置，
  不偷偷起进程。只读 surface 点击链接走 `open-link`；可编辑 surface 点击只提示
  `C-c C-o`（保留放光标语义）。

## 4. 每窗状态与命令

`hyperlink-view-state` 存在 `document-view-state` 的包私有槽（键 `:hyperlink`）：

| 槽 | 内容 |
| :--- | :--- |
| `hit` | 这个窗格当前命中的链接（URL 或对象） |
| `selected` | 当前选中的 `hyperlink-object`（编辑入口用） |
| `edit` | 链接编辑草稿 plist（label/url/title） |
| `history` | follow 历史（HX1.4 起存 URL **或** cross-reference 等对象） |
| `forward` | 前进历史 |

两个窗格看同一份 document 时各有各的状态；同一窗格反复取到同一个 state。
`clear-hyperlink-state` 只清一个窗格。

命令：

| 命令 | 键 | 行为 |
| :--- | :--- | :--- |
| `link-open`（core `document-structure-code.lisp`） | `C-c C-o` | 打开光标处链接/对象 |
| `hyperlink-back` / `hyperlink-forward` | – | 本窗格 follow 历史后退/前进 |
| `hyperlink-goto-next` / `hyperlink-goto-previous` | `M-n` / `M-p` | 按节点顺序走可打开目标（hyperlink + cross-reference） |
| `eikon-insert-link` | `C-c C-l` | 读 label/URL 插入 `hyperlink-object` |
| `eikon-open-at-point` | – | 统一 `open-link` follow（不再按类型硬分派） |

## 5. 渲染、聊天与 Markdown

- 渲染：`inline-object-p` / `inline-object-metrics` / `draw-inline-object` /
  `inline-object-presentation-type` / `insert-document-object` 都在
  `hyperlink-render.lisp`；颜色走主题 `link` face，缺 face 时回退蓝色下划线。
- 聊天：Markdown 行内链接由 `:link` inline resolver 解析成 `hyperlink-object`；
  没有 resolver 时聊天回落到 text-run + `:link`，不报错。
- `make-load-form` 写 `eikonal.hyperlink:hyperlink`（`make-hyperlink` 的短别名），
  `.eikon` roundtrip 与 `requires` 都由页面 codec 从同一 provider 推导。

## 6. 边界

- `hyperlink` 只表示 URI 目标；cross-reference 的 identity/编号/题注在
  `eikonal.eikon`（[eikon-mode.md](eikon-mode.md) §12），不在本包。
- xref（源码符号定义/引用导航）是另一条线，`M-.` 不走 `open-link`。
- 不做任意 Lisp 对象链接基座；`document-object-link-target` 仍是协议，
  具体类由 core 的 hyperlink 与各包特化。
- `open-link` 名字保留为 follow 协议动词（HX1.4 决定不改名 `follow`）。

## 7. 测试

- 原 `dev/audits/check-hyperlink.lisp`（手动审计，已随 2026-11-23 审计收缩退役）：
  对象/序列化/节点/度量/绘制、查询与 follow 目标、每窗状态、open/nav、
  Markdown resolver、旧页面占位与新页面往返；53 项。
- 当时的 check 结构段断言 hyperlink 是 core、旧 `EIKONAL.LINK` 不存在。
- `eikonal.eikon make test` 覆盖 cross-reference 的索引/渲染/导出。
