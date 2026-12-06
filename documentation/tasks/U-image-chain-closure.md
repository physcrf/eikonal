# U · image 链路：自证、写锁与撤销闭合（design）

> 状态：**completed**（2026-12-06；U0–U8 全部落地；U3–U8 的探针与未跑项见 §8）。
> 来源：2026-12-06 对 eikonal 活镜像/自开发链路的评审（「Lisp 大师 + 工程师」两个视角）。
> **本文的 image 指活镜像（Lisp image），不是图片子系统**；图片子系统见
> [../image.md](../image.md) 与 `eikonal.eikon/image/`。
> 评审是输入，不是验收；切片只做按需探针，**不建门禁、不设退出判据**；
> 检查红了是信息，不阻断提交（[no-gates.md](../no-gates.md)）。
> 队列与窗口规则见 [README.md](README.md)。
> 不在 A–I 收敛线内：同 Q/R/S/T，不改 roadmap；范围冻结已于 2026-12-06 解除，
> 但仍按 §0 建任务文件、登记队列、只改自己拥有的文件。
>
> 拥有文件（开窗时按切片补，不要一次全占）：
>
> - **U0**：`code/gui/clim-esa/image.lisp`、`code/gui/clim-esa/platform-self.lisp`、
>   `code/gui/clim-esa/eval.lisp`（`%eval-image`）、
>   `code/chat/harness/harness-tool-registration-{platform,inspect}.lisp`（只改结果头）、
>   `documentation/status.md`（身份字段）。
> - **U1**：`code/gui/clim-esa/platform-self.lisp`、`platform-write.lisp`、`eval.lisp`、
>   `code/chat/harness/harness-tool-registration-platform.lisp`、
>   `dev/probes/check-image-drift.lisp`（新建）。
> - **U2**：`code/gui/clim-esa/eval-agent.lisp`、`eval-commands.lisp`、
>   `dev/probes/check-image-revert.lisp`（新建）、`documentation/status.md`。
> - **U3**：`code/gui/clim-esa/platform-write.lisp`、`eval.lisp`、`platform-self.lisp`、
>   `dev/probes/check-image-write-lock.lisp`（新建）；`run.sh` 只加可选的 build lock。
> - **U4**：`code/chat/harness/harness-mode.lisp`、`harness-live-grant.lisp`、
>   `harness-platform-query.lisp`、`code/gui/clim-esa/platform-write.lisp`（能力检查）、
>   `documentation/permissions.md`、`dev/probes/check-action-space-closed.lisp`（新建）；
>   `eikonal.harness` 的工具注册表改动**单独开窗、需作者批准**。
> - **U5**：`code/gui/clim-esa/image.lisp`、`platform-self.lisp`、`run.sh`、
>   `dev/probes/check-image-stale.lisp`（新建）。
> - **U6**：`code/gui/clim-esa/eval.lisp`、`eval-child.lisp`、
>   `dev/probes/check-replay-package.lisp`（新建）。
> - **U7**：`run.sh`、`dev/core-status.sh`（新建）、`dev/make-core.lisp`、
>   `documentation/status.md`（启动数字）；`eikonal.clim` 只读，GUI core spike
>   需要单独开窗。
> - **U8**：`code/gui/clim-esa/platform-write.lisp`、`eval-agent.lisp`、
>   `code/gui/clim-esa/image.lisp`（删死代码）、`documentation/*` 的词汇与
>   `lisp-inspect` / `lisp-load` 的工具描述。
>
> **不要碰**：`eikonal.math`、page codec、`eikonal.knowledge` 的并发改动；
> document/typesetting 语义；`eikonal.clim` / `eikonal.harness` 只读（U4/U7 的
> 跨仓改动例外，且必须单独开窗、作者批准）。

## 1. 一句话

**评审的结论不是「再加工具」，而是把自改闭环补成自证闭环：每个观察带出处、
每个变更进账、每次撤销回到世界。** 先 U0 身份/出处，再 U1 入账 + U2 撤销；
U3/U4 管并发与权限；U5 stale、U6 replay、U7 启动；U8 收口语义与词汇。

## 2. 现状与证据（2026-12-06，代码路径）

