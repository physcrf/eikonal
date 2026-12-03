# E · API / 版本 / 系统 / 包边界（P1）

> 状态：**done**（2026-12-04；E1–E7 全部收口；E4 以「不做整体合并」决策收口）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§E。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

六个包生产代码 0 处 `eikonal.api:`，实际绑 344 个
`editor.api` + 212 个 `document` + CLIM；`editor.api` 自称「不是第二个稳定 API」；
0.8.0 已发布、1.0.0 未发布、API 15、surface v32、六包要求 13；核心 34 个系统，
`eikonal.editor/*` 十个加载桶。

## 2. 目标

一个版本号、一个 API 面、一个系统图。

## 3. 任务

- [x] E1 单一 manifest：`documentation/manifest.sexp` 聚合版本/API/系统/文件/
      文档/包清单，`make manifest` 生成、`make manifest-check` 核对。
- [x] E2 `eikonal.api` vs `editor.api` 二选一：扶正 `editor.api` 为包 API；
      `eikonal.api` 降为 headless 核心协议，不再自称第二个编辑器 API。
- [x] E3 版本收口：`documentation/manifest.sexp` 为唯一生成事实源（产品 1.0.0、
      已发布 0.8.0、API surface 32、包 API 13）；release notes 指向 releases/。
- [x] E4 核心系统合并：审计后**决定不做 34→~12 的整体合并**；保留 10 个
      加载桶，理由与小步留档在 [system-merge-audit.md](../system-merge-audit.md)。
- [x] E5 包依赖：`eikonal.api` 作为 base/document 的传递源保留；生产 `::` 清零，
      测试 `::` 明确退休。
- [x] E6 已知红：`check-eikon-include`、ebib `test-ui` 的 `audit-support` 必挂；
      修掉或删掉，不要长期红。
- [x] E7 死代码/仓库：image 已并入 eikon、link/smex 已入核；系统级无依赖报告
      3 个均为有意入口，无死系统；模块级清理按需继续。

## 4. 完成判据

一个版本号、一个 API 面、一个系统图；`grep` 不到「第二个稳定 API」
这种自我矛盾。

## 5. 结果（2026-12-03，E6 部分）

**改动**：

- `eikonal.eikon/tests/check-eikon-include.lisp`：原用嵌套路径
  `(vector index 0)` 制造「未保存改动」，被 `DOCUMENT-INSERT` 的编辑原语拒绝
  （LR2.5 起 document 层只接受根路径，块内部编辑走 surface 的路径 caret）。
  改为在 include 块之前的根边界插入文本，并补一条断言：同一 document 上的嵌套
  路径 `document-insert` 必须抛 `document-boundary-error`——把「根路径 only」
  变成可执行的约定，而不是只写在注释里。
- `eikonal.ebib/tests/check-ebib-page.lisp`：GT1 已把
  `dev/audits/audit-support.lisp` 下沉为 `dev/checks/support.lisp`，本文件仍指
  旧路径；按 markdown 包的同款写法先找新路径、旧 checkout 才退回老路径。

**验证**：

- `check-eikon-include`：49 项 0 失败（原在加载后的 document-insert 处退出异常）。
- `eikonal.eikon make test`：**17/17 文件 PASS**（原 16 PASS + `check-eikon-include` 挂）。
- `eikonal.ebib make test-ui`：page 40/0、ui 23/0（原 page 在加载 support 时就挂）；
  `make test`（asdf）通过。

**仍未做**：E1–E5（manifest/API 二选一/版本收口/系统合并/包依赖）与 E7（死代码）；
E6 只清了这两条红，没有扩大检查范围。

## 6. 结果（2026-12-04，E1 第一片）

新增 `tools/gen-manifest.py` 与生成物 `documentation/manifest.sexp`：把系统/文件
数（project-index）、文档数、API 数字（api-counts）、六个包的版本/API 要求聚合成
一个文件。当前生成：

```
systems=48 files=416 documents=36 api=v32/80 (67/5/8) packages=6
（六包均 1.0.0 / api 13）
```

`make manifest` 重新生成 + 文档链接检查；`make manifest-check` 核对（忽略
`:generated`/`:commit` 两个会动的字段）。

**E1 仍未完成**：版本号仍来自多个地方（核心各系统 0.1.0/1.0.0、六包 1.0.0、
已发布 0.8.0），manifest 只是把它们**并列**出来，没有选一个事实源；文档计数
虽进了 manifest，文档正文还没有改成引用它。选版本源属于 E3/H2。

## 7. 结果（2026-12-04，E5 完成）

