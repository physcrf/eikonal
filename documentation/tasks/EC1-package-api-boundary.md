# EC1：包 API 边界收口（`::` 清零 + 依赖收口 + API v12）

> 状态：**planned / 待办**；2026-11-02。
> 范围：`code/api/`、`code/package/manifest.lisp`、九个同级包的调用点与 `.asd`、
> `dev/audits/`。
> 依赖：无。**独占 API 版本号 12**（ED1/AM1 若需要新导出，并入这一版，不各自升）。
> 上位缺口：[status.md §3.3](../status.md)「少数包直接引用 `eikonal.editor.base::`」、
> [platform-roadmap.md](../platform-roadmap.md) 的 L3 行（:34）。
> 结果：见 §9（待填）。

---

## 0. 一句话

让 `eikonal.api` 真的成为九个同级包唯一的契约面：生产代码、测试与 `.asd` 里对
`eikonal.editor.base::` / `eikonal.base::` 的引用清零，缺的窗口/缓冲区原语补进 API，
版本 11 → 12，并用一条审计把「下一次泄漏」挡在门禁上。

## 1. 现状与问题

### 1.1 盘点（2026-11-02，排除 `dist/` 发布快照）

- **37 处引用 / 10 个文件 / 6 个包 / 23 个符号。**
- 生产代码只有 **1 个文件 6 处**：`eikonal.pdf/commands.lisp`（PDF 窗格的打开、切换、存盘、关闭）。
- 其余 **31 处在测试**：包自己的审计拿核心内部符号搭 frame、按名字执行 `com-*`、读内部变量。
- 另有 **4 个包的 `.asd` 直接 `:depends-on "eikonal.base"`**（link / eikon / ebib / latex）：
  清单写着「只依赖 `eikonal.api`」，asd 却挂了内部系统。这是依赖级的泄漏，比 `::` 更硬。
- 23 个符号的可见性分四档：**3 个**已在 `eikonal.api`（`open-path`、
  `command-line-names-of-table`、`global-table`，纯粹是调用点写错包名）；**2 个**在
  `eikonal.base` 已导出但 api 未转发（`run-hook-for-buffer`、`+document-file-type+`）；
  **1 个**是 frame 类名（`eikonal`，已导出但不该给包用）；**17 个**是纯内部符号。

| 包 | `::` 处数 | 位置 | asd 依赖 `eikonal.base` |
| --- | --- | --- | --- |
| pdf | 6 | 生产（`commands.lisp`） | – |
| eikon | 17 | 测试 ×2 | ✔ |
| smex | 7 | 测试 ×2 | – |
| markdown | 5 | 测试 ×3 | – |
| link | 1 | 测试 | ✔ |
| ebib | 1 | 测试 | ✔ |
| latex | 0 | – | ✔ |
| math / image | 0 | – | – |

符号频次（前 7 个占 21/37）：`editor-window` 6、`eikonal`（frame 类名）5、
`save-buffer` 2、`open-path` 2、`frame-main-surface-pane` 2、
`command-line-names-of-table` 2、`run-hook-for-buffer` 2；其余 16 个各 1 次。

### 1.2 为什么现在能跑，以及代价

`::` 读符号只要求那个包在镜像里存在，不要求在 asd 里声明依赖。核心永远先加载，所以读得
出来。代价三条：

1. **清单与代码不一致**：`:API-VERSION` 挡的是「包要求比核心新」，挡不住「包摸内部」。
2. **编译顺序脆弱**：core 一旦拆系统或改包名，九个包会以「read 期找不到包」的方式碎掉，
   报错点离真正的原因很远。
3. **不可审计**：今天没有任何门禁说「包不许碰内部」，所以这 37 处能一直躺着——
   它们是从 status.md 一句「仍有少数包直接引用」里翻出来的，不是被门禁挡下来的。

### 1.3 为什么不是「把 23 个符号都导出」

多数泄漏不是「少一个导出」，而是「包在扮演用户」：测试要 frame，就得知道 frame 类名；
要存盘，就得知道内部命令符号。正确修法是补**面向对象的入口**（frame / 窗口 / 缓冲区），
而不是把 `com-*` 和内部变量也变成契约。§2 按这个标准分三类。

## 2. 设计

### 2.1 三类处置

| 类 | 符号 | 处置 |
| --- | --- | --- |
| A. 已导出，只是写错包名 | `open-path`、`command-line-names-of-table`、`global-table`（已在 `eikonal.api`）；`run-hook-for-buffer`、`+document-file-type+`（在 `eikonal.base` 已导出，api 未转发） | 前三个改 `eikonal.api:`；后两个补进 api 的导入+导出（v12） |
| B. 缺的公共原语 | `editor-window`、`show-buffer`、`close-buffer`、`save-buffer`、`unique-buffer-name`、`split-window-in-frame`、`frame-editor-visible-p`、`set-editor-visible`、`frame-main-surface-pane`、`frame-main-surface-extra-panes`、`return-main-document-surface`、`open-main-document-surface` | 进 `eikonal.api`（v12），保留原名 |
| C. 不该外露的实现细节 | `eikonal`（frame 类名，虽在 editor.base 已导出）、`com-document-editor-save`、`com-chat-transcript-set-mark`、`*extended-command-history*`、`tree-document-session-read-only-p`、`decorations`（原始槽访问器） | 不导出；改调用方式（见下表） |

