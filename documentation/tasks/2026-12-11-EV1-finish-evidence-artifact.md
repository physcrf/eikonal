# EV1 finish 证据落盘：截图新鲜度、scene 身份与 commit trailer

状态：**完成**（2026-12-11）；拥有文件：`code/chat/harness/harness-tool-registration-platform.lisp`、
`code/gui/clim-esa/platform-ui.lisp`（只加 scene 摘要字段）、`dev/finish-check.sh`、
`documentation/tasks/bugs/README.md`（引用格式）、`documentation/chat.md`（一段）。
**不做 CI 门禁；证据文件只写 `.git/` 下，不进版本库。**

## 0. 为什么现在做

`%editor-finish-verdict`（`harness-tool-registration-platform.lisp:924`）只验字段形状；
`%finish-screenshot-p`（同文件 `:911`）只查文件存在。于是：

- 昨天的截图、别人的截图、甚至一张空白 PNG 都能满足 `screenshot` 字段；
- `probe_parent` / `probe_head` 是自由文本，写两句散文就过；
- commit 里没有任何指向证据的链接，事后无法从提交追到现场。

## 1. 目标

一次通过 `finish` 的回合，留下**可被第三方复读**的证据文件；commit 能指回它。

1. `.git/eikonal-evidence/<turn-id>.json`（0600）：claim 字段 + scene 摘要
   （image mode/id/hot/drift、window/focus、pane rects、composer ring）+ 截图
   path/sha256/mtime + probe name/exit/输出摘要 + parent/head + 时间。
2. `screenshot` 必须：在**本回合**内产生（mtime 落在回合开始之后）、sha256 与文件
   一致、且 `scene` 里的 image id 与 claim 的 scene 相同。三条缺一不可。
3. `dev/finish-check.sh` 从证据文件生成 commit trailer：
   `Evidence: scene=<id> finish=<sha256前12> probe=<name> parent=<rev> head=<rev>`。
4. bug ledger 的「证据门」一节引用该文件（相对路径），状态 fixed 必须带引用。

## 2. 切片

### S1 证据文件

- `finish` 通过后写 JSON；写失败则 verdict 仍是 `NOT ACCEPTED`（证据不能只活在返回里）。
- 字段与现有 `+editor-finish-parameters+` 一一对应，不新增用户要填的参数。
- 截图 sha256 用 SBCL 自带/`sb-md5` 之类，不装外部工具；mtime 从 `file-write-date` 读。
- `.git/eikonal-evidence/` 加进 `.gitignore` 之外的忽略方式：因为它在 `.git` 里，
  git 本身不会跟踪；确认不会被 `git clean -xfd` 误删（需要时放 `~/.eikonal.d` 更稳，
  二选一，在文件里写明）。

### S2 截图与 scene 的身份

- `platform-scene` 已经给 image mode/id/hot/drift 与 pane rects；把它对**目标窗口**的
  摘要存进证据，`screenshot` 的 PNG 由 `snapshot` 产生时记录 image id（写进 PNG 同名
  sidecar 或证据文件，二选一）。
- `finish` 校验：`screenshot` 存在、类型合法、mtime ≥ 回合开始、sha256 与文件一致、
  image id 与 scene 一致；不满足给出逐条原因。

**验收**：拿 2026-12-11 之前的一张截图（改 mtime 到昨天）补 claim → `NOT ACCEPTED`，
原因写明「screenshot older than turn」；本回合截图 → `ACCEPTED`。

### S3 trailer 与 ledger

- `dev/finish-check.sh` 读最近一条证据（或 `--evidence <path>`），输出 trailer 行；
  `git commit -m ... --trailer` 或 `git interpret-trailers --in-place` 二选一。
- `documentation/tasks/bugs/README.md` 模板加一行：`证据：.git/eikonal-evidence/<id>.json`。
- 提交信息不复制证据内容，只放 trailer；避免第二份真相。

**验收**：对一个真实修复（例如 RK1）走一遍：finish → 证据文件 → commit trailer →
`git log -1 --format=%B` 能看到 `Evidence:`；把证据文件删掉后，trailer 指不到，
`finish-check.sh --audit <rev>` 报红（报告，不阻断提交）。

## 3. 约束