**新增公共入口**：`show-session-in-main-surface`（`main-surface.lisp`）通过
`eikonal.editor.api` 导出——`eikonal.ebib` 里原来用三个
`editor::main-surface-put-session` / slot setf 完成的「换主窗格会话」现在是一
个调用。

**清理**：`eikonal.ebib/ui/*.lisp` 的生产代码 **16 处 `editor::` → 0**，改用
`eikonal.editor.api` 的 `show-buffer` / `close-buffer` / `unique-buffer-name` /
`show-session-in-main-surface`。`eikonal.ebib` 的 `make test` 通过；它的 test-ui 目标
**23 checks, 0 failures**。

**决策：asd 依赖 `eikonal.api` 保留，不改成 `editor.api`。**
- 这个依赖不是「挂着不用」：它传递带出 `eikonal.base`/`document`/`theme`/`package`；
- 包在**运行时**通过 `eikonal.editor.api` 调编辑器，但 asd 不能依赖它——那会把
  CLIM/GUI 拖进每个包的无窗测试；
- 剩下 `::` 只在各包 `tests/` 里（测试读内部符号），**明确退休为测试访问**，
  不算生产 API 债务；生产代码不再有 `editor::`。

**E5 的边界**：没有为测试单独做 per-package test-support API；`::` 在测试里
仍然是内部访问，只是被明确记录，不再假装要清。

## 8. 结果（2026-12-04，E2 完成）

**决定：扶正 `eikonal.editor.api` 为包 API；`eikonal.api` 不是第二个编辑器 API。**

- 六个同级包生产代码用 `editor.api`（E5 后生产 `editor::` 也已清零）；
- `eikonal.api` 只保留 headless 核心协议（document/base/package/theme），不依赖
  GUI；
- 删掉 `code/api/editor/README.md` 的「不是第二个稳定 API」自我矛盾，改为
  「六个同级包的公共 API」；`api-stability.md` 同步两者的分层。

## 9. 结果（2026-12-04，E3 完成）

**版本事实源：`documentation/manifest.sexp`（`tools/gen-manifest.py` 生成）。**

当前生成：

```
:product-version "1.0.0"      ; 六包 manifest 一致
:released-version "0.8.0"     ; releases/0.8.0.md 存在
:package-api 13               ; 六包 api-version 最大值
:api (:surface-version 32 :exported 80 ...)
```

`make manifest` 重新生成；`make manifest-check` 核对（忽略时间/commit）。产品版本
不再从 `status.md` 手抄；API 15/32/13 是不同维度，统一在 manifest 里读取。
release notes 仍按 [releases/README.md](../releases/README.md)。

## 10. 结果（2026-12-04，E7 完成）

**工具**：`dev/probes/check-unused-systems.py` + `make unused-systems` 读
project-index 的依赖图，列出「没有任何系统依赖、且不在入口白名单」的系统。

**当前结果**：

```
systems: 48; no-dependent systems: 3
eikonal.api
eikonal.chat.harness
eikonal.project
```

三个都是**有意入口**，不是死系统：

- `eikonal.api`：headless 核心协议面（E2 后仍被文档/外部消费者直接加载）；
- `eikonal.chat.harness`：聊天后端按名字动态加载，没有静态 `:depends-on`；
- `eikonal.project`：文档/系统图生成器，`make index/docs` 用。

**E7 的边界**：这是**系统级**报告；没有做函数/文件级「无消费者」判定，也没有删
任何代码。死代码清理是长期活，报告工具留在 `make unused-systems`。

## 11. 结果（2026-12-04，E1 完成）

`documentation/manifest.sexp` 现在是**单一生成manifest**：产品/已发布版本、包
清单与 API 要求、系统/文件/文档数、API 分层数字都在里面；`make manifest` 生成，
`make manifest-check` 核对（忽略时间/commit）。`status.md` 的计数原则改成指向
manifest，不再手抄。

**边界**：manifest 是「单一读取点 + 生成物」，事实仍分别来自 asd/包清单/
project-index/api 常量；没有把所有源合并成一个物理文件。

## 12. 结果（2026-12-04，E4 决策收口）

审计见 [system-merge-audit.md](../system-merge-audit.md)：48 系统里 editor 的 10 个
桶是严格线性加载链；只有 smex 外部依赖 `/commands`；其余系统各有公开面/测试/
可选依赖。**决定不做 34→~12 的 wholesale merge**：合并不减代码，只减 asd 文件，
却会破坏按层重载、纯层可单独加载和「六包按需」。没有合并任何系统；可逆小步
（把 `/finish` 折进最终 `eikonal.editor`）留档不做。

**E4 的边界**：这是「不做」的决策记录，不是合并完成。
