# 授权模型

> 状态：current；最后核对：2026-12-21。授权选择 **可信本地用户 + 自改**，默认打开。源码
> 写、运行时 eval/compile/load、shell、包安装各自走不同的闸，不再是一个符号黑名单。

## 1. 威胁模型与分权

**可信**：本机用户、用户自己改的源码/配置/包；**不可信**：网页/页面正文、模型输出、工具
返回的外部内容、包归档。不可信内容永不自动触发工具（B8 taint）；可信用户显式发起的
agent 动作按分权表放行。

| 类别 | 闸/入口 | 默认 | 说明 |
| --- | --- | --- | --- |
| 运行时 eval/compile/load | `EIKONAL_AGENT_RUNTIME_WRITE=1` 或 `*PLATFORM-RUNTIME-WRITE-ENABLED*` | `run.sh` 默认**开**（dev 回路）；代码默认关 | `lisp-eval`（eval/batch）/ `lisp-load`（compile、compile-file、compile-load、load-file、load-system） |
| 源码写（form 替换） | `EIKONAL_AGENT_SOURCE_WRITE`，未设时跟随 runtime 写闸 | 跟随 runtime；可单独关 | `lisp-source`（replace-form / patch-form / write-file / repair-attempt）；写文档、不直接写盘 |
| shell | harness 工具的 approval + 沙箱配置 | 信任本地；按工具审批 | 与编辑器写闸互不代替 |
| 包安装/配置 | 包命令的 `:safety`/审批 + 本地归档 | **信任本地**（不要求签名） | 同一条安装路径带锁/清单 |
| 文件写（普通 buffers） | 编辑器 buffer 保存/写盘 | 信任本地 | 不在 agent 运行时写闸里 |

**符号闸已删除**：`*platform-write-denied-symbols*`/`platform-write-check-form` 已移除。
可信本地 + `lisp-eval` 默认 **worker** 的代价是 agent 在镜像里 eval 可调用
`run-program`/`exit` 等；真正的边界是「可信用户」与重启/恢复，不是符号黑名单。
**`lisp-eval` 是任意代码执行**：worker eval 等同当前 OS 用户权限，能起子进程、读写文件、
改全局状态、退出进程。`*read-eval* nil` 只挡读入期 `#.`，**不是沙箱**；`lisp-load` 的
compile/compile-file/compile-load 与 live `lisp-load` 同样。要隔离代码用 `eval` 工具
（子进程，不是 OS 沙箱）或 `EIKONAL_AGENT_TRUST=guarded`。

**可执行代码格（`:code-cell`）是同一档信任**：只有用户显式按 `C-c C-c`、M-x 或点击
格头“运行”按钮才求值，打开、保存、导出、页面载入和 agent 调用都不会自动运行；命令行
首版 `:agent-callable :no`。
它同样以当前 OS 用户权限执行、不是沙箱；输出替换的撤销不回滚 Lisp 定义或副作用，关闭
文档也不回滚。只读页面拒绝运行。

## 2. 动作空间在执行前校验

- 建树时按 agent 记录 `:mode` 与允许集；`tools/pre-execute` 拿到的**真实工具名**（合并工具
  如 `lisp-eval`，不是 op 映射后的 `eval-batch`）不在允许集里就 `ACTION_SPACE_DENIED`，不
  进入工具体。
- 创建后做子集断言：`visible` 里的平台工具必须 ⊆ 允许集，否则 agent 创建失败
  （`ACTION_SPACE_NOT_CLOSED`），挡住「deny 之后才注册的新工具」。
- 没有 per-agent 记录时回落到部署的允许集；平台工具名用已知前缀（`lisp-` / `editor` /
  `eval` / `run-`）识别；非平台工具（`bash` / `read` / `write` / `web_fetch`）不在这套
  集合里。跨仓 `eikonal.harness` 注册表没有「按 agent 的 allow 构造」；本地 pre-execute +
  子集断言是当前 fail-closed 侧，跨仓 `:allow` 仍需单独开窗。

### 信任模式（`EIKONAL_AGENT_TRUST`）

| 值 | 行为 |
| --- | --- |
| `trusted`（默认） | live eval/load 过部署闸后自动放行（自动授予会话 grant，不弹面板）；agent 等同当前 OS 用户。 |
| `guarded` | `lisp-eval` 路由到 child（`eval-child`，workspace profile），不 eval live image；live 写（`lisp-load` / `lisp-source` 的 live 写 op）每次审批（会话 grant 不生效，面板不提供「本会话内允许」）；源码 `lisp-source` 仍可用。`lisp-eval {op:"batch"}` 无 child 等价物，直接拒绝（`GUARDED_EVAL_BATCH_REFUSED`）；frame/buffer 探针在 guarded 下不可用。 |

未知值报错，不回退 `trusted`。`guarded` 是**路由/审批策略，不是沙箱**：live load 仍以当前
OS 用户权限执行；child 也只是 image 边界。

## 3. 审批与残余风险

- 审批：`tools/pre-execute` 先看部署闸；trusted 下 `lisp-eval` / `lisp-load` /
  `lisp-source` 族的 live 写由 `*AUTO-ALLOW-LIVE-EVAL-P*` 自动放行并自动授予会话级
  grant（不弹面板）；编辑器工具族（含 `call-command` 与 `revert-buffer`）也免逐次
  审批。其余会判 `:ask` 的工具（如 `web_fetch` / `web_search`）的面板多一个
  「本会话内允许」，按 `(agent, 工具名)` 记在当前对话上；`M-x live-write-revoke`
  撤销所有会话级审批授权（live 写族与按工具授权）。分权只决定**默认开/关**，不改变部署闸的存在；
  「默认打开」指 `run.sh` 默认 dev 回路，代码里的闸默认仍关。
- agent 的 worker eval 可退出/重启镜像、起子进程、改全局状态；兜底是**重启 image**（没有
  in-image 回滚）。shell/包安装仍依赖各自审批与沙箱配置，不能拿运行时写闸代替；签名/来源
  校验不做（信任本地）。
