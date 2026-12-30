# 自修改与自扩展（SE1）

> 状态：current；最后核对：2026-12-21。实现：`code/selfmod/`（系统
> `eikonal.selfmod`），说明见本文；任务页已按规则归档到 git 提交历史。
> 边界/TCB 清单：`dev/self-modification.sexp`。探针：`make self-modification`。

## 0. 一句话

把 live image 从「热加载调试」升级为可追溯的自修改平台：工具/装载/保存入口拒绝
agent 改不可自修改边界，结构化记下修改与回退点；结构变化用 pending-restart 通知并
由 supervisor 重启；能力目录、扩展事务、`lisp-inspect` 自我模型和 agent 工具桥
都从现有 package/extension 协议长出，不另造插件系统。

> 外部能力 broker/OS 级只读保护与独立 supervisor 按作者 2026-12-21 决定不做，列为
> 范围外；`code/selfmod/` 与 harness gate 是工具层的门，**不是**对任意 `lisp-eval`
> 的安全边界。清单里的 TCB 条目是目标形态与 owner 路径；边界/TCB 的真实信任仍依赖
> owner 在镜像外发布和镜像重启。SE1 的判定口径不变：普通人工开发
> （人直接编辑，或用户发起、agent 执行）按 [no-gates.md](no-gates.md)；agent 仍不能直接写
> 边界/TCB，与发起者无关。

## 1. 清单与检查

`dev/self-modification.sexp` 分两栏：

- `:boundary`：不可自修改边界。条目里有 `:files` / `:directories`（按 checkout 相对路径；
  `home` 是特殊 checkout，指向用户主目录）、`:packages`、`:symbols` 与 `:protect`。
  `:no-agent-write` 表示 agent 工具、装载、保存路径都要拒绝。
- `:tcb`：为使边界成立而必须可信的组件（owner 发布入口、supervisor、审计/证据存储、
  verifier），含 owner、路径/位置与说明。
- `:capability-matrix`、`:privileged-capabilities`、`:whitelist`、`:update-path`、
  `:rollback-path`：§3.2.1 的能力隔离矩阵、第一批 6 项特权能力、未启用的自动自修改
  白名单、owner 更新与回滚路径。

检查发生在这些入口（按能力决定，不按工具名）：

| 入口 | 检查 | 失败 |
| :--- | :--- | :--- |
| `lisp-eval`（eval/batch op） | 每个 form 的 `defun`/`defmethod`/`setf` 等目标 | `SELFMOD_BOUNDARY`，并写审计 |
| `lisp-load {op:"compile" / "compile-file" / "compile-load"}` | form 与目标文件路径 | 同上 |
| `lisp-load` / `lisp-source` 保存+装载 | 文件路径、每个顶层 form（`validate-source-unit`） | 同上 |
| `write` / `edit` / `bash`（shell token） | 文件路径参数（shell 里可识别的受保护路径 token） | 同上 |
| 编辑器保存 `write-buffer-to-path` | agent 上下文里的 `*selfmod-agent-operation*` 与目标路径 | 同上 |
| 扩展安装/加载/卸载 | package manifest/capability 生命周期 | 同步能力目录；事务回滚见 §3 |

**修改记录/审计**：`<state>/selfmod/audit.sexp`、`modifications.sexp`（`selfmod-record-audit` /
`selfmod-record-modification`）。`<state>` 是 `EIKONAL_STATE_DIR`，默认 `~/.eikonal.d/`。
拒绝与允许的控制检查都会留痕。证据文件（`<git-common-dir>/eikonal-evidence/<turn>.json`）
与审计目录也在清单的保护路径里。

**owner 更新路径**：在镜像外编辑 `dev/self-modification.sexp` 或边界/TCB 文件，人工审阅，提交，
重启镜像；agent 只能提交 proposal。回滚是恢复上一个提交并重启验证（见清单
`:update-path` / `:rollback-path`）。

## 2. pending-restart 与重启

- 结构/不可热载变化（`load-restart-required`、非白名单顶层算子）在 `validate-source-unit`
  等入口变成镜像级 pending-restart（`selfmod-request-pending-restart`），记住原因、操作、
  目标、会话 id 与待验证项（`repair-attempt` 额外记下要重跑的探针）；落盘
  `<state>/selfmod/pending-restart.sexp`。agent 工具执行时绑定的
  `*selfmod-agent-session-id*` 会随结构拒绝一起写入。
- 这是合法回合终态：`editor {op:"finish"}` 看到 pending 且未重启时返回
  `FINISH: PENDING-RESTART`，不写假 PASS，也不要求继续在旧 image 重复测试。其他会话查同一
  状态（`lisp-inspect self` / `image-status` 相关 identity）。
