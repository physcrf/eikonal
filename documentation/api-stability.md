# eikonal.api 的共享 / 实验 / 内部三层（PB1 后）

> 状态：current；最后核对：2026-12-04。**分层/导出数字以生成物
> [api-counts.sexp](api-counts.sexp) 为准**（`make api-counts` 重新生成），
> 本文不再手抄。
> PB1（2026-11-24）：`eikonal.api` 从 380 收到 **80** 个协议/入口；GUI/命令/
> 窗口/eval 的导出搬到 `eikonal.editor.api`。
> 上一轮（2026-11-23）：新增 `SESSION-COMMAND-TABLE-OVERRIDE`、`DOCUMENT-RANGE-START`、
> `CLIPBOARD-PUSH-INLINE-OBJECT` / `CLIPBOARD-CURRENT-INLINE-OBJECTS` 进共享面，
> `DOCUMENT-EDITOR-COMMAND-TABLE` 进内部面。
> 权威表是 [code/api/surface.lisp](../code/api/surface.lisp)，检查是
> [dev/checks/check-api-surface.lisp](../dev/checks/check-api-surface.lisp)。
> 包作者入口仍是 [extending.md](extending.md)。
> 
> 2026-11-07：定位改为**个人工作室**（[architecture.md §1.0](architecture.md) /
> §1.4）。分层不再是对第三方的兼容承诺，而是「未来的自己」的共享面记录：
> `:stable` = 被两个以上同级包共用、`extending.md` 写到，或是零引用的定义/自省入口；
> 单包私有管道在 `:internal`，仍导出但不承诺。导出总数不变，收缩的是承诺。

## 0. 一句话

`eikonal.api` 只留不依赖 GUI 的协议与注册入口，导出分三层：**:stable 共享面**、**:experimental 未来协议**、
**:internal 单包私有/历史出口**。分层表就是记录本身；**包以 `eikonal.editor.api` 为编辑器入口**
（E2 扶正），headless 只依赖 `eikonal.api` 的协议；document 节点协议可直接依赖
`eikonal.document`；其中 `extending.md` 只引用 `:stable`。

## 1. 为什么只搬家、不删符号

六个同级包现在从 `eikonal.editor.api` 取 GUI/命令/窗口/eval 面（这是唯一的包 API），
从 `eikonal.api` 取核心协议；`eikonal.api` 不再依赖 `eikonal.editor` / `eikonal.chat`
（document 协议可以直接依赖
`eikonal.document`）；删 api 导出会让它们直接断。
所以 2026-11-07 的收缩**只改分层，不改导出数**：当时 493 个符号一个没少，stable
从 200 收到 92，108 个单包私有符号降到 `internal`。之后补了
`mode-word-boundary-kind`（markdown 模式方法）与 `open-document-session`
（markdown 渲染窗口）到 `internal`，一度是 495。

**2026-11-10 的 C1a 开始真删**：`:internal` 只保留有消费者的符号（当时九个同级包的
`api:` 引用、`extending.md`，以及当时显式断言的契约名），其余 115 个没有消费者的历史出口移进 **`:private`——只登记、
不导出**。导出面从 492 收到 380（PB1 前；PB1 后为 80 + `eikonal.editor.api`）。符号本身仍在镜像里、仍从 home 包导出，所以受影响的
只是「能不能从 `eikonal.api` 单冒号读到」。想复查某个名字，问
`(eikonal.api:api-stability (find-symbol "NAME" :eikonal.api))`：`:PRIVATE` 就是
不再导出的那一类。

## 2. 三层（表驱动）

| 层 | 含义 | 兼容承诺 | 谁能用 |
| :--- | :--- | :--- | :--- |
| `:stable` | 被两个以上同级包共用、`extending.md` 写到，或是零引用的定义/自省入口 | **冻结**：不删、不改语义；只做加法（并升 `+api-surface-version+`） | 所有包；文档示例 |
| `:experimental` | typeset 盒协议、主题、运行时 provider/自省细节等未来协议 | 可以改，改前在 CHANGELOG 说明 | 包要用必须在清单里显式声明；当前六个包没有引用 |
| `:internal` | 单包私有管道（有消费者才留在这里） | 不承诺；随时可能改/删 | 只有当前唯一使用者可以引用 |
| `:private` | 历史出口：没有同级包、文档或探针断言在用 | **不导出**，不承诺；只记录归属与回家的路 | 谁都不该引用；要重新公开先过 manifest |

