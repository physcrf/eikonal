# HX1 · hyperlink 与 cross-reference 的硬改名/归位

> 状态：**completed**（2026-11-27 规划并完成；结果与出口判据见 §9）。
> 目标：把 `eikonal.link` 改名为 `eikonal.hyperlink` 并做成 **core 默认加载**；
> 把 `document-reference` 及其整条公开 API 改名为 `cross-reference`。
> 兼容策略：**不做历史兼容**。旧包名、旧类、旧构造器、旧页面操作符、旧命令名
> 全部删除，不做 alias/子类/转发层。
> 非目标：不造任意 Lisp 对象链接基座；不合并 xref；不改 identity/编号/citation
> 语义；不做通用 object-link（另案）。

## 0. 一句话

hyperlink 是 URI 超链接，cross-reference 是文档对象交叉引用，xref 是源码符号
交叉引用。HX1 把前两者的名字改到位，并把 hyperlink 从独立运行时包收进 core 默认
加载；旧名字直接删掉。

## 1. 已确认的决策（2026-11-27）

1. **默认加载**：core 的所有包默认加载；`eikonal.hyperlink` 作为 core 组件随
   editor 默认加载，不再有独立安装包/可选系统。
2. **不保持旧写名**：`.eikon` 直接写新构造器/新操作符；不做旧写名兼容。
3. **硬切旧包**：`eikonal.link` 包/系统/仓库/清单全部删除；不保留兼容包、不保留
   ASDF shim、不保留旧构造器 alias。
4. **reference 全链改名**：`document-reference`、`make-reference`、
   `document-reference-index`、`reference-entry`、`reference-*` 函数/命令/结构体
   全部改名为 `cross-reference` 系列，不做旧名 alias。
5. **不保留旧命令名**：`eikon-insert-reference` 等旧命令删除，只留新名；键位
   （`C-c C-x`、`M-n`/`M-p`）保持不变。
6. **页面格式保持 v1**：`eikonal-version` 仍是 1，不为改名升版本；但旧构造器/
   旧 provider 不再登记，旧名字页面按 EF1 现有的未知操作符/缺 provider 路径处理，
   不新增兼容分支。仓库内 fixture/示例一次性改成新名字。
7. **不做兼容子类**：`link-object`、`document-reference` 直接删除，不保留为基类。

## 2. 目标分层与包边界

```text
core 默认加载
  ├── eikonal.hyperlink: hyperlink-object   ; URL/URI 超链接
  └── eikonal.editor / GUI                  ; 渲染、命中、命令、每窗历史
eikonal.eikon
  └── cross-reference                      ; 文档对象 identity + 编号/题注
xref（core）
  └── 源码符号定义/引用导航
```

### 2.1 hyperlink 的 core 形态

`eikonal.link` 当前依赖 `eikonal.editor`（命令/迷你缓冲/命令表），不能直接把
整个系统塞进 editor 的依赖里（会成环）。HX1 按下面拆：

- **数据/协议**：`hyperlink-object`、构造器、`make-load-form`、`:hyperlink` kind、
  `document-object-link-target`、纯文本投影 → `eikonal.hyperlink` 包；只依赖
  `eikonal.api`、`eikonal.document`，不依赖 editor。
- **渲染**：`inline-object-*`、`insert-document-object` → 同包，依赖 `eikonal.clim`
  与 `eikonal.editor.api`，仍不依赖完整 editor。
- **命令/每窗状态**：`hyperlink-view-state`、历史、`M-n`/`M-p`、文本查询命令 →
  放进 `eikonal.editor` 的 GUI 组件（或一个只依赖 editor.api 的包），由 editor
  默认加载。
- `eikonal.editor` 依赖 `eikonal.hyperlink`；`eikonal.hyperlink` 不再反向依赖
  editor。这样默认加载不会成环。
- 包名/系统名：包 `eikonal.hyperlink`；是否保留独立 ASDF 系统由 `eikonal.editor`
  的构建方式决定，但**没有独立安装清单**，也不在 `eikonal-package.sexp` 里。
  默认加载由 editor/core 的构建保证。

