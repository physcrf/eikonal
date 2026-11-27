# HX1 · hyperlink 命名/归位与 cross-reference 改名

> 状态：**design**（2026-11-27 规划，未开工）。
> 目标：把 `eikonal.link` 正名为 `eikonal.hyperlink` 并并入 core 的构建/所有权，
> 把 `document-reference` 正名为 `cross-reference`；保留 `.eikon` v1 页面和旧
> Lisp 入口的兼容层。
> 非目标：不造“任意 Lisp 对象链接”基座；不合并 xref；不改 reference 的
> identity/编号/citation 语义；不升 `.eikon` 页面版本（除非 §6 的兼容方案被否决）。

## 0. 一句话

三层名字各归其位：**hyperlink = URL/URI 超链接**，**cross-reference = 文档对象
交叉引用**，**xref = 源码符号交叉引用**。HX1 只动前两者的名字与归属，不动它们的
目标模型。

## 1. 现状与判断（2026-11-27）

- `eikonal.link` 实际处理 URL、`#anchor`、`file.eikon#anchor`、`eikonal-block:`
  与 kill-ring 来源；不是“链接任意 Lisp 对象”。它有自己的 package manifest
  （0.8.0 / API 13）、四个源文件、五个测试脚本和独立仓库。
- `eikonal.link.asd` 声明了 `eikonal.chat` / `eikonal.package`，但源码没有直接
  使用；这是历史遗留，合并前先清掉。
- `document-reference` 是真正的交叉引用对象：目标 identity + 最近 label，
  编号/题注/文献由 `eikonal.eikon` 的引用索引派生。它属于 `eikonal.eikon`，
  只依赖 core 的 identity / document-numbering 协议，**不依赖** `eikonal.link`。
- core 已有 `open-link` / `document-object-link-target` 的跟随协议；目前
  `link-object` 走 `api:open-link`，`document-reference` 在
  `eikon-open-at-point` 里单独分派，这是 HX1 要顺手收掉的缝。

## 2. 目标命名与分层

目标分层：

```text
core follow/open-link
  ├── eikonal.hyperlink: hyperlink-object   ; URL/URI 超链接
  └── eikonal.eikon: cross-reference        ; 文档对象 identity + 编号/题注
        （xref 仍是源码符号导航，不在这条链上）
```

命名表：

| 旧 | 新（canonical） | 说明 |
| :--- | :--- | :--- |
| `eikonal.link` 包/系统 | `eikonal.hyperlink` | 包名、系统名都改；旧名保留兼容包 |
| `link-object` | `hyperlink-object` | 数据类；旧类作为兼容基类保留 |
| `make-link` | `make-hyperlink` | Lisp 构造器；旧名转发 |
| `link-object-label/url/title` | `hyperlink-label/url/title` | 新读取器；旧名转发 |
| `make-link` 页面操作符 | `make-hyperlink` | `.eikon` v1 继续识别旧名 |
| `link-target` / `link-at-*` / `links-in-document` | `hyperlink-target` / `hyperlink-at-*` / `hyperlinks-in-document` | 查询函数；旧名保留一层 |
| `link-*` 命令/键 | `hyperlink-*` 命令 | `M-n`/`M-p` 键不变；旧命令名保留别名 |
| `document-reference` | `cross-reference` | CLOS 类；旧类作为兼容基类 |
| `make-reference` | `make-cross-reference` | 构造器；旧名转发 |
| `(reference "label")` 页面操作符 | `(cross-reference "label")` | v1 继续识别 `reference` |
| `eikon-insert-reference` | `eikon-insert-cross-reference` | 用户命令；旧命令名保留别名 |

命名规则：**类/包/构造器可以正名；页面语法和用户命令先加 alias，不硬切**。

## 3. 关键决策（建议值）

### D1 · “并入 core”的形态

建议分两步，避免依赖环：