规则：

1. `code/api/surface.lisp` 的 `*api-surface*` 必须与 `EIKONAL.API` 的实际导出
   **一一对应**：多一个、少一个、重复归类都会报。
1b. 导出表本身不是手写的：`code/api/api-manifest.sexp` 是唯一手写来源，
   `packages.lisp` 的 `:export` 由 `tools/api-manifest.py --write` 生成；
   `--check` 是结构探针，`check-api-surface` 在加载镜像里再对一次
   manifest ↔ 导出 ↔ 分层表。探针红是信息，不阻断提交。
2. **0 个未分类**。新增导出必须同时进表（默认 `:internal` 也要写明），否则
   `check-api-surface` 失败。
3. **共享面每个符号必须有文档字符串**。缺文档 = 没写清承诺，不能进 `:stable`。
4. **六个同级包**可以引用 `:stable`，或只被自己引用的 `:internal`；**两个包共用
   同一个 `:internal` 即失败**（要么升 `:stable`，要么拆开）。引用 `:experimental`
   一律失败。`extending.md` 仍只许引用 `:stable`。
5. 分层变化（重新归类、增删条目）要升 `+API-SURFACE-VERSION+`（surface.lisp）；
   导出面的签名基线由 `API_SURFACE_UPDATE=1` 重写。
6. `:condition` / `:agent-callable` 这类命令元数据**不在本表**：那是命令契约，
   见 [command-layer.md](command-layer.md) §6。
7. **命令的可用性由命令层保证**（M-x / 键位 / `define-user-command`），不由本表保证。
   一个命令的 API 包装即使是 `:internal`，命令本身仍可按名字调用；分层只记录
   Lisp 符号的依赖承诺。

## 3. 当前检查

- `check-api-surface`：表↔导出多/少/重复、0 未分类、共享面文档、六个包只引用
  `:stable` 或单包私有的 `:internal`、没有两包共用一个 `:internal`、
  `extending.md` 只引用 `:stable`、`api-stability.md` 与 asd 加载、
  `api-manifest.sexp` ↔ 导出 ↔ 分层表；
- `tools/api-manifest.py --check`（结构探针，秒级）：manifest 与 `packages.lisp`
  的 `:export` 子句、`surface.lisp` 的分层表逐符号一致；
- `check-package-api-boundary` / `check-package-runtime`：**2026-11-23 已退役**。
  六个包的测试里仍有 7 处 `eikonal.*.base::` 作为已知债；要恢复检查，先把它们改成
  `eikonal.api` 的公开面，或搬到核心测试。

## 4. 怎么改

- **给包加一个入口**：先在 `code/api/packages.lisp` 的 `:import-from` 加来源，
  把符号加进 `code/api/api-manifest.sexp` 并跑
  `python3 tools/api-manifest.py --write` 重写 `:export`；再在
  `code/api/surface.lisp` 里按新规则归类（共享面进 `:stable`，单包私有进
  `:internal`），需要的话在 `documentation/extending.md` 写用法；最后升
  `+api-surface-version+`、跑 `API_SURFACE_UPDATE=1` 重写签名基线。

**版本 10（2026-11-11）**：`DEFINE-MODE` 的 lambda list 多一个可选 `:DOCUMENTATION`
（Q3-G4 的模式文档槽）。只做加法：不写这个关键字时行为与 9 完全一致。
  漏了 manifest 那一步，结构探针会直接报。
- **改实验协议**：直接改，符号留在 `:experimental`；CHANGELOG 写清楚。
- **不确定**：先归 `:internal`。归错了不会破坏别人（只是不能依赖），比反过来安全。

## 5. 当前数字