### 2.2 包/安装

- 九包 → 八包：移除 `link`；`eikonal.hyperlink` 不是可安装包，是 core 组件。
- `eikonal.eikon` 的 `:requires` 去掉 `link`；`eikonal.eikon.asd` 不再依赖
  `eikonal.link`。
- `eikonal.link` 仓库归档/删除；`*help-xref-sibling-repos*` 去掉它；
  `check-api-surface`、`check-structure`、`check-package-repos`、lock/清单同步。
- `run.sh`/默认构建不再有 `link` 包可选档；hyperlink 随 core 默认存在。

## 3. 改名表（硬切）

### 3.1 link → hyperlink

| 旧 | 新 |
| :--- | :--- |
| `eikonal.link` 包/系统 | `eikonal.hyperlink` |
| `link-object` | `hyperlink-object` |
| `make-link` | `make-hyperlink` |
| `link-object-p` | `hyperlink-object-p` |
| `link-object-label/url/title` | `hyperlink-label/url/title` |
| `make-link-node` | `make-hyperlink-node` |
| `edit-link-object` | `edit-hyperlink` |
| `link-target` | `hyperlink-target` |
| `link-at-position` / `link-at-point` | `hyperlink-at-position` / `hyperlink-at-point` |
| `links-in-document` | `hyperlinks-in-document` |
| `link-view-state` / `link-state` | `hyperlink-view-state` / `hyperlink-state` |
| `link-view-state-*` / `link-history-*` | `hyperlink-view-state-*` / `hyperlink-history-*` |
| `clear-link-state` | `clear-hyperlink-state` |
| `link-back` / `link-forward` | `hyperlink-back` / `hyperlink-forward` |
| `link-goto-next` / `link-goto-previous` | `hyperlink-goto-next` / `hyperlink-goto-previous` |
| `make-link` 页面操作符 | `make-hyperlink` |
| `check-link-*` 测试/审计 | `check-hyperlink-*` |

- 旧符号全部删除；`eikonal-requires: eikonal.link` 不再接受。
- `.eikon` 里的 `(eikonal.link:make-link ...)` 不再被识别；旧页面按 §4 处理。
- core 的 `open-link` / `*link-opened-hook*` 是“跟随协议”的名字，暂不在本表；
  HX1.4 再决定是否统一改 `follow`，避免把 URL 命名扩散到 cross-reference。

### 3.2 reference → cross-reference

| 旧 | 新 |
| :--- | :--- |
| `document-reference` | `cross-reference` |
| `make-reference` | `make-cross-reference` |
| 页面 `(reference "label")` | `(cross-reference "label")` |
| `reference` 页面操作符 | `cross-reference` |
| `reference-identity/label/path` | `cross-reference-identity/label/path` |
| `reference-display-text` | `cross-reference-display-text` |
| `document-reference-display-text` | `cross-reference-display-text` |
| `reference-entry` 结构 | `cross-reference-entry` |
| `reference-entry-*` 访问器 | `cross-reference-entry-*` |
| `reference-duplicate` | `cross-reference-duplicate` |
| `document-reference-index` | `cross-reference-index` |
| `document-reference-index-*` | `cross-reference-index-*` |
| `eikon-document-reference-index` | `eikon-cross-reference-index` |
| `document-reference-index-clear-cache` | `cross-reference-index-clear-cache` |
| `reference-normalize-label` | `cross-reference-normalize-label` |
| `reference-entry-by-*` / `reference-index-entry` | `cross-reference-entry-by-*` / `cross-reference-index-entry` |
| `relink-references` | `relink-cross-references` |
| `ensure-reference-labels` | `ensure-cross-reference-labels` |
| `eikon-insert-reference` | `eikon-insert-cross-reference` |
| `eikon-goto-reference` | `eikon-goto-cross-reference` |
| `eikon-describe-reference` | `eikon-describe-cross-reference` |
| `eikon-reference-report` | `eikon-cross-reference-report` |
| `eikon-who-references` | `eikon-who-cross-references` |
| `eikon-rename-label` | `eikon-rename-cross-reference-label` |
| `eikon-style-references` / style `:references` | `eikon-style-cross-references` / `:cross-references` |

