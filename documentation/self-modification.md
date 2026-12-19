# 自修改与自扩展（SE1）

> 状态：current；最后核对：2026-12-19。实现：`code/selfmod/`（系统
> `eikonal.selfmod`），说明见本文；任务页 [tasks/SE1-self-modification-extension.md](tasks/SE1-self-modification-extension.md)。
> 边界/TCB 清单：`dev/self-modification.sexp`。探针：`make self-modification`。

## 0. 一句话

把 live image 从「热加载调试」升级为可追溯的自修改平台：工具/装载/保存入口拒绝
agent 改不可自修改边界，结构化记下修改与回退点；结构变化用 pending-restart 通知并
由 supervisor 重启；能力目录、扩展事务、`lisp-inspect` 自我模型和 agent 工具桥
都从现有 package/extension 协议长出，不另造插件系统。

> 当前外部能力 broker/OS 级只读保护尚未安装（本机没有可用的非特权 user namespace /
> sudo 环境）；`code/selfmod/` 与 harness gate 是工具层的门，**不是**对任意 `lisp-eval`
> 的安全边界。清单里的 TCB 条目是目标形态与 owner 路径；外部隔离落地前，边界/TCB 的
> 真实信任仍依赖 owner 在镜像外发布和镜像重启。SE1 的判定口径不变：普通人工开发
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
| `lisp-eval` / `eval-batch` | 每个 form 的 `defun`/`defmethod`/`setf` 等目标 | `SELFMOD_BOUNDARY`，并写审计 |
| `lisp-compile` / `compile-file` / `compile-load` | form 与目标文件路径 | 同上 |
| `lisp-load` / `lisp-source` 保存+装载 | 文件路径、每个顶层 form（`validate-source-unit`） | 同上 |
| `write` / `edit` / shell | 文件路径参数（shell 里可识别的受保护路径 token） | 同上 |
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
  目标与会话 id；落盘 `<state>/selfmod/pending-restart.sexp`。
- 这是合法回合终态：`editor {op:"finish"}` 看到 pending 且未重启时返回
  `FINISH: PENDING-RESTART`，不写假 PASS，也不要求继续在旧 image 重复测试。其他会话查同一
  状态（`lisp-inspect self` / `image-status` 相关 identity）。
- 多会话/全镜像：状态在整个 image 共享，任一会话触发后所有受影响会话按同一状态收尾。
- `lisp-inspect {op:"self"}` 显示 pending 和最近一次 supervisor 消费的重启请求
  （`last-restart`），重启后的 agent 依赖新的 image identity/generation。

**重启 supervisor**（`dev/self-supervisor.sh`）：worker 只能请求；supervisor 看
`pending-restart.sexp`，宽限期后 TERM（必要时 KILL）worker，移走请求到
`restart-request-<stamp>.sexp`，写 `last-restart.sexp`，再启动 worker。普通退出不重启。
默认命令是 `./run.sh`；也可：

```sh
./dev/self-supervisor.sh --max-restarts 3 -- ./run.sh
```

会话/文档仍由现有会话存储与 autosave 恢复；`pending-restart.sexp` 里的 session ids、
目标与原因保留给重启后的追查。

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
  platform provider 的现况。
- `self`：紧凑自我快照（image identity/generation、pending/最近重启、清单摘要、能力与扩展点
  计数、provenance）。自开发模式 prompt 也会注入这段紧凑快照，设计扩展前先查
  `lisp-inspect {op:"capabilities"}` / `{op:"extension-points"}`，扩展设计/加载/卸载/重启后
  再查，并核对 `tool-surface`。

## 5. 快环与验证

- **冷验证环境**：`run-probe`、`run-audit`、`run-test` 的子进程使用各自独立的
  `EIKONAL_FASL_DIR` 与 `EIKONAL_STATE_DIR`（探针运行后清理），不再共享 live image 的旧
  FASL；输出带三仓 HEAD/dirty、source-hash、FASL 位置与 image 身份
  （`selfmod-provenance-text`）。
- **函数级补丁回滚**：`lisp-source {op:"repair-attempt"}` 在 patch 前捕获
  `selfmod-snapshot-definition`（fdefinition、setf、generic/methods），红探针回退时除恢复
  源码外还独立恢复旧定义；失败/成功都记入结果。新能力的性能证据沿用既有 metrics/probes。
- `lisp-source` 仍走 editor transaction / source checkpoint；`editor {op:"finish"}` 的证据门
  不被本机制改成普通开发门禁。

## 6. 已知边界与后续

- 外部 capability broker/OS 只读部署（不同用户/容器/只读挂载/服务管理）尚未落地；当前
  清单里的 TCB 是目标，工具层拒绝不是对任意 `lisp-eval` 的安全边界。
- 自动自修改路径不启用；白名单只是登记。普通人工开发不被要求逐变更批准。
- 生成扩展的目录/是否进入仓内版本控制、权限模型粒度、记录保留/隐私、能力目录注入上限、
  自动路径信任门槛、批准/审计载体仍按任务页 §4.9 待定。
