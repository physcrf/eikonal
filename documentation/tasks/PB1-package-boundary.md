# PB1 · 包边界：拆 `eikonal.base`、收 `eikonal.api`、杀前缀

> 状态：in-progress（2026-11-24 开窗，LR1 P2）。
> 依赖：EF1 的 `eikonal.page` 已建立“新包不塞进 base”的模板。
> 规则：一次只改本窗口拥有的文件；API/包边界改动与控制流改动分提交。

## 1. 出口判据（LR1）

- `eikonal.base` 拆成 buffer / mode-hook / file-io / page 几个包，内部 helper 不再 public；
- `eikonal.api` 收成协议 + 入口，导出目标 80 个以内；`depends-on` 去掉
  `eikonal.editor` / `eikonal.chat`；
- GUI 用 `:local-nicknames`（`doc`、`ed`）替掉 936 个全限定前缀；`::` 设只减不增的预算；
- 新代码不再直接写 `eikonal.base::`。

## 2. 分阶段（先做低风险、可单独回滚的）

### Phase A · 杀全限定前缀（本轮完成）

- `eikonal.editor.base` 加 `#:doc #:eikonal.document` 的 local nickname；
- `code/gui/clim-esa/**/*.lisp` 里把 `eikonal.document:` 换成 `doc:`、
  `eikonal.base:` 换成 `base:`，同为 editor.base 包内的
  `eikonal.editor.base::` 直接去掉前缀。
- 结果：GUI 里三个前缀从 947 / 138 / 60 降到 0 / 0 / 0；不改任何运行时语义。

### Phase B · API 分层（本轮完成）

- `eikonal.api` 现在是 **80** 个协议/入口符号（67 stable / 5 experimental /
  8 internal），导出目标 80 个以内；`depends-on` 只剩
  `eikonal.base` / `eikonal.document` / `eikonal.theme` / `eikonal.package`，
  **不再依赖 `eikonal.editor` / `eikonal.chat`**；
- 新建 `eikonal.editor.api`（依赖 editor/chat，自包含旧 383 个符号的导入/导出），
  承接 GUI/命令/窗口/eval 面；`make-editor-frame` 搬到 `code/api/editor/frame.lisp`；
- 九个包把 `:import-from #:eikonal.api` / `eikonal.api:` 改成
  `eikonal.editor.api`，并在各自 `.asd` 增加依赖；核心 GUI 只保留真正属于
  `eikonal.api` 的引用；
- `api-manifest.sexp` / `surface.lisp` / `api-surface.sexp` 按 80 个导出重写；
  `check-api-surface` 34/34，文档里的命令示例改用 editor.api。

### Phase C · base 拆包（下一轮）

- 新建 `eikonal.buffer` / `eikonal.mode` / `eikonal.file-io`（`eikonal.page` 已有），
  把 `eikonal.base` 的导出按域迁过去；内部 helper 不再从任何包导出；
- 先用 `:import-from #:eikonal.base` + re-export 做过渡，再逐个移动定义；
- `eikonal.base::` 的 149 处调用改为新包公开面。

### Phase D · `::` 预算（本轮完成）

- `tools/check-internal-references.py` 扫描 `code/` 里的 `eikonal.*::name`，按包记
  基线；任何一处超过预算就失败，`--write` 只允许下调。
- 基线（2026-11-24）：`eikonal.chat=2`、`eikonal.clim=11`、
  `eikonal.clim.internals=16`、`eikonal.editor.base=2`、
  `eikonal.harness.subagent.tool-subagent=1`、`eikonal.typesetting=3`。
- `make internals` 可手动跑；不新增门禁。

## 3. 证据

### Phase A

- 前缀计数：`eikonal.document:` 947 → 0；`eikonal.base:` 138 → 0；
  `eikonal.editor.base::` 60 → 0（GUI 内）。
- `ql:quickload "eikonal.eikon"` 成功；`make check`（quick）绿。

### Phase B

- `asdf:system-depends-on "eikonal.api"`：只有 base / document / theme / package。
- `eikonal.api` 导出 80；`check-api-surface` 34/34，`api-surface.sexp` 80 / 重写。
- 外部包：eikon 39+85+24、link 全套、image 44、math objects 70、latex 235、
  cross 11、smex 22、ebib UI 9、markdown 49；`check-all --full` 与 `make docs` 绿。
- eikonal.editor.api 是过渡/兼容面；后续可继续把 GUI 导出按 feature 再拆。

## 4. 结果（完成后填）

- 改了哪些文件：
- 跑过哪些命令/探针：
- 数字与遗留：
