# 待作者决定（H2–H4）

> 状态：**已决定**（2026-12-04）。作者已勾选 H2–H4；下面是当时的选项与记录，
> 决策结果见文末「已决定」。H5 runbook 见 [runbook.md](runbook.md)。

## 0. 为什么现在要定

- **B6**（每回合 checkpoint + 撤回）要先知道「回滚粒度」：文件/表单/包安装/配置；
- **B7**（权限模型）要先知道「威胁模型」：可信本地用户 vs 需要防模型/页面；
- **F3**（默认加载面）要先知道 1.0 的默认包集合，否则 `:selected` 等于不加载包；
- **D5 P2b / 窗口验收**、**D4 布局**不依赖这些决定，但都需要开窗。

## 1. H2：1.0 范围

### 1.1 建议的「算 1.0 / 不做」表

| 面 | 算 1.0（建议） | 不做（写清） |
| --- | --- | --- |
| 编辑 | document 模型、buffer/mode、undo、打开/保存 `.txt`/`.md`/`.eikon`、页面方言 A、搜索/替换、dired | 多光标、vim/emacs 全兼容、远程编辑 |
| document | 节点/位置/事务/注解/fragment 协议、根路径边界、撤销 owner | 嵌套路径的写原语（D3 已定不做） |
| 布局 | 单栏聊天+编辑、帮助整窗、临时页、焦点 owner 栈 | 可停靠多窗口、任意分屏（D4 的「单一入口」仍可做，但不是新布局） |
| chat | harness standard 档、流式、Stop/restart、error inbox、autosave 恢复 | 多用户聊天、云同步会话 |
| agent | 文件/搜索/shell/subagent/workflow、审批与运行时写闸、沙箱 | 无人值守自治、跨机器 agent |
| 包 | 六个同级包 + 包管理器/manifest/API 版本；knowledge 作为数据仓 | 第三方市场、热更新签名 |
| 平台 | SBCL 2.6 + Linux（F7） | Windows/macOS、非 SBCL |
| 验收 | roadmap §0 的九步场景；G 线的探针/真实语料/soak/红队 | 「检查数达到 N」不作为验收 |

### 1.2 问题

- Q2.1：1.0 是否要求**六个包全部通过**自己的 `make test`（当前 math/pdf/latex/
  markdown/eikon/ebib 各有套件）？还是「核心可用、包按需」？
- Q2.2：`knowledge`（wiki/RAG 已并入）算**数据仓**还是 1.0 的运行时依赖？
- Q2.3：chat 的 minimal 档（单工具树）要不要在 1.0 里保留/承诺？
- Q2.4：0.8.0 → 1.0.0 是否承诺 API 15 的向后兼容（surface v32 不变）？

**影响**：Q2.1 决定 F3 的默认 selected 集合；Q2.4 决定 E2/E3 的收口方式。

## 2. H3：harness 形态

| 选项 | 形态 | 优点 | 代价 |
| --- | --- | --- | --- |
| A. in-process（当前） | 回合在编辑器镜像的线程里跑，child 只用于显式 eval | 最快、零同步；工具能直接读 editor bridge | 模型/工具把镜像弄坏就一起坏；没有「整回合重启」 |
| B. child/supervisor | 每个回合/agent 在独立 SBCL 进程，编辑器只做 IO | 崩溃隔离、可强杀、可回滚 | 状态同步（buffer/page/undo）复杂；延迟；调试难 |
| C. hybrid（当前事实） | chat in-process + child eval + B5 supervisor-lite | 保留速度，又把最危险的 eval 隔离 | 仍需接受「in-process 工具能改镜像」 |

### 问题

- Q3.1：1.0 接受 **C（hybrid）** 吗？如果接受，B6 的回滚只需覆盖**文件/表单/
  配置**，不必做镜像级事务。
- Q3.2：如果选 B，B6/B7 都要重做（回合状态序列化、权限在 child 侧），工期显著
  变大。
- Q3.3：`subagent`/`workflow` 是否允许在 in-process 里跑（当前允许）？