- 不做成提交钩子、不做 CI；`finish-check.sh` 只是工具，红是信息。
- 证据文件可能含窗口/路径信息，权限 0600；不要把用户输入全文写进去（截图路径即可）。
- 不改 `finish` 的参数集；只加校验与落盘。verifier 的独立性是 VR1，不在这里做。

## 4. 新会话 brief

先读 `%editor-finish-verdict` / `%finish-screenshot-p` / `platform-scene-text`，再决定
证据文件放 `.git` 还是 `~/.eikonal.d`（看 `git clean` 的实际行为）。先做 S2 的拒绝
路径（用旧图），再做 S1/S3。开工前 acquire 锁。

## 5. 结果（2026-12-11，完成）

改了：

- `code/gui/clim-esa/platform-ui.lisp`：`platform-scene-summary`（image id /
  boot-mode / hot / drift、window/focus、pane rects、composer ring，全部 JSON 安全）、
  `platform-file-sha256`（sha256sum）、`platform-write-screenshot-scene`（在 PNG
  旁写 `<png>.scene.sexp`：scene + mtime + sha256，0600）、
  `platform-read-screenshot-scene`。
- `code/gui/clim-esa/eval-agent.lisp`：`:screenshot` 截完图写 sidecar，结果带
  `:scene-evidence`。
- `code/chat/harness/harness-tool-registration-platform.lisp`：`%finish-turn-context`
  （从 chat session 的 turn serial + 单调起点还原 turn id / 回合开始墙钟）、
  `%finish-screenshot-evidence`（mtime ≥ 回合开始、sha256 与 sidecar 一致、sidecar
  的 image id 与当前 `scene` 一致；缺一不可）、`%finish-write-evidence`（写
  `.git/eikonal-evidence/<turn-id>.json`，0600；写失败把 ACCEPTED 改回 NOT
  ACCEPTED）。`%editor-finish-verdict` 收 `:exec`，`finish`/`verify` 都传进来。
- `dev/finish-check.sh`：`--evidence PATH` 生成 commit trailer
  `Evidence: scene=… finish=<sha 前 12> probe=… parent=… head=…`；
  `--audit REV` 按 trailer 的 finish 前缀找证据文件，找不到报 `EVIDENCE-RED`
  （退出 1，只是工具，不是钩子/CI）；默认摘要多打印最近一条证据的 trailer。
- `documentation/tasks/bugs/README.md`：模板加「证据：.git/eikonal-evidence/<id>.json」；
  `documentation/chat.md` 的场景/证据段补 sidecar、freshness、scene 身份和
  `finish-check.sh --evidence/--audit`。
- `dev/probes/check-finish-evidence.lisp`（新建，手动探针）。

绿后数字（`@@@ FINISH-EVIDENCE-OK`，9 项 0 失败）：

- 截图 sidecar 有 scene/sha/mtime；本回合截图通过；未来回合起点（mtime < start）
  被拒：`screenshot older than turn (mtime … < turn start …)`；另一窗口 scene
  （image id 不同）被拒；文件被追加一字节后 `sha256 does not match its sidecar`。
- 一次 pure claim 的 `editor-finish` 返回 `FINISH: ACCEPTED (L1 pure)` 并落
  `manual-<ts>.json`（0600，claim + probe；pure 没有截图，所以 scene/screenshot
  是 JSON false）；`finish-check.sh --evidence` 打出 `Evidence: scene=? finish=?
  probe=check-finish-evidence.lisp parent=red head=green`。
- `--audit` 在临时 git 仓里：证据文件在时 `EVIDENCE-OK`，删掉后 `EVIDENCE-RED`
  （退出 1）。旧截图、空白图、别的窗口截图不再只靠「文件存在」过关。

偏差/未做：

- 真实用户窗口的 L3 截图没有拍（离屏 frame 的截图只证明文件/身份链路；L3 仍要人
  在冷启动窗口里做）。
- pure claim 没有 screenshot，trailer 的 `scene/finish` 是 `?`；`--audit` 对
  pure 的 finish 前缀为空时不会报错（它只校验「有证据文件」）。
- 证据文件在 `.git/` 下，`git clean -xfd` 不会删；没有另放 `~/.eikonal.d`。