- 多会话/全镜像：状态在整个 image 共享，任一会话触发后所有受影响会话按同一状态收尾。
- `lisp-inspect {op:"self"}` 与自开发模式提示显示 pending 和最近一次 supervisor 消费的
  重启请求（`last-restart`）：原因、操作、目标、session、待验证项都在摘要里（不只是
  文件路径或时间）；重启后的 agent 依赖新的 image identity/generation。
- **ready 握手**：agent 回合结束时（`run-turn-streaming` 收口）若仍有 pending，会写
  `<state>/selfmod/restart-ready.sexp`；新的 pending 请求会清掉旧 ready。supervisor
  只在 pending+ready 同时存在后才 TERM，避免在结构拒绝的回合中途打断 agent。
- **关闭自动重启**：`EIKONAL_SELFMOD_AUTO_RESTART` 取 `0` / `false` / `no` / `off`
  时（可在 `~/.eikonal.d/config.lisp` 里用 `(setf (uiop:getenv ...) "0")` 持久化），
  agent 回合结束时不会写 ready 标记，supervisor 因此不 TERM；pending-restart 仍照常
  记录，`editor finish` 返回 `FINISH: PENDING-RESTART` 并显示
  `auto-restart: disabled (pending request waits for the user)`，等用户在方便时手动
  重启。默认仍启用自动重启；`--no-supervise` 则直接不套 supervisor。

**重启 supervisor**（`dev/self-supervisor.sh`）：worker 只能请求；supervisor 看
`pending-restart.sexp` 和 `restart-ready.sexp` 两个文件，ready 后宽限期，再 TERM
（超时后 KILL）worker，移走请求到 `restart-request-<stamp>.sexp`，把完整请求复制到
`last-restart.sexp`（旧式通用 `last-restart.sexp` 也能被 `selfmod-last-restart` 回退
读取），再启动 worker。普通退出不重启。默认 `./run.sh` 在开窗时就会 exec 到 supervisor
（worker 带 `EIKONAL_SUPERVISED=1`，不会递归）；headless（`EIKONAL_RUN=0`）不套。
`--no-supervise` / `EIKONAL_SUPERVISE=0` 可走旧的直接启动。探针：
`make restart-lifecycle`（ready 握手、旧 pending 消费、TERM 落盘、续验选择、默认
supervisor 接线）。手工命令仍可用：

```sh
./dev/self-supervisor.sh --max-restarts 3 -- ./run.sh
```

**worker 收到 TERM**（`code/gui/clim-esa/restart-lifecycle.lisp`）：不硬退，而是在
frame 线程上 flush 所有编辑器 frame 的 autosave、写 `<state>/selfmod/
restart-continuation.sexp`（含当时的 pending 请求、autosave 数和 image id），再走正常
frame 退出，窗口/聊天的 unwind 清理照常执行。下次启动读取这个 one-shot 记录：有 pending
请求时提示 `M-x resume-restart-verification`，该命令把“只做验证、不要先改新代码”的
合成消息发回被中断的 chat session；默认不自动续跑，`EIKONAL_RESTART_AUTO_RESUME=1`
可在启动首拍自动发送。未保存文档本身仍由 autosave 保存，`M-x recover-autosave` 恢复。

**启动清理**：worker 启动时如果仍有 `pending-restart.sexp`（说明是不经 supervisor 的
手工重启），会把它消费成 `restart-request-<stamp>.sexp` + `last-restart.sexp` 并清空
内存 pending；supervised worker 不消费 pending（那是 supervisor 的职责），只清理陈旧的
ready 文件。这样旧的 pending 不会在下一次 supervisor 启动时触发一次过期重启。

## 3. 扩展、能力与事务

**扩展清单**（`eikonal-package.sexp`）新增可选字段，不破坏旧清单：

```lisp
(:name "my-ext" :version "1.0.0" :api-version 15
 :systems ("eikonal.my-ext") :entry-system "eikonal.my-ext"
 :permissions (:read-source)
 :agent-tools ("my-ext-tool")
 :capabilities ((:id :my-ext-command :type :command
                  :description "one extension point"
                  :function "EIKONAL.MY-EXT:RUN-TOOL"
                  :parameters nil
                  :permissions (:read-source)
                  :agent-tools ("my-ext-tool"))))
```

- **能力注册表**（`selfmod-register-capability` / `selfmod-list-capabilities`）：按 id 登记
  type/provider/version/status/permissions/agent-tools；每个运行时包至少有一个
  `package:<name>` 条目。包 load 自动登记，unload/retire 自动移除。
- **开发扩展 -> 持久安装**：开发目录默认 `<state>/dev-packages/`（`EIKONAL_DEV_PACKAGES`
  覆盖）；`discover-packages` 会发现它。`package-promote` 走正常 `package-install` 事务复制到
  `<package-directory>/<name>-<version>/`，再把开发目录移到 `dev-packages/promoted/`；随后
  按需 `load-package`。源码文件始终在盘上，不只在 image 里；`package-dev-p` 区分开发与已装。
