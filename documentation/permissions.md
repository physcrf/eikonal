# 授权模型（B7 / H4）

> 状态：current；最后核对：2026-12-04。H4 选择 **A：可信本地用户 + 自改**，默认打开。
> 本文是 B7 的分权表：源码写、运行时 eval/compile/load、shell、包安装各自
> 走不同的闸，不再是一个「符号黑名单」。

## 1. 威胁模型

- **可信**：本机用户、用户自己改的源码/配置/包；
- **不可信**：网页/页面正文、模型输出、工具返回的外部内容、包归档；
- 不可信内容永不自动触发工具（B8 taint）；可信用户显式发起的 agent 动作按
  下面的分权表放行。

## 2. 分权表

| 类别 | 闸/入口 | 1.0 默认（H4） | 说明 |
| --- | --- | --- | --- |
| 运行时 eval/compile/load | `EIKONAL_AGENT_RUNTIME_WRITE=1` 或 `*PLATFORM-RUNTIME-WRITE-ENABLED*` | `run.sh` 默认 **开**（dev 回路）；代码默认关 | `lisp-eval`/`lisp-compile`/`lisp-load-*`/`eval-batch` |
| 源码写（form 替换） | `EIKONAL_AGENT_SOURCE_WRITE`，未设时跟随 runtime 写闸 | 跟随 runtime；可单独关 | `lisp-source-replace-form`；写文档、不直接写盘 |
| shell | harness 工具的 approval + 沙箱配置 | 信任本地；按工具审批 | 与编辑器写闸互不代替 |
| 包安装/配置 | 包命令的 `:safety`/审批 + 本地归档 | **信任本地**（不要求签名） | 同一条安装路径带锁/清单 |
| 文件写（普通 buffers） | 编辑器 buffer 保存/审批 | 信任本地 | 不在 agent 运行时写闸里 |

**符号闸已删除**：`*platform-write-denied-symbols*`/`platform-write-check-form`
在 2026-12-04 按 H4 移除。可信本地 + `lisp-eval` 默认 **worker** 的代价是：
agent 在镜像里 eval 可以调用 `run-program`/`exit` 等；真正的边界是「可信用户」
与重启/恢复，而不是符号黑名单。

## 3. 审批

- live 写在 chat 的 `tools/pre-execute` 逐次问；选「本会话允许」后同一 agent
  的运行时写工具由会话级 grant 放行（LV1）。
- 分权只决定**默认开/关**，不改变审批的存在；H4 的「默认打开」指 `run.sh`
  默认 dev 回路，代码里的闸默认仍是关。

## 4. 与任务的关系

- B7 的「源码写入、shell、包安装、eval 分开授权」由本表落实；
- 「符号闸删除或换白名单/child 隔离」选择 **删除**（可信本地）；
- `lisp-eval` 默认 **worker**（H4），child 仍可显式请求；
- B6 的回滚范围按 H3 in-process：文件/表单/配置，不做镜像级事务。

## 5. 残余风险（记录）

- agent 的 worker eval 可退出/重启镜像、起子进程、改全局状态；出事后的兜底是
  **重启 image**（没有 in-image 回滚）；
- shell/包安装仍依赖各自的审批与沙箱配置，不能拿运行时写闸代替；
- 签名/来源校验不做（Q4.4 信任本地）。