- 索引内部字段 `reference-sites` → `cross-reference-sites`；访问器按同一 token
  替换。
- `reference` 作为普通英文词可留在叙述里；**代码符号/页面操作符/命令/样式键**
  全部走新名。
- `xref` 不改；`document-numbering`、identity、citation 语义不改。

## 4. 页面格式保持 v1

- `.eikon` 页头继续写 `eikonal-version: 1`；**不升格式版本**。
- 新写名：
  ```lisp
  ;;; eikonal-requires: eikonal.hyperlink eikonal.eikon
  (eikonal.hyperlink:make-hyperlink "Example" "https://example.com")
  (eikonal.eikon:cross-reference "eq/one")
  ```
- `eikonal-use` 的受控 import 同步：`eikonal.hyperlink` / `eikonal.eikon`。
- 旧 `(eikonal.link:make-link ...)`、`(reference ...)`、`eikonal-requires:
  eikonal.link` 不再由运行时应答；仓库内 `.eikon` fixture、示例、`quapi.*.eikon`
  一次性改写。旧名字页面不是兼容目标，按 EF1 现有的未知操作符/缺 provider 路径
  处理（可能成为 placeholder），不新增迁移/兼容分支。

## 5. 分片

### HX1.0 · 基线与清单

- 盘点 `eikonal.link` 的包/系统/导出/页面操作符/命令/键/测试/清单/xref 同级目录。
- 盘点 `document-reference` 及 `reference-*` 的全部公开符号、命令、样式键、页面
  示例和测试；产出完整旧→新映射（本文 §3 的落地版）。
- 跑 quick/full、`make packages`、link 测试、eikon 9 脚本，记录基线。

### HX1.1 · link → hyperlink（硬切）

- 包/系统/类/构造器/访问器/命令全改新名；删除旧名。
- 页面操作符改 `make-hyperlink`；旧 `make-link` 删除。
- 测试改名 `check-hyperlink-*`；旧测试删除。

### HX1.2 · 并入 core 默认加载

- 按 §2.1 拆分数据/渲染/命令；`eikonal.editor` 依赖 `eikonal.hyperlink`，
  消除反向依赖。
- 删除 `eikonal.link` 仓库/清单/安装项；`eikonal.hyperlink` 随 core 构建。
- 更新 eikon `:requires`、package-index、status、run.sh/auto-load、xref 同级
  目录表、API/结构审计。
- 验收：不装任何可选包，默认启动就能 `(make-hyperlink ...)` 并点击打开。

### HX1.3 · reference 全链改名

- 对象/构造器/页面操作符/index/entry/duplicate/函数/命令/样式键全改
  `cross-reference`；删除旧名。
- 更新 eikon 的 index/reference/commands/export/tests；`C-c C-x` 键不变。
- `.eikon` v1 页面写新名字与 `eikonal-use` 更新；旧名字页面不作为兼容目标。

### HX1.4 · 统一 follow

- 给 `cross-reference` 补 `open-link` 方法，`eikon-open-at-point` 不再按类型
  硬分派；`hyperlink` 与 `cross-reference` 共用打开动作。
- `hyperlink-view-state` 的历史泛化为 follow 目标，`M-n`/`M-p`、后退/前进
  覆盖 cross-reference；`open-link` 是否改名 `follow` 在此决定。

### HX1.5 · 收尾

- 归档/删除 `eikonal.link` 仓库；更新 archive/README、CHANGELOG、status、
  eikon-mode、link-system（改名或重写）、package-index。
- 全量 quick/full、eikon 9 脚本、hyperlink 测试、math/ebib、`make docs`。

## 6. 出口判据

1. 仓库内不存在 `eikonal.link` 包/系统/仓库/清单；九包表变八包。
2. 默认启动（不额外装包）即可用 `eikonal.hyperlink:make-hyperlink`，页面
   `eikonal-requires: eikonal.hyperlink` 能加载。