1. **HX1.1**：把 `eikonal.link` 的源码移入 `eikonal` checkout，包/系统改名为
   `eikonal.hyperlink`，保留 `eikonal.link` 兼容包；它仍是 core 侧的可选运行时
   系统（不再有独立 `eikonal-package.sexp`，不计入九包）。
2. **HX1.4（可选）**：如果确认“编辑器默认就要有 hyperlink”，再把数据层
   （`hyperlink-object`、`make-load-form`、kind 登记）下沉到 `eikonal.document`，
   把 CLIM 渲染/插入下沉到 `eikonal.editor` GUI 层；这会拆掉“link 依赖 editor”
   的旧关系，作为独立提交评估。

不建议直接把整个 `eikonal.link` 塞进 `eikonal.eikon`：eikon 是 `.eikon` 模式，
hyperlink 是通用 URI 对象；两者合流会把聊天/帮助的链接能力绑到页面模式上。

### D2 · 兼容类策略

CLOS 没有真正的类别名，建议：

- `link-object` 保留为**基类**，`hyperlink-object` 作为它的子类；`make-hyperlink`
  返回子类对象。这样旧的 `typep x 'link-object`、旧的 `link-object-*` 方法继续
  对新对象成立。
- `link-object` / `hyperlink-object` 两个类都定义在新包 `eikonal.hyperlink`；
  旧 `eikonal.link` 包只 `:import-from` 并 re-export 这两个符号及旧访问器，
  **不复制类定义**，避免两套 CLOS 类。
- `document-reference` 保留为**基类**，`cross-reference` 作为子类；
  `make-cross-reference` 返回子类对象，旧 `typep` 仍为真；两者都在
  `eikonal.eikon`，不需要跨包 re-export。
- 新代码只写新名字；旧名字标 `deprecated` 注释，至少保留一个发布周期。

### D3 · 页面/序列化兼容

`.eikon` v1 里已有：

```lisp
;;; eikonal-requires: eikonal.link
(eikonal.link:make-link "Example" "https://example.com")
(eikonal.eikon:reference "eq/one")
```

建议：

- `eikonal.link` 仍是可加载的兼容包，导出旧构造器/读取器并转发到
  `eikonal.hyperlink`；`eikonal-requires: eikonal.link` 继续有效。
- `make-load-form` 在 v1 兼容期继续写旧构造名（`eikonal.link:make-link` /
  `eikonal.eikon:reference`），避免旧编辑器打不开新文件；新名字作为显式 opt-in。
- 等页面格式 v2（或明确的迁移窗口）再把 canonical 写名切到
  `eikonal.hyperlink:make-hyperlink` / `eikonal.eikon:cross-reference`。
- 若决定切 canonical 写名，必须同时提供旧构造器的读端兼容，并加“旧页面读写往返”
  测试；页面版本是否升由 HX1.0 决定。

### D4 · 包/安装边界

- 从 `documentation/package-index.md` 的九包表移除 `link`；`eikonal.eikon` 的
  `:requires` 去掉 `link`。
- `eikonal.link` 兼容包留在 core 内，**不再单独安装**；`eikonal.hyperlink`
  随 core 构建，不占安装包名额。旧 `.eikon` 的 `eikonal-requires: eikonal.link`
  仍需要一个 ASDF 系统名 `eikonal.link`：保留一个只依赖 `eikonal.hyperlink` 的
  兼容 `.asd`（或 secondary system），不要再保留独立包清单。
- 更新 `eikonal-package.sexp`、lock 文件、`eikonal/dev/check-package-repos.sh`、
  `*help-xref-sibling-repos*`、`check-api-surface` 的包目录列表。
- 若发行版仍需“只装链接对象”的能力，保留 `eikonal.link` 兼容清单作为一版过渡，
  下一版删除。

### D5 · 统一 follow 协议

- 给 `cross-reference` 补 `api:open-link` 方法，内部转到
  `eikon-goto-reference-object`；`eikon-open-at-point` 不再单独 `typep` 分派。