| 项 | 代码事实 | 后果 |
| :--- | :--- | :--- |
| 记账只覆盖 load | `platform-note-image-load` 只在 `load-system` / `load-file` / `compile-load` 调用（[platform-self.lisp:58](../../code/gui/clim-esa/platform-self.lisp#L58-L74)）；`lisp-compile` 只 eval（[platform-write.lisp:70](../../code/gui/clim-esa/platform-write.lisp#L70-L118)），`lisp-eval` 也只走 session | 用 `lisp-compile`/`lisp-eval` 定义函数后 `generation` 仍是 0，checkpoint recipe 里没有它 |
| 工具描述过度承诺 | `lisp-generation` 写「0 means the image matches the source tree; every lisp-load op (compile / load-file / load-system) bumps it」（[harness-tool-registration-platform.lisp:311](../../code/chat/harness/harness-tool-registration-platform.lisp#L311-L320)） | compile 不 bump；eval 之后的 0 是假信号 |
| eval 结果没有出处 | `%eval-image` 的 `:source-hash` / `:stale` / `:core-id` 是 `nil` 占位，`:loaded-systems` 把文件路径和系统名混在一起（[eval.lisp:646](../../code/gui/clim-esa/eval.lisp#L646-L660)） | agent 不能在结果里判断「这是哪一代」 |
| 撤销只回滚文件 | `%revert-last-turn` 把快照写回磁盘、刷新 buffer，但不重新装载定义（[eval-agent.lisp:739](../../code/gui/clim-esa/eval-agent.lisp#L739-L780)）；命令文档只说 buffer 可能旧（[eval-commands.lisp:381](../../code/gui/clim-esa/eval-commands.lisp#L381-L397)） | 「回滚了上一回合」对源码成立，对行为不成立 |
| 没有世界写锁 | 每会话有 recursive lock（[eval.lisp:73](../../code/gui/clim-esa/eval.lisp#L73-L96)），记账有锁（[platform-self.lisp:35](../../code/gui/clim-esa/platform-self.lisp#L35-L42)），但不同会话/子代理/ frame+worker 可同时 eval/load | 两个对话可同时改同一个 generic/包，结果未定义 |
| 权限 fail-open | 动作空间靠创建后 `:deny` 裁剪；后注册的工具不在 deny 里（[harness-mode.lisp:36](../../code/chat/harness/harness-mode.lisp#L36-L38)）；默认 runtime-dev + 自动放行 `lisp-eval`/`eval-batch`/`lisp-load-*`/`lisp-compile-load`（[harness-live-grant.lisp:24](../../code/chat/harness/harness-live-grant.lisp#L24-L44)） | 2026-12-06 的 `editor-act` 仍能 14 次 `lisp-eval` 是实证；`*read-eval* nil` 挡不住 `run-program`/写文件 |
| stale 语义混在一起 | `:stale` 只比 metadata hash 与工作树（[image.lisp:110](../../code/gui/clim-esa/image.lisp#L110-L137)），不看 core 是否存在；`lisp-stale` 只查 `load-file` 记录、mtime 一秒粒度（[platform-self.lisp:92](../../code/gui/clim-esa/platform-self.lisp#L92-L111)） | core 删了仍可能报 fresh；system load 的文件改动看不见；同秒改文件漏报 |
| replay 丢 package | transcript 存了 `:package`，`eval-session-replay` 却用会话当前 package 重放（[eval.lisp:1198](../../code/gui/clim-esa/eval.lisp#L1198-L1246)） | 当时在 A 包写的未限定 form，重放可能在 B 包解析 |
| 启动两次恢复 core | core 预检先 `sbcl --core ... --eval IMAGE-STATUS`（[run.sh:213](../../run.sh#L213-L232)），通过后再 `exec sbcl --core ...`（[run.sh:250](../../run.sh#L250-L254)） | 每次 headless 启动多付一次 core 恢复 |
| 开窗不能用 core | `eikonal.clim` 硬依赖 `eikonal.clim.sdl2`（[eikonal.clim.asd:64](../../../eikonal.clim/eikonal.clim.asd#L64-L66)），core 带不可 dump 的 foreign 状态；开窗强制源码（[run.sh:141](../../run.sh#L141-L152)） | GUI 启动约 10s，是每个 agent 会话的固定税 |
| 白名单是语法的 | 允许 `DEFCONSTANT` / `DECLAIM` / `DEFGENERIC`（[platform-write.lisp:270](../../code/gui/clim-esa/platform-write.lisp#L270-L275)） | 改 generic lambda list、重定义常量、全局 declaim 可穿透，可能让已编译调用点失效 |
| 作用域不一致 | `lisp-source` 允许 eikonal 根或工作区（[eval-agent.lisp:1055](../../code/gui/clim-esa/eval-agent.lisp#L1055-L1058)），`lisp-load` 只允许 eikonal 根（[platform-write.lisp:330](../../code/gui/clim-esa/platform-write.lisp#L330-L345)） | 改兄弟仓库的源码后无法用 `replace-form load:true` 装回 |
| 死代码与命名 | `%image-untracked-source-text` 无调用点（[image.lisp:39](../../code/gui/clim-esa/image.lisp#L39-L58)）；`:dirty` 存了但 `:stale` 不用；`lisp-checkpoint` 实际只是 load recipe | 文档/工具名在制造「可恢复状态」的错觉 |

**三处会让 agent 形成错误自我认知**：

1. `lisp-compile` 定义一个函数后，`lisp-generation` 仍是第 0 代、`cold-p` 为真；
2. `revert-last-turn` 报文件已恢复，但镜像里的新定义还在，行为仍是新的；
3. `image-status` 的 `:stale` 是「core 对源码」，不是「镜像对源码」；core 不存在时也可能报 fresh。

与已归档任务的关系：IM2 做了 `lisp-checkpoint` / child replay 的 v1，SP1 做了
session 持久化与显式重放；U 线修的是它们的语义缺口（eval/compile 不入账、
replay 丢 package），不重做 v1。U4 与 S1 的错误分类无关；U7 只做 headless
预检与 GUI core spike，和 T 明确排除的「视觉/启动速度」不冲突（T 不碰启动，
U 碰的是 core 恢复次数与 GUI 能否用 core）。

## 3. 目标与非目标

### 目标

1. **观察带出处**：`lisp-eval` / `lisp-load` / `lisp-source` / `run-test` / child eval
   的结果都带同一份 image identity（boot mode、generation、mutation generation、
   drift、suspect、root）；完整 hash 只在 `image-status` 算。
2. **变更进账**：定义类 eval/compile、replay、live test 都记 mutation；
   load 仍记 load generation；超时/取消/半装标 suspect。
3. **撤销回到世界**：revert 之后要么在闸门内重装受影响文件，要么明确返回
   `:restart-required`，不能只报文件数。
4. **并发可写**：同一 image 的 live 写串行化；锁等待有上限/可重试，
   不让 frame 线程无限等。
5. **权限 fail-closed**：per-agent 允许集在执行前也校验；后注册的工具不能逃逸；
   把「eval 是任意代码执行」写进 permissions，给出 guarded 模式。
6. **stale 说清楚**：`:core-stale` / `:image-drift` / `:files-stale` 三个字段，
   内容哈希而不是 mtime。
7. **replay 可解释**：按 entry 的 package 重放，返回分歧报告与截断数。
8. **启动少付一次**：shell 侧判 core 新鲜，去掉第一次 core 恢复；
   GUI core 做一次时间盒 spike，成不成都有记录。
9. **语义与词汇收口**：`defgeneric`/`defconstant` 的语义级 restart；
   `checkpoint` 改称 load recipe；死代码清理。

### 非目标

- **不做 in-image 回滚**（本仓共同不做；重启是唯一的世界回滚），U2 只让
  「回滚了什么」说真话。
- 不接 CI、不设门禁、不设退出判据、不新增覆盖率/检查数目标
  （[no-gates.md](../no-gates.md) 不变）。
- 不重写 document/typesetting、不改 `.md` / `.eikon` 格式、不动 `eikonal.math`。
- 不把 `lisp-eval` 变成安全沙箱；U4 的目标是**说清边界** + 提供 guarded 路由，
  不是假装静态检查能挡住任意 Lisp。
- 不承诺 2s 开窗；U7b 是 spike，失败就写清阻塞点。
- 不重写全部工具输出；只改 U0/U1 触碰到的工具，其余按「谁动谁清」。
- 不在本 checkout 改 `eikonal.clim` / `eikonal.harness`；跨仓改动单独开窗。

## 4. 设计

### 4.1 U0：一份 image identity，所有观察共用

新增 `image-identity`（放在 [image.lisp](../../code/gui/clim-esa/image.lisp) 或
[platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp)，开窗时定），
返回稳定 plist（下面是字段示意，`|` 表示二选一，不是 Lisp 语法）：

```lisp
(:boot-mode :core|:source
 :image-id "boot-<universal-time>-<random>"   ; 每进程一个，重启即换
 :root "/…/eikonal/"
 :profile :live|:child
 :source-hash "sha256:…"|:unknown
 :core-exists-p t|nil
 :core-stale-p t|nil
 :core-stale-reason "…"
 :load-generation 0
 :mutation-generation 0
 :drift (:none|:loads|:evals|:replay|:tests|:reverted|:unknown)
 :suspect nil|(:reason "…" :at 1234567890)
 :recipe-truncated-p t|nil
 :loaded ((:kind :system|:file :name "…") …))
```

- `image-status` 变成这个 plist 的视图，同时保留旧 key 一个周期：
  `:stale` **保持旧义**（`core-stale-p`，供旧的「core 要不要重建」消费者用），
  新增 `:image-drift` 表示镜像是否偏离源码；两者在文档里分栏写清。
- `%eval-image` 改成填 `:boot-mode` / `:load-generation` / `:mutation-generation` /
  `:drift` / `:suspect`；`:loaded-systems` 只收 `:kind :system`，文件另放
  `:loaded-files`。
- **不逐次算全仓 hash**：`source-hash` 在 boot 时算一次，load/save 后标脏，
  `image-status` 按需重算；eval 结果只带 id/generation/drift，避免每次 eval
  都跑 `git hash-object`。
- 工具结果统一第一行：`ok load=1 mut=1 drift=evals suspect=-`，完整 plist 在后；
  只改 U0/U1 触碰的工具，不做全仓 schema 重写。
- `:root` 同时解决多 checkout 的「我现在跑的是哪个树」问题；
  与 `EIKONAL_WORKSPACE` / `EIKONAL_FASL_DIR` 的关系写进同一段注释。

### 4.2 U1：变更入账与 suspect

- 两个计数器，语义分开：
  - `*platform-image-generation*`：load 次数（保留现状）；
  - `*platform-image-mutation-generation*`：live 定义/状态变更次数。
- `platform-note-image-mutation (kind name &key suspect)`：
  - `lisp-compile`：每次一条（`kind :compile`，name 为定义名）；
  - `lisp-eval` / `eval-batch`：顶层算子是定义/全局变更
    （`DEFUN DEFMETHOD DEFMACRO DEFGENERIC DEFVAR DEFPARAMETER DEFCONSTANT
    DEFCLASS DEFSTRUCT DEFTYPE SETF`）时 bump；**任何 eval 都置
    `drift :evals`**（任意代码可能有副作用，检测只能是保守的）；
  - `run-test-image`：`drift :tests`；
  - `session-replay`：`drift :replay`；
  - 失败装载/半装：沿用失败代际，并置 `suspect`。
- suspect 来源：`EVAL_TIMEOUT`、`EVAL_CANCELLED`、`RUNTIME_LOAD_FILE_PARTIAL`、
  frame 中断；只增不减，重启才清；`image-identity` 一直显示。
  **不硬拦**写入（本仓哲学），但 `lisp-load`/`lisp-source` 的结果里带
  `:suspect` 与「建议重启」；`lisp-generation` 文本改成明确这句。
- 修 `lisp-generation` 描述：
  「load generation 数 load 操作；mutation generation 数 live 定义；
  drift 表示发生过 eval/test；0/0/none 才是冷源码镜像。」
- `platform-image-checkpoint` 加 `:kind :load-recipe`
  与 `:restores (:definitions nil :globals nil :buffers nil)`；
  mutation generation 不在这份 recipe 里，`:truncated` 之外再给
  `:mutation-history-count`，避免它被当成状态快照。

### 4.3 U2：撤销回到世界

- `%revert-last-turn` 返回：
  `(:restored N :image :reloaded|:restart-required|:no-image-change :reason "…")`。
- 默认（`reload nil`，人工路径）：恢复文件、刷新 buffer 后，检查被恢复文件是否
  在 `*platform-image-file-times*` / mutation 记录里；是则置
  `drift :reverted` 并返回 `:restart-required`（或 `:reload-required`），
  命令文本改成「源文件已恢复；镜像里的定义还在，按返回值重载或重启」。
- `reload t`（显式）：对每个恢复文件走 `%load-file-into-image`（同一写闸/白名单）；
  遇到 `:restart-required` 立即停止并报告，不半装。
- `lisp-checkpoint` 保留工具名做兼容，但输出加 `:kind :load-recipe` 与
  `:restores`；文档统一说「配方，不是快照；没有 in-image 回滚」。
- 验收靠探针：改一个 defun → `lisp-source replace-form load:true` → revert；
  重载前行为新、重载后行为旧；返回里必须能看出当时是哪种。

### 4.4 U3：一把世界写锁，锁等待可见

- 新增递归锁 `*image-write-lock*`（`sb-thread:make-mutex :name "eikonal image write"`），
  辅助宏 `with-image-write`。
- 覆盖：`%load-file-into-image`（整段 eval 循环）、`%load-form-into-image`、
  `platform-lisp-load-system`、`platform-lisp-compile`、`%platform-lisp-eval` /
  batch、`platform-run-test-image`、`eval-session-replay`。
- 锁顺序写死：`session → image → bookkeeping`。`platform-image-generation`
  只拿 bookkeeping 锁，不要反向拿 image 锁；不要在持 image 锁时调 frame/display。
- 锁等待：能拿 `sb-thread:grab-mutex :timeout` 就用；拿不到返回
  `IMAGE_BUSY`（retryable），**frame 线程绝不无限等**；worker 可以短等。
- `_eikonal-fasl` 的构建冲突不在锁内解决：`run.sh` / `lisp-build` 加一个可选的
  `dev/build-lock`（flock），或者文档要求每会话 `EIKONAL_FASL_DIR`；
  U3 只做其中一个，另一个记账。
- 探针：8 线程 × 100 次 defun/读；断言没有崩溃、generation 单调、没有半装；
  记录 p50/p95 锁等待。

### 4.5 U4：权限 fail-closed 与能力拆分

- **执行前校验**，不只创建后 deny：把 per-agent 允许集存进上下文，
  `%effective-live-tool` 拿到真实工具名后先判 `allowed`；不在就 deny。
  这样后注册的工具也逃不掉。
- `restrict-agent-action-space` 安装后做一次子集断言：
  visible ⊆ allowed，不满足就让 agent 创建失败（fail-closed）。
- 子代理：允许集随作用域下传；没有下传就当空集（拒绝），不能默认全开。
- 能力表（文档 + 代码注释同一份）：
  `:read` / `:editor-write` / `:lisp-eval` / `:lisp-load` / `:lisp-source` /
  `:process` / `:network`。`lisp-eval` 明确标成「任意代码执行」，
  不再用静态符号闸的旧话术。
- 新增 `EIKONAL_AGENT_TRUST=trusted|guarded`：
  - `trusted`（默认，现状）：live eval 放行，文档写清「等同当前 OS 用户权限」；
  - `guarded`：`lisp-eval` 路由到 child（`eval-child`），live load 逐次审批，
    source 编辑仍允许；用于不信任的会话/子代理。
- 改 [permissions.md](../permissions.md)：审批能做什么、不能做什么、
  为什么 `*read-eval* nil` 不是沙箱。
- `eikonal.harness` 的注册表如果无法提供允许集，U4 只做本地 pre-execute 校验 +
  子集断言；跨仓的 `:allow` 构造单独开窗。

### 4.6 U5：stale 三个字段，内容哈希

- `image-status` 拆：
  - `:core-exists-p` / `:core-stale-p` / `:core-stale-reason`；
  - `:image-drift`（`U1` 的 drift）；
  - `:files-stale`（`(:file :loaded-hash :current-hash :status :stale|:missing)`）。
- `:files-stale` 记录 `(truename content-hash loaded-at)`：
  `load-file` / `load-form` 直接记；`load-system` 用 ASDF 组件枚举
  （`asdf:required-components` + `component-pathname`，只记 `.lisp`），
  不再只记系统名。
- 哈希用现成的 `eikonal.util:fnv1a-64`（快）；同秒改文件也能发现。
- `:core-stale` 用「core 输入」的哈希（ASDF 组件 + `.asd`），
  `:source-hash` 仍可保留全 tracked 哈希作信息；两者不要混。
- `:dirty` 改名 `:core-built-dirty`，只作信息，不参与 stale。
- 探针：同秒重写、改 system 组件、删 core 留 meta；三种都要给出正确理由。

### 4.7 U6：replay 按 entry 的 package

- `eval-session-replay`：每条 `eval-session-eval-string` 传
  `:package (getf entry :package)`；package 已消失就跳过并记 `:missing-package`。
- child replay：请求从单一 `:replay-package` 改成
  `:replay-forms ((:package "…" :form "…") …)`；child 逐条在读入前绑定 package，
  保留 `in-package` 语义；旧字段保留一窗。
- 返回加 `:diverged`（entry time/form/reason）与 `:truncated`（被丢的条数）；
  status 用 `:ok` / `:partial`，不再用「全部成功」伪装。
- 文档/工具文本：`lisp-session-replay` 是「排练」，不是快照；
  成功只说明选中条目跑通。

### 4.8 U7：启动与 core 预检

- **U7a（便宜，先做）**：`dev/core-status.sh` 在 shell 侧算同样的内容哈希，
  读 `_eikonal-fasl/eikonal.core.meta.txt`（`make-core` 额外写一行
  `source-hash …`），`run.sh` 直接用结果决定是否 `exec --core`；
  只有旧 core/meta 缺失才回退到现在「恢复一次再问 IMAGE-STATUS」。
  目标：headless 少一次 core 恢复，行为不变。
- **U7b（spike，时间盒 1 天）**：GUI core。先查 SDL 初始化是否在 load 期；
  尝试 `eikonal.clim.core` + restore 后再建 port/frame；如果仍在
  `SDL_AtomicAdd` memory-fault，记录现场并停，不合并半成品。
  `eikonal.clim` 只读，改动单独开窗、作者批准。
- 记录：headless 1.7s、GUI 10s 是评审时基线；U7a 后实测，U7b 成不成都有数字。
- 不新增常驻 make 目标；`dev/core-status.sh` 按需跑，`run.sh` 内部调用。

### 4.9 U8：语义、作用域与词汇

- `defgeneric`：比较新 form 的 lambda list 与
  `sb-mop:generic-function-lambda-list`；不同 → `:restart-required`。
- `defconstant`：已绑定且值不同 → `:restart-required`（或明确 warning，
  开窗时按实测选）。
- `declaim`：只允许白名单（如 `:special` / `:inline` / `:ftype`），
  其余 `:restart-required`；不做全量语义分析。
- 作用域：二选一并写死——(a) `lisp-load` 放宽到工作区（与 `lisp-source` 一致）；
  (b) `lisp-source` 收紧到 eikonal 根。推荐 (a)，因为兄弟包是产品的一部分；
  若作者选 (b)，错误信息要直接说「改工作区源码请用 `editor`/文件工具，
  不走 `lisp-source`」。
- 词汇：`checkpoint` → 输出 `:kind :load-recipe`；`image-status` 拆字段；
  文档里 `Lisp image` 与图片子系统分开写；`lisp-generation` 描述重写。
- 死代码：删 `%image-untracked-source-text`；`:dirty` 用之或删；
  `%eval-image` 的 `:loaded-systems` 修正。
- 工具输出：只给 U0/U1 触碰的工具加稳定首行；不重写全仓。

## 5. 切片与看点

切片优先级（对应评审的 P0/P1/P2）：**P0 = U0/U1/U2/U4**；**P1 = U3/U5/U6/U7a**；
**P2 = U7b/U8**。P0 里 U0 是地基；U4 的跨仓部分可以晚于本地 pre-execute 校验。

| 切片 | 内容 | 主要拥有文件 | 做完看什么（不是退出判据） |
| :--- | :--- | :--- | :--- |
| **U0** | image identity + eval 结果出处 + 工具首行 | `image.lisp`、`platform-self.lisp`、`eval.lisp`、工具注册 | 任一 eval/load 结果都能读出 boot/load/mut/drift；旧 key 仍可用 |
| **U1** | mutation 计数、drift、suspect、描述修正 | `platform-self.lisp`、`platform-write.lisp`、`eval.lisp` | `lisp-compile` 后不再是 0/0；超时后 suspect 可见；checkpoint 标成 recipe |
| **U2** | revert 返回 image 状态；重载或 restart；checkpoint 命名 | `eval-agent.lisp`、`eval-commands.lisp` | revert 后能说清「源码已回、镜像未回」；重载/restart 二选一有返回 |
| **U3** | 世界写锁 + 锁等待上限 + fasl 记账 | `platform-write.lisp`、`eval.lisp`、`platform-self.lisp` | 并发 defun 不再交错；frame 不被锁死；p95 可见 |
| **U4** | pre-execute 允许集、子集断言、guarded 模式、permissions | `harness-*.lisp`、`platform-write.lisp`、`permissions.md` | 后注册工具被拒；子代理不逃逸；文档说清信任模型 |
| **U5** | core/image/files 三个 stale；内容哈希；system 组件 | `image.lisp`、`platform-self.lisp`、`run.sh` | 同秒改文件能报；system 文件能报；core 缺失不再 fresh |
| **U6** | replay 按 entry package；child 协议；分歧报告 | `eval.lisp`、`eval-child.lisp` | A 包定义、B 包重放仍解析到 A；截断/分歧可见 |
| **U7** | shell 侧 core 预检；GUI core spike | `run.sh`、`dev/core-status.sh`、`dev/make-core.lisp` | headless 少一次恢复；spike 成/不成都有记录 |
| **U8** | defgeneric/defconstant 语义 restart；作用域；词汇；死代码 | `platform-write.lisp`、`eval-agent.lisp`、`image.lisp`、文档 | 结构性改动被拒；改源码/装载作用域一致；名字不再误导 |

顺序：**U0 → U1/U2**（U1/U2 可并行，但都依赖 U0）；U3/U4 在 U0 之后可并行；
U5 依赖 U0；U6 独立，可随时插；U7 独立、U7b 时间盒；U8 最后。
每窗只开一个切片；U3/U4/U7b 超过一窗就按能力/锁/启动再拆。

**这些不是退出判据**：每片做完，作者在 `./run.sh`/REPL 里看一眼，觉得值就收，
不值就记账、改探针或删掉；没有「必须绿才能进下一片」这回事。

## 6. 按需探针（不建门禁）

- 构建：`EIKONAL_RUN=0 ./run.sh`；结构改动（U3/U4 的类/宏）重启一次。
- 纯层：`make test-fast` / `make test`（只有碰到 document/typesetting 数据层时）。
- 新探针（都按需手动跑，不进 `make test`）：
  - `dev/probes/check-image-drift.lisp`：compile/eval → mutation/drift；
  - `dev/probes/check-image-revert.lisp`：revert 后的返回与重载行为；
  - `dev/probes/check-image-write-lock.lisp`：并发 defun/读；
  - `dev/probes/check-action-space-closed.lisp`：每个 mode 的 visible ⊆ allowed，
    后注册工具、子代理；
  - `dev/probes/check-image-stale.lisp`：同秒改、system 组件、core 缺失；
  - `dev/probes/check-replay-package.lisp`：A 包定义、B 包重放。
- 启动：`time EIKONAL_RUN=0 ./run.sh`；GUI 手动 `time ./run.sh`；
  U7b spike 另记现场。
- 文档：`make docs`、`make style`；改工具描述/文档链接时按需跑。
- 这些是可选探针，红不阻塞；作者看完决定修、记账或删。

## 7. 风险与未决问题

1. **写锁可能变成新卡顿源**：持锁 eval 15s 会挡住其他写；frame 线程必须
   有超时/`IMAGE_BUSY`，不能无限等。锁顺序要写进代码注释，避免
   session/image/bookkeeping 反转死锁。
2. **mutation 检测是保守的**：任意 eval 可以通过函数调用改世界，静态只看
   顶层算子会漏；所以「任何 eval 都置 drift」是安全侧，代价是 drift 经常非空。
   不要把 drift 当错误，它只是「不是冷源码镜像」。
3. **identity 形状变更**会碰到旧探针/agent 解析；旧 key 保留一个周期，
   文档标注 deprecated，不一次性删。
4. **fail-closed 需要执行前允许集**：如果 harness 的工具执行管线拿不到
   per-agent 允许集，U4 只能做创建后子集断言 + 本地 pre-execute 检查；
   跨仓注册表改动单独开窗，未完成前不要把「已 fail-closed」写进文档。
5. **GUI core 可能不可行**：foreign 指针、SDL 初始化时机、CLIM port 生命周期
   都可能挡；U7b 时间盒 1 天，失败就记录阻塞点，不硬做。
6. **revert 自动重载可能又碰到结构性改动**：遇到 `:restart-required` 必须停，
   不能半装；「回滚成功」只能指源码。
7. **无门禁意味着回归可能**：探针是信息，不是判决；U0/U1 的形状变化要先用
   活镜像的 `lisp-eval`/`lisp-inspect` 看一眼，再提交。
8. **作用域二选一是产品决定**：放宽 `lisp-load` 到工作区，还是收紧
   `lisp-source` 到 eikonal 根，开窗前让作者定；不要两边都改一半。
9. **trusted/guarded 默认值**是产品决定：默认 trusted 保持现状，但文档必须
   写清「agent 等同当前 OS 用户权限」；guarded 只做 opt-in，不偷偷改默认。

## 8. 结果

### U0/U1/U2（2026-12-06，同一窗口）

改了哪些文件：

- `code/gui/clim-esa/platform-self.lisp`：新增 `IMAGE-IDENTITY`、mutation/drift/
  suspect 计数与 `platform-note-image-{load,drift,mutation,suspect}`、
  `platform-image-state`、source-hash 缓存、loaded-file 名单；
  `platform-image-checkpoint` 加 `:kind :load-recipe` 与 `:restores`。
- `code/gui/clim-esa/image.lisp`：`IMAGE-STATUS` 同时给旧 `:stale`（core 对源码）
  与 `:image-drift`，并把全树哈希缓存给 eval 结果。
- `code/gui/clim-esa/eval.lisp`：`%EVAL-IMAGE` 改走 `IMAGE-IDENTITY`；定义类 eval
  bump mutation、任何 live eval 置 drift、timeout/cancel/partial 置 suspect；
  eval 结果在记账后刷新 image 字段。
- `code/gui/clim-esa/platform-write.lisp`：`lisp-compile` 记 mutation；load-system/
  load-file/replace-form 结果带 `:image`；image 测试置 `drift :tests`。
- `code/gui/clim-esa/eval-agent.lisp`：`%revert-last-turn` 返回 image 状态；
  `:reload t` 预检 + 重装；结构改动整体 `:restart-required`；修
  `begin-source-checkpoint-turn` 的 `PACKAGE-DOES-NOT-EXIST`。
- `code/gui/clim-esa/eval-commands.lisp`：`revert-last-turn` 命令文案跟返回值。
- `code/gui/clim-esa/eval-child.lisp`、`dev/eval-child.lisp`：child 结果标
  `:profile :child` / `:target-profile`，bare core child 也有稳定 identity 形状。
- `code/chat/harness/harness-tool-registration-{inspect,platform}.lisp`：
  eval/load/source/run-test/compile 首行统一 image 摘要；`lisp-generation`、
  `lisp-checkpoint` 文案改写。
- `dev/probes/check-image-drift.lisp`、`dev/probes/check-image-revert.lisp`（新建）；
  `check-source-checkpoint*.lisp` 适配新返回形状。

跑过的命令与数字：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`；最后一次 `BUILD-WARNINGS: 0 own
  compile`（中间一次 1 own 来自既有 `debug-report.lisp` 重编译）。
- `dev/probes/check-image-drift.lisp`：45 检查 / 0 失败（identity 形状、
  arithmetic 不 bump mutation、defun/compile bump、checkpoint recipe、timeout
  suspect sticky、replay drift）。
- `dev/probes/check-image-revert.lisp`：18/0（未装载→`:no-image-change`；默认
  revert→`:reload-required` 且行为仍新；`:reload t`→`:reloaded` 行为回旧；结构
  改动→`:restart-required` 且不半装）。
- `dev/probes/check-image-repro.lisp`：15/0；`check-source-checkpoint.lisp` 6/0；
  `check-source-checkpoint-buffer.lisp` 7/0；`check-package-checkpoint.lisp` 2/0。

未跑 / 遗留：

- 没在真窗口里用 `M-x revert-last-turn`；`make smoke` / `make test` 未跑（本片不碰
  document/typesetting 数据层，探针已覆盖）。
- `source-hash` 缓存只在 `IMAGE-STATUS` 后可用；第一次 eval 前是 `:unknown`，
  这是 U0 的刻意取舍（不逐次跑全树 hash）。
- `:core-stale-p` 在 hash 未算前是 `:unknown`，U5 会把 core/image/files 三个
  stale 字段彻底拆开。
- U3–U8 见下。

### U3（2026-12-06，同一窗口续）

改了哪些文件：

- `code/gui/clim-esa/platform-self.lisp`：`IMAGE-BUSY` 条件、
  `CALL-WITH-IMAGE-WRITE` / `WITH-IMAGE-WRITE`、owner/depth 递归、
  `*PLATFORM-IMAGE-WRITE-TIMEOUT*`（5s）与 frame 超时（1s）。
- `code/gui/clim-esa/eval.lisp`：worker/frame 的 live eval 在拿到
  session 锁之后再拿 image 锁；`IMAGE_BUSY` 折成 failed result（code
  `IMAGE_BUSY`）；replay 不整段持 image 锁，逐 form 由 `EVAL-FORM` 锁，
  避免 image → session 反转。
- `code/gui/clim-esa/platform-write.lisp`：`LISP-COMPILE`、`LOAD-SYSTEM`、
  `%LOAD-FILE-INTO-IMAGE`、`%LOAD-FORM-INTO-IMAGE` 整段持锁；`run-test-image`
  不整段持锁（load 与 eval-batch 各自锁），同样避免 image → session 反转。
- `dev/probes/check-image-write-lock.lisp`（新建）。

锁顺序：**session → image → bookkeeping**，写在 `platform-self.lisp` 的注释里；
`PLATFORM-IMAGE-GENERATION` 只拿 bookkeeping 锁，不反向拿 image 锁。frame 线程
最多等 1s，worker 默认 5s，拿不到就是可重试的 `IMAGE_BUSY`。

`_eikonal-fasl` 构建冲突不在锁内解决：本轮选择**文档要求**（AGENTS.md 的并发段
已有「批量构建时另一会话不碰 `_eikonal-fasl`」），不加 `run.sh` flock；需要并行
构建时用每会话 `EIKONAL_FASL_DIR`。另一个选项记账。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`。
- `check-image-write-lock.lisp`：15/0；递归、超时 → `IMAGE_BUSY`、重试成功、
  eval-form 把 busy 折成 code `IMAGE_BUSY`、出错后释放、8 线程 × 20 次 defun
  无交错、mutation 单调 0→160；**p50=5ms / p95=5ms**（160 次写入）。
- `check-image-drift.lisp` 45/0、`check-image-repro.lisp` 15/0（锁改后回归）。

未跑 / 遗留：

- 没有两个真窗口同时写同一个 image 的人工试用；没有跑 frame 线程 busy 场景
  （需要活窗口）。
- `run-test-image` 的 load/test 是两次独立写；如果两次之间另一个会话改了 image，
  test 看到的是中间状态。整段持锁会引入 image → session 反转，按锁顺序优先。
- U7–U8 未开工。

### U4（2026-12-06，同一窗口续）

改了哪些文件：

- `code/chat/harness/harness-mode.lisp`：per-agent `*AGENT-ACTION-SPACES*`、
  部署级 `*ACTION-SPACE-GLOBAL*`、`%PLATFORM-TOOL-NAME-P`、
  `ACTION-SPACE-TOOL-ALLOWED-P`、`%ASSERT-ACTION-SPACE-CLOSED`；
  `RESTRICT-AGENT-ACTION-SPACE` 记录允许集并做 visible ⊆ allowed 断言；
  `INSTALL-ACTION-SPACE-RESTRICTION` 也记全局允许集。
- `code/chat/harness/harness-platform-query.lisp`：pre-execute gate 先按真实工具名
  查允许集（`ACTION_SPACE_DENIED`），再加 guarded 分支（`lisp-eval` 放行到 child、
  `eval-batch` 拒绝、live load/compile 逐次问）。
- `code/chat/harness/harness-live-grant.lisp`：`GUARDED-AGENT-TRUST-P`；
  guarded 下 `AUTO-ALLOWED-LIVE-EVAL-TOOL-P` 返回 NIL。
- `code/chat/harness/harness-interaction.lisp`：guarded 下申请 grant 不生效/不提供
  该选项。
- `code/gui/clim-esa/platform-self.lisp`：`PLATFORM-AGENT-TRUST` /
  `PLATFORM-AGENT-GUARDED-P`，未知值报错。
- `code/gui/clim-esa/platform-write.lisp`：`%PLATFORM-LISP-EVAL` 在 guarded 下走
  `:thread :child`（结果带 `:guarded t`），`PLATFORM-LISP-EVAL-BATCH` 直接拒绝
  `GUARDED_EVAL_BATCH_REFUSED`。
- `documentation/permissions.md`：写明 `lisp-eval` 是任意代码执行、
  `*read-eval* nil` 不是沙箱、pre-execute 校验/子集断言、trusted/guarded 表。
- `dev/probes/check-action-space-closed.lisp`（新建）。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`，`BUILD-WARNINGS: 0 own compile`。
- `check-action-space-closed.lisp`：38/0（平台名识别、无记录回落到部署允许集、
  per-agent 覆盖、gate 的 deny/allow/ask、guarded child eval 不碰 live image、
  guarded batch 拒绝、未知 trust 值报错）。
- `check-action-space-lists.lisp`：五档计数不变，OK。
- `check-permissions.lisp`：7/0。
- `make test`：待本轮末尾统一跑。

未跑 / 遗留：

- 没有真窗口里用 guarded 会话；没有接跨仓 `eikonal.harness` 的 `:allow` 构造
  （任务文件允许只做本地 pre-execute + 子集断言）。
- guarded 下 `eval-batch` 明确拒绝，没有实现「一个 child 顺序跑多条 form」；
  需要时另开窗。
- U7–U8 未开工。

### U5（2026-12-06，同一窗口续）

改了哪些文件：

- `code/gui/clim-esa/platform-self.lisp`：`*PLATFORM-IMAGE-FILE-HASHES*` 取代
  mtime 表（值 `(:hash :loaded-at)`）；`%PLATFORM-FILE-CONTENT-HASH` 用
  `eikonal.util:fnv1a-64-hex` 读 UTF-8 内容；`PLATFORM-NOTE-IMAGE-LOAD` 对
  `:file` 记文件哈希、对 `:system` 用 `ASDF:REQUIRED-COMPONENTS` +
  `ASDF:COMPONENT-PATHNAME` 记每个 `.lisp`（和系统 `.asd`）；
  `PLATFORM-IMAGE-STALE-FILES` 返回 `(:file :loaded-hash :current-hash
  :loaded-at :status :stale/:missing)`，只列 stale/missing。
- `code/gui/clim-esa/image.lisp`：新增 `%IMAGE-CORE-INPUT-PATHS` /
  `%IMAGE-CORE-INPUTS-HASH`（eikonal 自己的 `.lisp`/`.asd`，按内容哈希，
  source hash 作缓存键）；`write-core-metadata` 写 `:core-inputs-hash` 与
  `:core-built-dirty`；`image-status` 拆 `:core-stale-p` /
  `:core-stale-reason` / `:image-drift` / `:files-stale`，`:stale` 在 core
  缺失时也为真，`:dirty` 改名 `:core-built-dirty`（旧 `:core-dirty` 别名一周期）。
- `code/chat/harness/harness-tool-registration-inspect.lisp`：`lisp-stale` 文案
  与输出改成内容哈希（带 loaded → current）。
- `dev/probes/check-image-stale.lisp`（新建）。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`。
- `check-image-stale.lisp`：18/0（同秒重写 stale、同字节重写不 stale、删除
  `:missing`、system 组件与 `.asd` 入账、同系统无关组件不 stale、core 缺失
  `:core-stale-p t` 且理由 `core 不存在`、恢复 core）。
- `check-image-repro.lisp` 15/0、`check-image-drift.lisp` 45/0。
- `image-status` 首次/第二次各约 0.10s（core-inputs 哈希按 source hash 缓存）。

未跑 / 遗留：

- 没有重建 core 验证新 meta（`make core` 约 1–2 分钟）；当前旧 core 的
  `:core-inputs-hash` 缺失会按旧 `:source-hash` 回落并判 stale，这是预期，
  重建后消失。
- `platform-lisp-load-system` 的 ASDF 组件枚举含依赖系统（eikonal.clim）中
  eikonal 根内的文件；根外文件不记（run.sh 仍单独看 clim mtime）。
- U7–U8 未开工。

### U6（2026-12-06，同一窗口续）

改了哪些文件：

- `code/gui/clim-esa/eval.lisp`：`eval-session-replay` 每条 entry 传自己的
  `:package`；包不存在则跳过并记 `:diverged (:reason :missing-package)`；返回
  `:status :ok|:partial`、`:failed`、`:skipped`、`:diverged`、`:truncated`；
  replay 条目也记 `:package`。
- `code/gui/clim-esa/platform-write.lisp`：`%child-replay-forms` 返回
  `(:package NAME :form TEXT)` 列表；`:replay-package` 保留一窗作兼容。
- `dev/eval-child.lisp`：`replay-child-forms` 逐条按 entry package 读入/求值，
  包缺失记 `:skipped`/`:missing-package`；仍接受旧纯字符串协议。
- `code/chat/harness/harness-tool-registration-platform.lisp`：
  `lisp-session-replay` 描述与输出加 package/`:skipped`/`:truncated`/分歧。
- `dev/probes/check-replay-package.lisp`（新建）。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`。
- `check-replay-package.lisp`：16/0（A/B 包定义在会话移到 CL-USER 后仍回各自包、
  包消失 `:partial`+`:skipped`+`:missing-package`、limit 2 时 `:truncated 2`、
  replay 失败进 `:diverged`、child 协议按 package 重放并让目标 form 看到两处定义）。
- `check-agent-session.lisp`：16/0（旧 session 行为未回归）。

未跑 / 遗留：

- 没有重启 image 后从磁盘 transcript 重放的人工试用（session 快照本身由 SP1 覆盖）。
- 旧 child 客户端不传 `:replay-forms` plist 的兼容路径只做了代码保留，没单独探针。
- U7–U8 未开工。

### U7（2026-12-06，同一窗口续）

改了哪些文件：

- `code/gui/clim-esa/image.lisp`：`write-core-metadata` 额外写
  `_eikonal-fasl/eikonal.core.meta.txt`（`format / source-hash /
  core-inputs-hash / core-built-dirty / built-at / git-head` 每行一项）；
  `%image-sha256` 只留 hex digest（旧值带 `  -` 尾巴，shell 无法直接比）。
- `dev/core-status.sh`（新建）：shell 侧算同一 git 内容哈希（`git ls-files` +
  `git hash-object` + `sha256sum`，去掉尾换行），读 meta.txt 判 core 新鲜；
  只打印一行原因、退出 0/1。
- `run.sh`：默认 core 且 meta.txt 存在时用 `dev/core-status.sh`，**不再恢复一次
  core 预检**；旧 core（只有 `.meta`）回退到原 `sbcl --core ... IMAGE-STATUS`。
- `dev/probes/check-core-precheck.sh`（新建）：fresh/hash 变/meta 缺失/core 缺失。

跑过：

- `make core`：7.2s，生成新 `:core-inputs-hash` 与 meta.txt。
- `check-core-precheck.sh`：8/0。
- `EIKONAL_RUN=0 ./run.sh --no-dev`（auto，fresh core）：**1.63s**；
  同一构建加 `--source`：**6.57s**。差的 4.9s 就是省掉的 core 恢复/预检。
- U7b GUI core spike：`EIKONAL_LAUNCH_CORE=1 sbcl --core … --load run.lisp`，
  20s 时间盒内窗口正常显示（`:shown`/`:exposed`），没有 `SDL_AtomicAdd`
  memory-fault，超时退出 124；日志在 `_eikonal-fasl/u7b-gui-core.log`。
  **没有**把 GUI core 接进 run.sh（作者决定前保持源码开窗），只记录可行。

未跑 / 遗留：

- GUI core 只做了 20s 时间盒 spike，没有交互/长时间稳定性验证，也没改
  `eikonal.clim`（按任务边界只读跨仓）。
- run.sh 的 clim mtime 检查仍在（core 含 clim fasl）；本片没把 clim 改成内容哈希。
- U8 未开工。

### U8（2026-12-06，同一窗口续）

改了哪些文件：

- `code/gui/clim-esa/platform-write.lisp`：`LOAD-RESTART-REQUIRED` 增加
  `:reason`（报告里说清为什么）；`%LOAD-FILE-CHECK-FORM` 新增语义检查：
  DEFGENERIC lambda list 与已加载 generic 不同、已绑定 DEFCONSTANT 的新字面值
  不同、DECLAIM 不在 `(:special :inline :ftype)` 白名单，都
  `:restart-required`；`LISP-COMPILE` 的 DEFGENERIC 也走同一检查。
  装载作用域放宽到 **eikonal 仓或工作区**（`PLATFORM-WORKSPACE-ROOT`，
  `EIKONAL_WORKSPACE` 可覆盖），与 `lisp-source` 一致。
- `code/gui/clim-esa/platform-self.lisp`：`PLATFORM-WORKSPACE-ROOT`。
- `code/gui/clim-esa/eval-agent.lisp`：`EVAL-COMPILE-FILE` 同样接受工作区。
- `code/gui/clim-esa/image.lisp`：删死代码 `%IMAGE-UNTRACKED-SOURCE-TEXT`。
- `code/chat/harness/harness-tool-registration-platform.lisp`：`lisp-load-file`
  描述写清工作区与三类 `:restart-required`。
- `dev/probes/check-image-semantics.lisp`（新建）。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：`BUILD-OK`。
- `check-image-semantics.lisp`：14/0（DEFGENERIC 变 lambda list 拒绝且旧
  lambda list 保留、lisp-compile 同拒；DEFCONSTANT 改字面值拒绝且值仍 1、同值
  可重装；`(declaim (optimize ...))` 拒绝而 `ftype` 可装；工作区文件可
  load/compile-file 且定义生效；死代码已删）。
- `check-image-drift` / `check-image-revert` / `check-image-stale` /
  `check-replay-package` 已在前几片跑过；U8 改的是装载前检查，不影响它们。

未跑 / 遗留：

- 没有在真窗口里让 agent 改 generic/constant/declaim（探针直接调用装载层）。
- DEFCONSTANT 只比较 `constantp` 的字面值；非字面 initializer 不做二次求值，
  可能漏报（安全侧：不误报）。
- DECLAIM 白名单偏保守（`optimize`/`declaration` 等也会被拒）；需要时按实测扩。
- 作用域选的是 (a) 放宽 `lisp-load` 到工作区；`lisp-source` 保持原样。两边的
  `EIKONAL_WORKSPACE` 语义与 `dev/bootstrap-body.lisp` 的 `*WORKSPACE*` 一致。