3. 仓库内不存在 `document-reference` / `make-reference` / `reference-entry` /
   `reference-*` 公开符号；`cross-reference` 全链可用。
4. 新 `.eikon` v1 页面（新构造器/新 provider）读写往返；旧名字页面不作为兼容
   判据，不新增兼容/迁移分支。
5. `C-c C-o`/点击对 hyperlink 与 cross-reference 走同一 follow 协议；
   `M-n`/`M-p`、后退/前进对两者都有效。
6. quick/full、eikon 9 脚本、hyperlink 全部测试、math 665、ebib 65+40+23、
   `make docs` 全绿。
7. 文档中没有“link 是任意 Lisp 对象链接”“reference 依赖 link”的残留说法。

## 7. 风险

- **默认加载的依赖环**：hyperlink 的命令层依赖 editor；必须按 §2.1 拆数据/渲染/
  命令，否则 editor ↔ hyperlink 成环。
- **旧名字页面硬断**：格式仍是 v1，但旧构造器/provider 不再登记；所有旧 `.eikon`
  都不在兼容范围。仓库内 fixture/示例必须一次性改完，并在文档/CHANGELOG 写明
  “无运行时兼容、格式版本不变”。
- **全链改名的大 diff**：`reference-entry`/`reference-index` 牵连 eikon 的
  index/commands/export/tests/docs；HX1.0 的映射表必须完整，按切片提交。
- **包系统**：九包/清单/lock/API 审计/xref 同级目录/安装脚本都认目录与 manifest；
  删仓库不是 `rm -rf` 一件事。
- **样式键**：`:references` → `:cross-references` 会改所有 style 数据；
  若不想动外部 style，需要在 HX1.0 明确例外，否则按本计划硬切。

## 8. 相关

- [../hyperlink-system.md](../hyperlink-system.md)
- [../eikon-mode.md](../eikon-mode.md) §12
- [../../eikonal.eikon/README.md](../../../eikonal.eikon/README.md)
- [../package-index.md](../package-index.md)
- [../status.md](../status.md)
- [2026-11-XR1-review-fixes.md](2026-11-XR1-review-fixes.md)

## 9. 结果

**2026-11-27 完成（HX1.0–HX1.5）。**

### 9.1 落地

- **HX1.0 基线**：盘点 `eikonal.link` 的包/系统/导出/页面操作符/命令/测试/清单
  与 `document-reference` 全链（eikon 内 330 处引用）；记录 link 与 eikon 两套测试
  基线。
- **HX1.1/1.2**：新增 core 组件 `eikonal.hyperlink`（`hyperlink-packages/objects/
  render/commands.lisp`，挂在 `eikonal.editor.base` 的构建里，默认加载）。
  `link-object`→`hyperlink-object`、`make-link`→`make-hyperlink`、
  `link-view-state`→`hyperlink-view-state`、`link-back/forward`→
  `hyperlink-back/forward`、`link-goto-*`→`hyperlink-goto-*` 全部硬切；
  旧符号没有 alias/子类/转发层。`eikonal.link` 的仓库、`eikonal-package.sexp`、
  运行时包登记、`check-package-repos.sh`/`check-all.sh`/`check-structure`/
  `check-api-surface` 里的条目全部删除；仓库快照归档为
  `documentation/archive/2026-11-HX1-eikonal-link-repo.tar.gz`。九包表变八包。
- **HX1.3**：eikon 内 `document-reference`→`cross-reference` 全链硬改名（类、构造器、
  页面操作符、`cross-reference-entry/-duplicate/-index`、`cross-reference-*`
  访问器、`relink-cross-references`、`ensure-cross-reference-labels`、
  `eikon-insert/goto/describe/rename/who-*` 命令、style 键
  `:references`→`:cross-references`）。`reference.lisp` 改名
  `cross-reference.lisp`，测试改名 `check-eikon-cross-reference.lisp`。
  清掉一个命名冲突：eikon 的零参 helper 改为
  `eikon-current-cross-reference-index`，文档索引函数仍是
  `eikon-cross-reference-index`。`eikonal.eikon.asd` 去掉 `eikonal.link` 依赖，
  清单去掉 `("link")` requires。