- `link-view-state` 的历史从“URL 列表”泛化为“follow 目标列表”（至少能存
  `(:hyperlink url)` / `(:cross-reference label)`），让 `M-n`/`M-p`、后退/前进
  对两类对象一致；这一步可拆到 HX1.5，不阻塞改名。
- `document-object-link-target` 仍只给 URL/URI 型目标；交叉引用不返回 URL。

### D6 · 不改的东西

- `document-numbering`、identity 共享、引用索引、citation provider、导出投影的
  语义都不变；只改符号名/包名/归属。
- 不做“任意 Lisp 对象链接”基座；那是另一个任务（object-link），需独立 resolver
  和持久化 handle 设计。
- 不合并 xref。

## 4. 分片

### HX1.0 · 基线与决策（0.5–1 天）

- 盘点 `eikonal.link` 的公开符号、页面构造名、命令、键、测试、清单、xref 列表。
- 确认 D1–D4 的兼容窗口；跑一遍现有 quick/full、`make packages`、link 测试作为基线。
- 产出：迁移清单 + 旧符号→新符号表（本文 §2/§3 落地版）。

### HX1.1 · link → hyperlink（不换仓）

- `eikonal.link` 源码加 `eikonal.hyperlink` 包/系统；旧包保留兼容导出。
- 类/构造器/读取器按 D2 加子类与转发。
- 页面 `make-link` 继续可用；新增 `make-hyperlink` 操作符；测试旧/新页面往返。
- link 的五个测试脚本改名为 hyperlink，旧脚本保留或改为兼容冒烟。

### HX1.2 · 移入 core 构建

- 源码移入 `eikonal/code/hyperlink/`（目录名小写、连字符；系统名
  `eikonal.hyperlink`）。
- 去掉独立 `eikonal.link` 仓库/清单/install 条目；兼容包随 core 构建。
- 更新 eikon `:requires`、package-index、status、docs、run.sh/auto-load、
  `*help-xref-sibling-repos*`、`check-api-surface`/`check-structure` 的目录表。
- 验收：旧 `.eikon` 页面（`eikonal.link:make-link` + `eikonal-requires:
  eikonal.link`）加载、编辑、保存不变成 placeholder。

### HX1.3 · document-reference → cross-reference

- `document-reference` 保留基类，新增 `cross-reference` 子类；`make-reference`
  转发到 `make-cross-reference`；页面 `reference` 保留，新增 `cross-reference`。
- 更新 `index.lisp`/`reference.lisp`/`commands.lisp`/`export-latex.lisp` 内部
  `typep` 到新类；`document-reference` 仍兼容。
- 命令 `eikon-insert-reference` → `eikon-insert-cross-reference`（旧名 alias），
  `C-c C-x` 不变。
- 测试：旧引用页面往返；`typep` 旧/新类；`describe`/report/goto/who-references。

### HX1.4（可选）· 真并入 editor 默认加载

- 按 D1 第二步拆数据/渲染，消除 `hyperlink -> editor` 依赖；评估启动时间与
  `eikonal.document` 的 CLIM-free 约束。
- 只有确认“默认所有会话都要 link 对象”时才做；否则停在 HX1.2 的 core-shipped
  可选系统。

### HX1.5 · follow 统一

- `cross-reference` 的 `open-link` 方法；`eikon-open-at-point` 简化。
- link 历史泛化；`M-n`/`M-p`、后退/前进覆盖 cross-reference。
- 审计：点击/键盘打开两类对象、历史栈、悬空/未加载。

### HX1.6 · 收尾

- 删除旧 `eikonal.link` 仓库（或标记 archived，保留只读 tag）。
- 文档：status/eikon-mode/help-system/link-system（改名/重定向）/package-index/
  archive index/CHANGELOG。
- 全量 quick/full、eikon 9 脚本、hyperlink 测试、math/ebib、`make docs`。

## 5. 兼容矩阵