C 类的替代入口：

| 现在 | 改成 |
| --- | --- |
| `(make-application-frame 'eikonal.editor.base::eikonal)` | `eikonal.api:make-editor-frame`（新，薄封装 `make-application-frame`） |
| 把 `'eikonal.editor.base::com-document-editor-save` 当命令执行 | 走用户命令名（`"Save Buffer"`）的 `execute-frame-command`，或 `platform-command` 的公共入口 |
| `'eikonal.editor.base::com-chat-transcript-set-mark` | 同上，用聊天命令名 |
| `eikonal.editor.base::*extended-command-history*` | `eikonal.api:extended-command-history`（返回副本，不暴露内部列表） |
| `tree-document-session-read-only-p` 判只读 | `eikonal.api:document-read-only-p` / `tree-document-read-only-p`（已导出；注意前者吃对象、后者吃 session，调用点要按语义选） |
| `eikonal.base::decorations`（原始槽） | `eikonal.api:buffer-decorations`（已导出，语义相同） |

> 裁决点（实现时定，写进 §9）：`make-editor-frame` 要不要带 `:width`/`:height`；
> 测试里「等窗口出现」的轮询要不要抽成 `eikonal.api:wait-for-editor-window`。

### 2.2 API 版本

- `code/package/manifest.lisp:15` `+runtime-api-version+` 11 → 12。
- 九个包清单 `:api-version` 11 → 12（`<包>/eikonal-package.sexp` 的 `:api-version` 行）。
- `check-package-runtime` 里硬编码的 11 同步（`:46`、`:69`、`:435`）。
- `api-stability.md` 加 v12 段：新增的一组是「窗口 / 缓冲区原语」，归**稳定面**——
  包对它们的需求已经真实存在（pdf 生产代码就靠它），不是实验接口。

### 2.3 门禁：`check-package-api-boundary`

新增 `dev/audits/check-package-api-boundary.lisp`，不加载 GUI：

1. 扫六个包源码根（排除 `dist/`，`tests/` 分开统计）与 `.asd`，断言
   `eikonal.editor.base::` / `eikonal.base::` 出现 **0** 次。
2. 断言九个包的 `.asd` `:depends-on` 里没有 `eikonal.base` / `eikonal.editor.base`
   （`eikonal.clim`、`eikonal.rich-text` 按需保留）。
3. 断言 B 类符号都在 `eikonal.api` 的外部符号里，且都有定义（复用
   `check-package-runtime` 的判据，不另写一套）。
4. **测试目录也 fail，不降级成 warning**：测试是包作者的示例代码，示例里出现 `::`
   就会教坏下一个包。

## 3. 工作包（待办）

### EC0 审计先落（0.5 天）

- [ ] `check-package-api-boundary.lisp`，带 `*allowed-legacy*` 白名单（37 处基线，只许减）。
- [ ] 注册进 `dev/check-all.sh`（`run_audit package-api-boundary ...`）与
      `dev/audits/README.md` 的索引行。
- [ ] 先让审计红着列出 37 处，作为 EC1/EC2 的对表依据。

### EC1 导出面（0.5 天）

- [ ] `code/api/packages.lisp`：`eikonal.base` / `eikonal.editor.base` 的 `:import-from`
      补 B 类符号，并加进 `(:export ...)`。
- [ ] 新增 `make-editor-frame`、`extended-command-history`。
- [ ] `+runtime-api-version+` → 12。

### EC2 调用点迁移（1 天）

- [ ] `eikonal.pdf/commands.lisp` 6 处 → api（`:136`、`:160`、`:161`、`:167`、`:267`、`:341`）。
- [ ] eikon / smex / markdown / link / ebib 的 31 处 → api 或 §2.1 C 类替代入口。
- [ ] 四个包的 `.asd` 摘掉 `eikonal.base`；若发现 session/document 符号确实不在 api 里，
      **补进 v12**，而不是把依赖加回去。
- [ ] `dist/` 不动（发布快照）。

### EC3 文档与版本（0.5 天）

- [ ] `api-stability.md`：v12 段 + 「窗口/缓冲区原语属稳定面」的理由。
- [ ] `status.md` §3.3：`::` 缺口改「已收口」；autoload/索引缺口标注「不在本次」。
- [ ] `COMPATIBILITY.md` 与各包 README 里写 API 版本的字样同步。
- [ ] `dev/audits/README.md` 索引行。