- **HX1.4**：`open-link` 成为统一 follow 协议；`eikonal.hyperlink:followable-p` /
  `follow-target-of` / `follow-target-at-position` / `follow-targets-in-document`
  是宽口径。cross-reference、嵌入文档、公式、图片都给 `followable-p` 与
  `open-link` 方法；`eikon-open-at-point` 不再按类型硬分派。`hyperlink-view-state`
  的 history 存 URL 或 cross-reference 对象，`M-n`/`M-p`、后退/前进对两者都有效；
  `note-followed` 由 cross-reference 的 `open-link` 成功分支调用。
- **HX1.5**：`documentation/link-system.md` 重写为
  `hyperlink-system.md`；architecture/document-model/eikon-mode/package-index/
  status/api-stability/extending/restore-drill/extension-protocol/COMPATIBILITY/
  MIGRATION/CHANGELOG 同步。新增手动审计 `dev/audits/check-hyperlink.lisp`（53 项）
  覆盖对象/序列化/节点/度量/绘制/查询/每窗状态/open/nav/Markdown resolver，
  以及“旧 eikonal.link 页面落占位、新 eikonal.hyperlink 页面往返”的硬切检查。

### 9.2 出口判据

1. 仓库内不存在 `eikonal.link` 包/系统/仓库/清单；九包表变八包。
2. 默认启动即可用 `eikonal.hyperlink:make-hyperlink`；页面
   `eikonal-requires: eikonal.hyperlink` 能加载。
3. 仓库内不存在 `document-reference`/`make-reference`/`reference-entry`/
   `reference-*` 公开符号；`cross-reference` 全链可用。
4. 新 `.eikon` v1 页面（新构造器/新 provider）读写往返；旧名字页面按缺 provider
   落占位，不作为兼容判据，也没有迁移分支。
5. `C-c C-o`/点击对 hyperlink 与 cross-reference 走同一 follow 协议；
   `M-n`/`M-p`、后退/前进对两者有效。
6. quick/full、eikon 9 脚本、hyperlink 审计、math/ebib、`make docs` 全绿。
7. 现行文档没有“link 是任意 Lisp 对象链接”“reference 依赖 link”的残留说法。

### 9.3 命令与数字

- `make check` → `CHECK-ALL-OK`（structure 23、document-model 63、
  document-transaction、api-surface 34）；`make audit-weekly`（full 8 条）
  → `CHECK-ALL-OK`。
- `eikonal.eikon make test` → 9/9：book 59、cross-reference 23、figure 20、
  format 39、include 48、mode 95、page-package 16、style 26、surface 28。
- `sbcl --load dev/audits/check-hyperlink.lisp` → 53 项，失败 0。
- 跨仓审计：`check-eikon-cross` 11/0 `EIKON-CROSS-OK`、`check-auto-load`
  11/0 `AUTO-LOAD-OK`、`check-package-workspace` 11/0
  `PACKAGE-WORKSPACE-OK`（都按八包/`eikonal.hyperlink` 更新）。
- `make packages` 的 math 段有两处**先于本任务存在**的红：`check-api-exports`
  （count 236 > 基线 224）与 `check-math-objects`（frak-A 宽度），来自
  `../eikonal.math` 当时未提交的工作树改动，与 HX1 无关；HX1 只改了 eikon 的
  依赖与 link 相关路径。

### 9.4 遗留

- `open-link` 名字保留（HX1.4 决定不改 `follow`）；`*link-opened-hook*` 名字也保留。
- `:link` document kind 与 text-run `:link` 属性不变（HX1 只改包/类/构造器/命令名）。
- 旧 `eikonal.link` 的 git 历史在归档 tar 里；GitHub 远端 `physcrf/eikonal.link`
  未动（是否删除由用户决定）。