**推荐**：C。理由：B5 已经证明 in-process 线程可监督/可复位；把隔离留给显式
eval 与 shell，收益/复杂度比最好。

## 3. H4：安全模型

### 3.1 威胁模型（建议写死）

- **可信**：本机用户、用户自己改的源码/配置/包；
- **不可信**：网页/页面正文、模型输出、工具返回的外部内容、包归档；
- 不可信内容**永不自动触发工具**；页面注入按 B8 的 taint 处理。

### 3.2 选项

| 选项 | 默认 | 适合 |
| --- | --- | --- |
| A. 可信本地 + 自改（当前） | dev socket / runtime write / 免审批 eval 打开；shell 沙箱按配置 | 个人工作站（定位） |
| B. 加固默认 | dev socket 关、runtime write 关、shell 默认 bwrap、eval 默认 child | 演示/多人共用机器 |
| C. 多用户/服务端 | 账号、审计、隔离租户 | 不是本仓定位 |

### 问题

- Q4.1：1.0 默认取 A 还是 B？（A 符合 architecture §1.0 的个人工作室定位；B
  更安全但与「自开发回路默认开」冲突。）
- Q4.2：`EIKONAL_REPL_SOCKET` / `EIKONAL_REPL_LIVE` / runtime write 的 1.0 默认
  值？
- Q4.3：`lisp-eval` 默认 `:child` 还是 `:worker`（B7 的核心）？
- Q4.4：包安装是否要求签名/来源确认（当前只信任本地归档）？

**推荐**：A + 三个显式默认（dev socket 默认关、runtime write 默认关、`lisp-eval`
默认 child）；这会让 `run.sh` 默认更安全，但自开发需要 `--dev`。如果作者要保留
当前默认，就把「可信本地」写死并接受风险。

## 4. 决定后能立即做什么

| 决定 | 解锁 |
| --- | --- |
| H2 | F3 默认 selected 集合、E2/E3 版本/API 收口、release notes |
| H3 | B6 checkpoint 粒度（文件/表单）、B7 权限落点、B5 kill 语义 |
| H4 | B7 默认权限表、runbook §1 的安全声明、`run.sh` 默认值 |

## 5. 给作者的最小勾选

```
H2: [ ] A 窄（核心+按需包）   [ ] B 全（六包+全部）   Q2.4 兼容: [ ] 是 [ ] 否
H3: [ ] A in-process  [ ] B child  [ ] C hybrid（推荐）
H4: [ ] A 可信本地（推荐+收紧默认） [ ] B 加固默认
    lisp-eval 默认: [ ] child  [ ] worker
```

勾完把结果写进 [tasks/H-scope-product.md](tasks/H-scope-product.md) 的 H2–H4，
我就可以继续 B6/B7/F3。


## 6. 已决定（2026-12-04，作者）

| 项 | 选择 |
| --- | --- |
| H2 Q2.1 六包 | **A 窄**：核心可用，六包按需 |
| H2 Q2.2 knowledge | **运行时依赖** |
| H2 Q2.3 minimal 档 | **保留** |
| H2 Q2.4 API 兼容 | **不考虑 0.8→1.0 兼容** |
| H3 Q3.1 形态 | **A in-process** |
| H3 Q3.3 subagent | **允许 in-process** |
| H4 Q4.1 威胁模型 | **A 可信本地 + 自改** |
| H4 Q4.2 默认 | **默认打开**（run.sh 默认即 dev 回路；代码里的闸默认仍关） |
| H4 Q4.3 lisp-eval | **worker**（已改 `eval-form` 默认） |
| H4 Q4.4 包安装 | **信任本地**（不要求签名） |

**直接后果**：B6 的 checkpoint 覆盖文件/表单/配置（不需要镜像级事务）；
B7 按「可信本地」建权限表，`lisp-eval` 默认 worker；F3 默认包集合按 Q2.1 A
可以保持「核心 + 按需」，不需要六包全量常驻；E2/E3 不受 0.8 API 兼容约束。
