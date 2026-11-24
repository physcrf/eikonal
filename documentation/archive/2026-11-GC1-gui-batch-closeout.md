# GC1 · 开工前收口：GUI/公式批次与 full 门禁

> 状态：**completed**（2026-11-22 完成，待真实窗口验收后归档）。
> 这是「加功能 / 修 GUI bug」之前的收口窗口：先把当前三仓未提交的 GUI/公式批次落地、把 full 门禁恢复成真正跑过当前
> 代码的绿，再开新窗口。开工前先读 [README.md](README.md) §0 与 §1.1 的规则。
> 
> 登记依据：2026-11-22 20:00–20:10 的现状核对（full 报告 18:18、quick 20:09:33、
> math/eikon 包测试；见 §1）。数字只用于定位问题，门禁结果一律以脚本输出为准。

## 1. 现状（2026-11-22 20:10）

### 1.1 已经绿的部分

- 最后一次 full：**146/146，18:18:13–18:23:15（302s），0 失败 0 重跑**；
  但它在 `d0b8b8ce`（19:32）之前，**没有覆盖当前工作树**。
- 合并后的树跑过 quick：**21/21，20:08:39–20:09:33（54s），CHECK-ALL-OK**
  （`dev/gate-report-quick.sexp`）。
- 包级回归（当前树）：
  - `eikonal.math/tests/check-formula-input.lisp`：**249/249**；
  - `eikonal.eikon/tests/check-eikon-surface.lisp`：**23/23**；
  - `eikonal.eikon/tests/check-eikon-mode.lisp`：**82/82**。
- API 记账已补齐：导出 361 → **363（stable 122 / experimental 82 / internal 159）**，
  `:private` 159；分层表版本 15 → 16；签名基线
  `dev/audits/api-surface.sexp` 为 `06FD1F71C54E10FF / 363`；
  `api-stability.md`、`status.md`、`engineering-roadmap.md` 已按新数对齐。

### 1.2 还没绿/没收口的部分

| 项 | 现状 | 判据 |
| :--- | :--- | :--- |
| 工作树 | 三仓都有未提交改动（eikonal 20+ 文件、eikonal.math 6、eikonal.eikon 6） | 三仓干净、各自一条提交 |
| file-size 棘轮 | `inline-object.lisp` **320 行 / 32 defs**（allowlist 305 / 31）；`document-surface-commands.lisp` **27 defs**（上限 25，且不在 allowlist） | `python3 tools/check-file-size.py` 绿，且不抬 allowlist |
| full 报告新鲜度 | 报告 18:18 早于最后一次代码提交 19:38 | `--full` 成功 + `status.md` 更新 |
| 并发写入 | 20:04–20:10 有另一个会话持续改同一批文件并跑 `--advisory --only` 子集 | 开工前确认**只有一个写入者** |

补充：2026-11-22 的插入/删除/换行协议收口方向是对的（`inline-object-at-position`、
`document-surface-try-inline-object-*`），但它新增了 3 个 helper 与 1 个解析函数，
把两个文件顶过了棘轮；这正是 §4 S2 要拆的东西，**不是回退协议收口**。

## 2. 目标（出口判据）

1. **三仓干净**：eikonal / eikonal.math / eikonal.eikon 各自 `git status` 干净，
   提交信息写清 scope、命令与数字。
2. **full 真绿**：`--full` 跑过**当前代码**，`146/146`、`CHECK-ALL-OK`；
   `doc-facts` 与 `status.md` 对账通过。
3. **棘轮绿**：`check-file-size`、`check-style`、`check-error-swallowing`、
   `check-doc-facts`、`check-doc-links`、`check-retired-terms` 全绿；
   **不允许**用放宽断言或上调 allowlist 换绿（`code/api/packages.lisp` 的例外保持原样）。
4. **API 面一致**：manifest ↔ `packages.lisp` 导出 ↔ `surface.lisp` 分层 ↔
   `api-surface.sexp` 四者一致；新增导出必须在 CHANGELOG 留一笔。
5. **GUI 修复带同源断言**：本批次涉及的 Enter/方向键/插入/删除/焦点迁移，
   至少在对应审计里各有一条「命令表 + 可编辑谓词 + 焦点状态」的断言；
   不要只修画面。