### EC4（可选，低优先，0.5 天）归档索引增量

先按低优先：当前归档只有 9 个包，`package-refresh-contents` 全量重扫是毫秒级，收益要在
包数上到几十之后才成立。**触发条件**：`~/.eikonal.d/archives/` 里的包数 ≥ 20，或刷新
耗时 > 50ms（先加计时）。

- [ ] `package-refresh-contents` 按目录 `(mtime, 子目录数)` 命中缓存，复用旧描述符。
- [ ] `EIKONAL_PACKAGE_INDEX_CACHE=0` 可关闭（审计/调试）。
- [ ] 索引与清单漂移写 warning（现在以清单为准，静默）。

## 4. 验收判据

1. 九个包（排除 `dist/`）里 `eikonal.editor.base::` / `eikonal.base::` = **0**。
2. `check-package-api-boundary` 全绿，白名单条目清零（机制保留）。
3. 九个包 `.asd` 里 `eikonal.base` / `eikonal.editor.base` 依赖 = 0。
4. `runtime-api-version` = 12；九包清单 `:api-version 12`；
   `check-package-runtime` 的 v12 断言绿；`eikonal.api` 外部符号都有定义。
5. PDF 链路不再需要 `::`：打开/切换/存盘/关闭窗格的审计全绿。
6. 测试都用 api 造 frame、按命令名执行：`check-eikon-surface`、`check-smex-*`、
   `check-markdown-*`、`check-link-*`、`check-ebib-ui` 全绿。
7. `make check` / `make audit` / `make packages` 全绿；`make workspace` 不变红。
8. 故意加回一处 `::` 时新审计变红（证明它真挡得住）。

## 5. 风险

| 风险 | 处置 |
| --- | --- |
| API 继续膨胀（439 → 460+） | 只加窗口/缓冲区一组；C 类一律不导出；归属写进 `api-stability.md` |
| 测试改名后掩盖真实依赖 | 先把 37 处列成基线再改；改完白名单清零，不靠人工记 |
| 摘掉 `eikonal.base` 后编译失败 | 先跑 `make packages`；缺的符号补进 api，不加回依赖 |
| 与 ED1/AM1 撞 API 版本 | 本任务独占 12，其他任务需要就并入 12 |
| `make-editor-frame` 与真实初始化顺序不一致 | 只薄封装 `make-application-frame`，不复制初始化逻辑，用现有测试对照 |

## 6. 与其他任务的关系

- **ED1 `editor-edit`**：改 `code/chat` + `code/gui/clim-esa/editor-tools` + 工具表，
  与本文件不重叠；若需要新导出，并入 v12。
- **AM1 动作空间**：改 harness 与聊天 backend，与本文件不重叠；它依赖的工具表在 ED1 之后定稿。
- 顺序：EC0 可立即开始；EC1 之后 EC2 可以按包并行。

## 7. 不做

1. **运行时 autoload 生成**——它要改加载模型：命令与键绑定在包代码加载前就可见，
   `:commands` / `:modes` 清单语义、`package-load` 触发点、卸载清理全都要重设计。
   收益是启动与首屏，但当前 9 个包全量加载不是瓶颈。**另立提案**；触发条件：
   启动到可交互 > 2s，或包数 ≥ 20。
2. **HTTP 归档 / 签名 / tar 包**：`package-system.md` §14 已在范围外。
3. **API 冻结与弃用周期**：`architecture.md` §1.4 明确不为第三方兼容性付费；本任务只要
   「边界干净」，不要「兼容承诺」。
4. **不把 `com-*` 导成 API**：内部命令符号不是契约，需要时走命令名入口。

## 8. 锚点

| 东西 | 位置 |
| --- | --- |
| API 版本常量 | `../../code/package/manifest.lisp:15` |
| 版本硬编码 | `../../dev/audits/check-package-runtime.lisp:46`、`:69`、`:435` |
| API 导出表 | `../../code/api/packages.lisp:484`（`:export`） |
| `eikonal.base` 导入 | `../../code/api/packages.lisp:18` |
| `eikonal.editor.base` 导入 | `../../code/api/packages.lisp:304`、`:418` |
| PDF 的 6 处 | `../../../eikonal.pdf/commands.lisp:136,160,161,167,267,341` |
| eikon 测试造 frame | `../../../eikonal.eikon/tests/check-eikon-surface.lisp:53,166` |
| 归档索引读 / 刷新 | `../../code/package/archive.lisp:128`、`:179` |
| 审计注册 | `../../dev/check-all.sh:251`、`../../dev/audits/README.md:108` |

## 9. 结果

（待填：改了哪些文件、跑过哪些命令、`grep` 计数与审计项数、遗留。）