- **事务生命周期**：`package-transactional-load` / `package-transactional-unload` 在失败时
  恢复运行时包表、描述符状态与能力目录；新加载包的注册先 retire 再恢复。ASDF 没有 unload，
  失败尝试的代码可能仍在 image 中，重启是最终清理。卸载会走 `unload-package` 的 teardown /
  `retire-package`（模式、文件类型、钩子、命令、文档格式、能力目录）。
- **能力 -> agent 工具桥**：`code/chat/harness/harness-selfmod-tools.lisp` 通过
  `tool-runtime-register` 注册带 `:function` 的声明的工具，返回值/输出走普通 tool 契约。
  工具只在自开发动作空间（`:runtime-dev` / `:runtime-dev-lite` / `:standard` / `:repair`）
  可见，并且必须由 owner 在 `<state>/selfmod/approvals.sexp` 批准
  （`selfmod-approve-tool`，也用于收回）；未批准时对任何会话不可见。包 unload 时 disposer
  从注册表移除工具。权限扩张仍按 §3.2.1 要人工批准。

## 4. `lisp-inspect` 自我模型

新增三个只读 op（并入现有 `lisp-inspect`，不再增加独立工具）：

- `capabilities`：能力目录（id/type/provider/version/status/agent-tools/permissions）。
- `extension-points`：API 版本与 mode/hook/file type/command/object kind/inline resolver/
  platform provider 的现况，以及 `:protocols` 协议目录（显式列出的 core 扩展泛型；
  每项标 available/unavailable 与原因）。
- `self`：紧凑自我快照（image identity/generation、pending/最近重启、清单摘要、能力与扩展点
  计数、provenance）。自开发模式 prompt 也会注入这段紧凑快照，设计扩展前先查
  `lisp-inspect {op:"capabilities"}` / `{op:"extension-points"}`，扩展设计/加载/卸载/重启后
  再查，并核对 [generated/tool-surface.md](generated/tool-surface.md)。

## 5. 快环与验证

- **冷验证环境**：`run-probe`、`run-audit`、`run-test` 的子进程使用各自独立的
  `EIKONAL_FASL_DIR` 与 `EIKONAL_STATE_DIR`（探针运行后清理），不再共享 live image 的旧
  FASL；输出带三仓 HEAD/dirty、source-hash、FASL 位置与 image 身份
  （`selfmod-provenance-text`）。
- **函数级补丁回滚**：`lisp-source {op:"repair-attempt"}` 在 patch 前捕获
  `selfmod-snapshot-definition`（fdefinition、setf、generic/methods）与
  `selfmod-snapshot-live-state`（已登记的注册表 provider 快照）；红探针回退时除恢复
  源码外还独立恢复旧定义和注册表表状态；失败/成功都记入结果。结果明确给出 `ROLLBACK-STATUS`
  （`:COMPLETE` / `:PARTIAL` / `:FAILED` / `:SKIPPED` / `:NOT-NEEDED` /
  `:RESTART-REQUIRED`）、`DEFINITION COVERAGE` 与独立的 `REGISTRY COVERAGE`
  （`:RESTORED` / `:PARTIAL` / `:FAILED` / `:NOT-CAPTURED`）；结构性改动走
  `:RESTART-REQUIRED`，不会声称已恢复。新能力的性能证据沿用既有 metrics/probes。
- `lisp-source` 仍走 editor transaction / source checkpoint；`editor {op:"finish"}` 的证据门
  不被本机制改成普通开发门禁。

**探针来源与自检标记**：`run-probe`、`repair-verify`、`repair-attempt` 的输出都带一行
`PROBE-SOURCE: name=… path=… sha256=… author=agent|owner changed-in-turn=… evidence-class=self-check|owner-acceptance`。
作者按当前回合开始时间与探针文件 mtime 判定：本回合被改动的探针标成
`self-check`，不会被当作独立验收，但仍可用于自检；未在本回合改动的探针标成
`owner-acceptance`。`editor {op:"finish"}` 会重新读取探针文件、计算 SHA256 并写入证据
（`:probe :source` 与 `:probe :class`）；探针不存在或哈希读不出时明确 `NOT ACCEPTED`。
这只是工具层的来源可见性，不是安全边界，也不替代 SE1 的边界/TCB 口径。

### 5.1 活镜像状态覆盖（回滚不是镜像快照）