2026-11-30 起 `api-manifest.sexp` v2 是唯一手写来源，`packages.lisp` 的 `:export`
与 `surface.lisp` 的 `*api-surface*` 由 `tools/api-manifest.py --write` 生成；
`--check` 是手动核对，不再靠比对发现漂移。

以 `check-api-surface` 的输出为准（表是权威）：**80 个导出，共享面 67、
实验面 5、内部面 8**；另有 **158 个 `:private` 不导出**（2026-11-23 加
`SESSION-COMMAND-TABLE-OVERRIDE`、`DOCUMENT-RANGE-START`、两个 clipboard 函数、
`INLINE-OBJECT-COPY-OBJECT`、`CLIPBOARD-CURRENT-TEXT`、
`DOCUMENT-POSITION-INTERNAL`、`CLIPBOARD-PUSH-TEXT`、`REGISTER-FOCUS-ESCAPE-HANDLER` 进共享面，`DOCUMENT-EDITOR-COMMAND-TABLE` 进内部面；此前加
`INLINE-OBJECT-EXTEND-SELECTION` 进内部面；2026-11-22 加
`INLINE-OBJECT-ENTER`（stable，math/eikon 共用）与 `INLINE-OBJECT-NEWLINE`
（internal，仅 math）；2026-11-14 时是 361 / 121 / 82 / 158 + 160 private；
`.eik` legacy 导出退役后 360，加 `INLINE-OBJECT-MOVE` 后 361；C1b 第二片时是
354 / 109 / 82 / 163，C1a 前是 492 / 92 / 85 / 315）。
签名基线：`dev/audits/api-surface.sexp`（80 / 以审计输出为准）。
分层表版本当前是 **32**（`+api-surface-version+`）。2026-11-24 把
`DOCUMENT-SURFACE-SESSION` / `FRAME-MAIN-SURFACE-PANE` 从 internal 升到 stable
（v30：math 现在也要按 session 找自己的 pane，两个同级包共用 internal 会失败；
stable 138 → 140、internal 160 → 158，导出总数仍 380）；PB1 当天重写导出面时
v31 → v32。2026-11-23 当天从 17 一路加到 29，
逐次条目见 `CHANGELOG.md` 的“未发布”段。`VIEW-STATE-SELECTION` 从 private 升
stable 后，private 由 159 降到 158。0.8.0 发布时是 v17：2026-11-23 加
`INLINE-OBJECT-EXTEND-SELECTION`（内部面，MI1 的 Shift 扩选）使 16 → 17；
2026-11-22 把两个行内对象按键协议加进导出面使 15 → 16 并重写基线；
2026-11-20 因 `register-document-format` 加 `:legacy`（internal，arglist 变化）
重写；导出条数不变（361）。此前 2026-11-14 加 `CLOSE-BUFFER :CONFIRM` 后重写；
加 `INLINE-OBJECT-MOVE`（internal）后分层表版本 14 → 15，签名基线随之重写。

需要逐符号时：

```lisp
(eikonal.api:api-stability 'eikonal.api:buffer-mode)  ; => :STABLE
(eikonal.api:api-symbols :experimental)               ; => (...)
```

## 6. 与包清单的关系

六个包的 `eikonal-package.sexp` 声明 `:api-version`，由
`+runtime-api-version+` 校验。分层表不替代 API 版本：**版本号说「能不能装」，
分层说「装了以后哪些符号可以依赖」**。升版本与重新分类是两件事，可以分开做。
2026-11-07 的收缩只动分层，当时的运行时 API 是 13；2026-11-14 起是 **15**，六个包不改。

## 7. 为什么现在收缩

旧口径（LM1-D）是「同级包 + `extending.md` 已在用 = stable」，于是 stable 涨到
200；其中 111 个只被一个包引用。个人工作室口径下，108 个不需要对外承诺：
作者改一个包时可以直接改调用点（2 个 `extending.md` 写到的符号与
`DOCUMENT-END-POSITION` 保留 stable）。现在的规则把「共享」与「单包私有」分开，
并用「两包共用一个 `:internal` 就红」保证第二个使用者出现时必须升级，而不是
静默共享一个不承诺的符号。
