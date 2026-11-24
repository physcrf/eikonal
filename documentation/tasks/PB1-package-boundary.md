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

### Phase B · API 分层（待做）

- 把 `eikonal.api` 收成 <=80 个“协议 + 入口”符号，`depends-on` 只留
  base / document / theme / package / typesetting；
- 新建 `eikonal.editor.api`（依赖 editor/chat）承接原来的 GUI/命令/窗口/eval 导出；
- 九个包按符号所属包改写 `:import-from`，`eikonal.api:` 前缀按同一张表改写；
- `api-manifest.sexp` / `surface.lisp` / `api-surface.sexp` 按新 API 重写。

### Phase C · base 拆包（待做）

- 新建 `eikonal.buffer` / `eikonal.mode` / `eikonal.file-io`（`eikonal.page` 已有），
  把 `eikonal.base` 的导出按域迁过去；内部 helper 不再从任何包导出；
- 先用 `:import-from #:eikonal.base` + re-export 做过渡，再逐个移动定义；
- `eikonal.base::` 的 149 处调用改为新包公开面。

### Phase D · `::` 预算（待做）

- 给 `tools/check-style.py` 或独立脚本加“`::` 只减不增”的 allowlist；
- 先记当前数量，再随 Phase B/C 降。

## 3. Phase A 证据

- 前缀计数：`eikonal.document:` 947 → 0；`eikonal.base:` 138 → 0；
  `eikonal.editor.base::` 60 → 0（GUI 内）。
- `ql:quickload "eikonal.eikon"` 成功；`make check`（quick）绿。

## 4. 结果（完成后填）

- 改了哪些文件：
- 跑过哪些命令/探针：
- 数字与遗留：