6. **写入者唯一**：GC1 开工期间，其他窗口不改 GC1 拥有的文件（§3）。

## 3. 文件所有权

GC1 拥有：

- `code/gui/clim-esa/base/inline-object*.lisp`、`code/gui/clim-esa/document*.lisp`
- `code/api/*`（仅在本任务需要补记账时）
- `dev/audits/check-*.lisp`（仅加断言，不改判据）
- `tools/file-size-allowlist.txt`（只允许下调/删除）
- `documentation/tasks/*`、`documentation/{status,api-stability,chat,eikon-mode,interaction-state}.md`
- 三仓的提交（`eikonal.math/*`、`eikonal.eikon/*` 只在收口它们已有的 WIP 时碰）

不拥有：`eikonal.harness`、`eikonal.clim`、`svg`、`_reference`。

## 4. 分阶段

- **S0 确认写入者**：另一个会话停手，或明确由 GC1 接手。先 `dev/gate-status.sh`
  看锁；有门禁在跑就不动 `_eikonal-fasl`。把当前三仓 `git diff --stat` 存档到本文件
  §7，作为「收口前」基线。
- **S1 盘点 WIP**：逐文件确认是「本批次要留的」还是「别人的中间态」；
  把 math/eikon 两仓的改动与 eikonal 侧一一对应（公式 Enter/方向键进入、Esc 收编辑区、
  inline-object 协议）。不明确的一律先问，不猜。
- **S2 拆文件过棘轮**（只拆，不改行为）：
  - `inline-object.lisp`：把按键协议（`INLINE-OBJECT-AT-POSITION` +
    至少一个编辑动作 generic）移到 `inline-object-move.lisp`（建议同时改名
    `inline-object-keys.lisp`，语义是「按键协议」），并在**同一提交**把
    `tools/file-size-allowlist.txt` 的 305/31 下调到实测值；`.asd` 里的文件名同步。
  - `document-surface-commands.lisp`：把 `document-surface-try-inline-object-insert`
    / `-delete` / `-newline` 移到新文件（如 `document-surface-object-input.lisp`），
    `eikonal.editor.asd` 排在 commands 之后、document-editor 之前；新文件必须 ≤25 defs。
  - 每拆一步跑 `python3 tools/check-file-size.py` 与 structure；不做行为改动。
- **S3 记账复核**：重跑 `python3 tools/api-manifest.py --check`、
  `API_SURFACE_UPDATE=1` 只在导出面确实变了时用；确认 docs 的 363 / 122 / 82 / 159
  与基线一致。
- **S4 门禁**：`make check` → `--full`。当前 full 报告早于最后一次代码提交，
  第一次替换它时可以用文档里留的 `EIKONAL_DOC_FACTS_ALLOW_STALE=1`（只跳过
  「报告新鲜度」，所有审计照跑）；full 成功后把 `status.md` 的 full 日期/时间/时长/
  重跑数改成这次，再跑一次 `make docs`（不带环境变量）确认新鲜度也绿。
- **S5 提交**：eikonal → eikonal.math → eikonal.eikon 分三条；提交前分别跑各自测试
  （math 全套 / eikon surface + mode），提交信息写 scope、命令、数字与已知红。
- **S6 之后的排序**（不在 GC1 内开工，只记录）：
  1. document/命令层功能（有事务与审计保护）；
  2. GUI 功能（每个 bug 一条同源断言）；
  3. 结构缺口优先补 `status.md` §3.1 的两条：块内编辑丢注解/属性、页面身份的
     buffer-only 入口——块级功能会直接踩到。

## 5. 验收

```sh
# 日常
make check

# 收口（周检强度）
make audit-weekly

# 记账
python3 tools/check-style.py --tracked
python3 tools/check-file-size.py
python3 tools/check-doc-facts.py
python3 tools/api-manifest.py --check

# 包侧
sbcl --non-interactive --load eikonal.math/tests/check-formula-input.lisp
cd eikonal.eikon && sbcl --non-interactive --load tests/check-eikon-surface.lisp
cd eikonal.eikon && sbcl --non-interactive --load tests/check-eikon-mode.lisp
```