`repair-attempt` 的源码回滚、定义快照和注册表状态快照覆盖下面「live 可回滚」一栏；
其余状态不会因为恢复源码、fdefinition 或注册表表项而回来。`checkpoint` / 源码 checkpoint 仍是可重放的
load recipe（文件、包目录等），不是活镜像完整快照；`revert-last-turn` 恢复文件后会按
受影响文件报告 `:reload-required` / `:restart-required` / `:no-image-change`，不把它们
说成语义级回滚，并附 `:rollback-status`（`:COMPLETE` / `:PARTIAL` /
`:RESTART-REQUIRED`）。

| 状态 | live 回滚手段 | 覆盖结论 |
| :--- | :--- | :--- |
| `fdefinition` / `(setf fdefinition)`（`defun`、`defgeneric` 函数值） | `selfmod-definition-snapshot` 保存函数对象并按身份恢复 | live 可回滚（定义级；已编译/内联调用者不在快照内） |
| generic function methods | 快照保存方法对象，回滚时删新增、加回旧方法 | live 可回滚 |
| `defmacro` | 快照能恢复宏函数，但已编译调用者仍用旧展开 | 部分；完整语义要重编调用者或重启 |
| `defparameter` / `defvar` / `defconstant` 的值、全局 special | 无 | 不可回滚；需重启或手工重设 |
| `defclass` / `defstruct` / `define-condition` 的类布局与类型 | 无 | 需重启（类布局/类型不可靠热改） |
| package / ASDF / export / `in-package` 结构 | 无（包 checkpoint 只回滚文件树） | 需重启 |
| command/keybinding、mode、hook、file-type、document-format、page、document-object 注册表 | `selfmod-snapshot-live-state` 按 provider 快照/恢复；`repair-attempt` 失败时与定义一起恢复并分别报告 | live 可回滚（表状态；capability/package 事务仍各自负责，类布局/ASDF/已打开缓冲区不在内） |
| 能力目录 / package 事务自己的表 | 由 package transaction 的 snapshot/restore 负责；不重复注册为 RG1 provider | 走对应事务 API |
| 缓存（版面、排版、字体、retained content、镜像） | 无 | 不可回滚；恢复后必须让相关缓存失效或重启 |
| 线程 / 定时器 / 子进程 | 无 | 不可回滚 |
| 源文件 / buffer / 包目录 | source checkpoint、`replace-form`、`revert-last-turn` | 文件级恢复；图像状态按 §2 的 `reload-required` / `restart-required` 报告 |

命令表部分的快照/恢复走 CLIM 公开接口
（`snapshot-command-table`/`restore-command-table-snapshot`、
`snapshot-command-tables`/`restore-command-tables`），覆盖 `*command-tables*` 注册表
与每张表的 commands/command-line-names/menu/inherit-from/inherit-menu/keystrokes；
eikonal 的 provider 不再直接访问 CLIM 内部槽位。

负例与探针：`selfmod-definition-coverage` 对未覆盖的表单返回 `:NONE` / `:PARTIAL`；
`repair-attempt` 对真实 `defparameter` 类补丁的失败回滚会报 `:PARTIAL` 而不是
`:COMPLETE`。`dev/probes/check-repair-attempt.lisp` 覆盖了状态分类、未覆盖 special 的
负例与结构性 `:RESTART-REQUIRED`；`dev/probes/check-registry-state.lisp` 覆盖 provider
顺序、失败聚合、缺失 provider、快照失败和 mode/hook/keybinding/文件类型等实际注册表的
回滚；`make self-modification` 仍覆盖快照恢复能力。

### 5.2 个人自开发回路记录

每次 `repair-attempt` / `repair-verify` 在 `<state>/selfmod/loop-log.sexp` 追加一条本地
事件：live/cold、探针名与结果、回滚与 `:rollback-status`、定义是否恢复、是否请求重启、
head/parent/tests/regressions/ok，以及耗时；`restart-request-*.sexp` 的条数作为重启次数。
`selfmod-loop-summary-text`（`lisp-inspect {op:"self"}` 里也显示）给出事件数、回滚率、
live/cold 分布、常见回滚状态与 verify 结果分布，并指向原始 sexp；`selfmod-loop-log`
还可读出原始记录。只写本地文件，无后台进程、无网络、不做自动决策。

## 6. 已知边界与后续

- 外部 capability broker/OS 只读部署（不同用户/容器/只读挂载/服务管理）与独立
  supervisor 按作者 2026-12-21 决定不做，列为范围外；清单里的 TCB 是部署目标记录，
  工具层拒绝不是对任意 `lisp-eval` 的安全边界。
- 自动自修改路径不启用；白名单只是登记。普通人工开发不被要求逐变更批准。
- 生成扩展的目录/是否进入仓内版本控制、权限模型粒度、记录保留/隐私、能力目录注入上限、
  自动路径信任门槛、批准/审计载体仍按任务页 §4.9 待定。