| 旧入口 | 新入口 | 兼容策略 |
| :--- | :--- | :--- |
| `eikonal.link` 包/系统 | `eikonal.hyperlink` | 旧包转发；`eikonal-requires` 旧值可加载 |
| `eikonal.link:make-link` | `eikonal.hyperlink:make-hyperlink` | 旧函数保留，返回 hyperlink 对象 |
| `link-object` 类 | `hyperlink-object` | 旧类为基类；旧 `typep` 仍真 |
| `(eikonal.link:make-link ...)` 页面 | `(eikonal.hyperlink:make-hyperlink ...)` | v1 旧名继续读；写名由 D3 决定 |
| `document-reference` 类 | `cross-reference` | 旧类为基类；旧 `typep` 仍真 |
| `make-reference` | `make-cross-reference` | 旧函数转发 |
| `(reference "x")` 页面 | `(cross-reference "x")` | v1 旧名继续读；写名由 D3 决定 |
| `eikon-insert-reference` | `eikon-insert-cross-reference` | 旧命令 alias；`C-c C-x` 不变 |
| `link-*` 命令 | `hyperlink-*` | 旧命令 alias；`M-n`/`M-p` 不变 |

## 6. 出口判据

1. 旧 `.eikon` 页面（`eikonal.link:make-link`、`eikonal.eikon:reference`）能打开、
   编辑、保存；不出现 placeholder，不丢对象。
2. 新入口（`eikonal.hyperlink:make-hyperlink`、`cross-reference`）可用；旧/新
   `typep` 兼容按 D2 成立。
3. `eikonal.link` 不再出现在九包安装表；`eikonal.eikon` 的 `:requires` 不再有
   link；`eikonal.hyperlink` 随 core 构建。
4. `C-c C-o` 对 hyperlink 与 cross-reference 走同一 follow 协议（HX1.5）。
5. 现有测试全绿：quick/full、eikon 9 脚本、ebib 65+40+23、math 665、link/
   hyperlink 全部脚本、`make docs`。
6. 文档没有“link 是任意 Lisp 对象链接”“reference 依赖 link”这类残留说法；
   `status.md`/`package-index.md`/`eikon-mode.md`/`link-system.md` 同步。

## 7. 风险

- **CLOS 类改名**：旧 `typep`/方法特化可能静默漏掉；用“旧基类 + 新子类”并加
  `typep` 回归测试，不要只改符号。
- **页面兼容**：旧 `.eikon` 是用户数据；写名硬切会让旧编辑器打不开新文件。
  优先保留旧写名，或同时提供旧读端兼容。
- **依赖环**：`hyperlink` 的 CLIM 渲染依赖 editor；直接下沉 `eikonal.document`
  会引入 CLIM 依赖。D1 的分步/拆分是硬约束。
- **包系统**：清单/锁/安装/`check-package-*`/xref 同级目录表都认目录和清单；
  移仓不是 `mv` 一件事。
- **命名扩散**：`reference` 一词在 Lisp 里也指对象引用；只在文档对象语境用
  cross-reference，索引条目/结构体不必全部改名，避免无收益的大 diff。

## 8. 待定问题（开工前确认）

1. “并入 core”是停在 **HX1.2 core-shipped 可选系统**，还是做到 **HX1.4 editor
   默认加载**？
2. `.eikon` v1 的写名是否保持旧构造器（推荐：保持，v2 再切）？
3. `eikonal.link` 兼容包保留一个发布周期，还是直接硬切（推荐：保留）？
4. `document-reference-index` / `reference-entry-*` 等“reference”内部名是否跟着
   改？建议只改对象类/页面/命令，索引 API 先保留。
5. 用户命令是否保留旧名别名（推荐：保留），还是只留新名并写迁移表？

## 9. 相关

- [../link-system.md](../link-system.md)：link 的现行设计与边界
- [../eikon-mode.md](../eikon-mode.md) §12：交叉引用现行契约
- [../../eikonal.eikon/README.md](../../../eikonal.eikon/README.md)
- [../package-index.md](../package-index.md)：九包表
- [../status.md](../status.md)：能力事实
- [../archive/2026-11-XR1-review-fixes.md](../archive/2026-11-XR1-review-fixes.md)