通过条件：`=== CHECK-ALL-OK ===`（quick 与 full 各一次）、上列记账命令 exit 0、
三仓 `git status` 干净。

## 6. 风险

- **并发写入**（最高）：同一工作树多窗口时，门禁与提交会互相覆盖。S0 没确认前不开工。
- **doc-facts 自指**：full 报告是在 full 结束时才写的，所以「替换过期报告」的那一次
  需要 `EIKONAL_DOC_FACTS_ALLOW_STALE=1`；这只放行新鲜度一条，不能拿来跳过别的红。
- **棘轮只减不增**：拆完文件后在**同一提交**下调 allowlist；把新文件加进 allowlist
  是禁止项。
- **API 记账**：新增导出必须同时动 manifest / packages / surface / baseline / docs；
  漏一处就是 `api-surface` 红（本轮已经踩过一次）。
- **范围蔓延**：S2 只拆文件，不顺手重写协议；S6 的功能不要在 GC1 里开工。

## 7. 结果

**已完成（2026-11-22）**。实际与登记方案的差异：`inline-object-move.lisp` 直接改名为
`inline-object-keys.lisp`；文档面三个编辑键 helper 拆到 `document-surface-object-input.lisp`。

拆文件（同一提交下调 allowlist，不抬上限）：

- `inline-object.lisp` 320 行 / 32 defs -\> **280 / 29**（allowlist 305/31 -\> 280/29）；
- `document-editor.lisp` **762 / 53**（allowlist 798/54 -\> 762/53）；
- `document-surface-commands.lisp` 27 defs -\> **24**；新增
  `document-surface-object-input.lisp`（3 defs）；keys 文件 6 defs。

门禁与测试：

- quick：**21/21**（20:18:56–20:19:53，57s，CHECK-ALL-OK）；
- full：**146/146**（20:21:58–20:27:05，307s，0 失败 0 重跑）；
  `doc-facts` 在不带 `EIKONAL_DOC_FACTS_ALLOW_STALE` 的情况下通过；
- `check-style` 497 文件 0 问题；`file-size` OK（319 文件 / 7 allowlist）；
  `api-manifest` 363（122/82/159）；
- math `make test` 全过：`check-formula-input` 249、FiveAM 639；
- eikon `make test` 全过：`check-eikon-format` 20、`check-eikon-mode` 82、
  `check-eikon-surface` 23。

三仓提交：

- `eikonal` `6e28849f`（行内对象编辑协议、Enter、API v16、文档/任务）；
- `eikonal.math` `95ef0f0`（公式光标回节点、reset-run、空公式盒、:style）；
- `eikonal.eikon` `2f2ea2c`（C-m/C-M、模式名、测试）。

验收与归档（2026-11-22 23:33）：

- full 报告 `dev/gate-report-full.sexp` 的 `:started 2026-11-22T20:21:58+08:00`
  晚于最后一次代码提交 `6e28849f`（20:21:51），确认 full 跑过当前代码；
  其后只有 `517fd73e` 与本归档的文档改动，`doc-facts` 的新鲜度判据按「代码提交」算，
  不需要重跑 full。
- 真实窗口冒烟：`EIKONAL_STATE_DIR=<workspace> ./run.sh` 起窗成功（warm 源码 +
  九包，日志到 `Window shown`）；`dev/tools/repl-client.py --ping` 回 `pong`，
  `--snap` 得到 1120x910 的窗口截图，编辑区/聊天区/状态栏都正常渲染。
- 归档前复跑 `make check` 的等价命令：`./dev/check-all.sh --quick`，
  21/21 审计全绿（23:32:08–23:33:02，54s，`=== CHECK-ALL-OK ===`）；
  style / file-size / error-swallowing / doc-facts / doc-links / retired-terms /
  api-manifest（363 = 122 / 82 / 159）全部 ok。
- 三仓在归档提交后干净；GC1 的剩余项（真实窗口验收）以这次冒烟代替，不再单独占窗口。
- 本文件已移入 `documentation/archive/2026-11-GC1-gui-batch-closeout.md`，索引见
  [../archive/README.md](../archive/README.md)。
