# RG1 自修改注册表的快照与回滚

> 状态：`completed`（待效果确认）（2026-12-28 立案，同日实现；2026-12-30 核对 §7）。
> 来源：2026-12-28 对 eikonal 的 Lisp 特性利用审查。live image 的函数定义和泛型方法
> 已经能回滚，但 mode、command、hook、file-type 等注册副作用仍被文档标为“需重启”。
> 范围：给 selfmod 增加注册表状态快照；把若干权威注册表纳入 repair-attempt 的失败
> 回滚；在输出里准确报告恢复/未恢复的 provider。
> 不做：类/结构体/条件定义的热替换；ASDF unload；已打开缓冲区、已存在 mode 对象的
> 整体卸载；普通 `lisp-load` 的全量事务；把注册表状态持久化到磁盘；做一个通用插件
> 事务框架。
> 相关：[self-modification.md](../self-modification.md)、
> [selfmod/definition.lisp](../../code/selfmod/definition.lisp)、
> [selfmod/capability.lisp](../../code/selfmod/capability.lisp)、
> [selfmod/self-model.lisp](../../code/selfmod/self-model.lisp)、
> [mode.lisp](../../code/mode/mode.lisp)、[mode/hooks.lisp](../../code/mode/hooks.lisp)、
> [gui/clim-esa/base/command-source.lisp](../../code/gui/clim-esa/base/command-source.lisp)、
> [base/file-type.lisp](../../code/base/file-type.lisp)、
> [page/page-codec.lisp](../../code/page/page-codec.lisp)、
> [theme/theme.lisp](../../code/theme/theme.lisp)。

## 0. 一句话

把“定义回滚”扩展为“定义和它产生的运行时登记一起回滚”；只回滚 Lisp 全局注册表，
不假装能把已经依赖这些登记的对象也卸载掉。

## 1. 现状

### 1.1 已经有的

- `selfmod-snapshot-definition` 保存 symbol 的 fdefinition、`(setf name)` 和泛型方法；
- `selfmod-restore-definition` 按函数对象/方法对象身份恢复，能删掉快照后新增的方法；
- capability 注册表已有自己的 `selfmod-capability-snapshot` /
  `selfmod-restore-capabilities`；
- package load/unload 有一条事务路径，失败时恢复运行时包表、描述符和能力目录；
- `selfmod-definition-coverage` 已明确区分 `:function`、`:partial`、`:none`，
  见 [selfmod/definition.lisp](../../code/selfmod/definition.lisp)。

### 1.2 缺口

[self-modification.md](../self-modification.md) 的热更新覆盖表把
`defclass` / `defstruct` / `define-condition` 的布局以及 command/mode/hook/file-type
注册表副作用列为“需重启或走对应事务 API 后人工核对”。类布局继续要求重启是合理的；
注册表则不同：它们是运行时表，失败了通常可以按值恢复。

目前 `define-mode`、`define-command`、`define-hook`、`define-file-type` 等宏在求值时
会产生多个副作用：

- 插入 mode/hook/file-type 表项；
- 更新定义序、command metadata/source/visibility；
- 往命令表写按键绑定；
- 可能注册 page/form writer、document format、object kind 或 theme/face。

repair-attempt 在 probe 失败后能恢复旧函数定义，却不能把这些表项一并撤回。结果是
“函数已经恢复，但注册表里还留着半条扩展”或“旧注册被覆盖后无法找回”。

### 1.3 已有的可复用边界

- selfmod 是低层系统，不能反过来依赖 mode/document/editor；因此 provider 的实现必须
  由上层系统自己提供；
- provider 的 snapshot 是内存对象，不做跨重启持久化；
- 恢复是“表状态恢复”，不是“卸载代码”。ASDF 已加载的系统、编译后的调用者、已打开
  的缓冲区和已关联的 mode 对象都可能继续指向旧对象；
- 派生缓存（例如 fontconfig 路径缓存、document session 表、paint 缓存）不属于权威
  注册表；回滚它们没有意义，应该失效而不是快照。

## 2. 目标与非目标

### 2.1 目标

1. selfmod 提供稳定的 provider 接口，上层系统可以登记“哪些权威表需要快照/恢复”；
2. repair-attempt 在 live load 前捕获这些表，在 probe 失败时与函数定义一起恢复；
3. 恢复失败、provider 缺失、provider snapshot 失败都明确报告，不静默跳过；
4. `selfmod-definition-coverage` 的语义保持清楚，新增独立的注册表覆盖查询；
5. 先覆盖对热加载 mode/extension 最直接的两类状态：mode/hook 和 command/keybinding。

### 2.2 非目标

- 不尝试热替换类布局、结构体布局或条件类定义；这些仍然走 restart；
- 不实现 ASDF unload、包代码卸载或已打开缓冲区的模式切换回滚；
- 不把 capability registry、package transaction 已有的事务重新实现一遍；
- 不要求普通 `lisp-load` 默认拥有快照和回滚；第一批只接 repair-attempt；
- 不把每个 hash table 都当成注册表；派生缓存不是 provider；
- 不把恢复报告成“整个扩展已卸载”。

## 3. 目标设计

### 3.1 state provider

建议在 `eikonal.selfmod` 增加一组轻量的 provider 登记，而不是让 selfmod 了解所有上层
注册表的类。provider 至少包含：

```lisp
(defstruct selfmod-state-provider
  id          ; 稳定关键字或符号，例如 :mode-registry
  owner       ; 所属系统/包，用于诊断和卸载清理
  snapshot    ; 无参函数，返回本 provider 的状态值
  restore)    ; 接收 snapshot 值的函数
```

登记/注销用函数完成，重复登记同一 ID 时替换其函数并保留 ID（热重载不应制造两个
provider）。除这四个字段外，第一批不引入优先级、序列化或能力权限模型；如果恢复顺序
确实需要约束，用明确的登记顺序并在恢复时反向执行。

对外至少需要：

- `selfmod-register-state-provider`
- `selfmod-unregister-state-provider`
- `selfmod-state-provider` / `selfmod-state-provider-id` 等只读访问器
- `selfmod-snapshot-live-state`
- `selfmod-restore-live-state`

具体函数名可以在实现时按包边界调整，但“provider 失败不得静默”和“恢复结果可查询”
是硬要求。

### 3.2 快照对象与恢复语义

`selfmod-snapshot-live-state` 返回一个内存内的 snapshot 对象，至少带：

```text
generation / taken-at
ordered list of (provider-id . snapshot-value)
```

约束：

- 按当前登记顺序捕获；恢复按相反顺序，允许上层 provider 依赖后登记的 provider；
- provider 的 snapshot 失败时，整个 live-state snapshot 失败，不能“跳过这个 provider
  继续抓剩下的”；
- provider 的 restore 失败时，收集失败的 provider ID 和条件，继续尝试其他 provider；
  最终把每个 ID 的结果返回给修复工具，不用一个布尔值掩盖部分恢复；
- 恢复必须幂等：重复 restore 同一个 snapshot 不叠加条目；
- 恢复只改表，不调用 `find-mode`/打开文件/切换缓冲区等有再入副作用的操作；需要额外
  清理的下游消费者由调用方明确处理；
- 不保证跨线程隔离。registry 的 snapshot/restore 必须在对应 registry 自己的锁或安全
  点上运行；本任务不承诺多 provider 的原子提交。

### 3.3 provider 候选

只纳入权威注册状态，不纳入派生缓存。建议分批：

| 批次 | provider | 主要状态 |
| :--- | :--- | :--- |
| 1 | mode registry | `*modes*`、mode 定义序；删除/替换后的查找结果 |
| 1 | hook registry | `*hooks*` 的全局条目、hook 对象里的 entries；不抓 buffer-local 层 |
| 1 | command/keybinding | `*command-metadata*`、`*command-sources*`、`*command-visibility*`、命令表和按键绑定 |
| 2 | file type / document format | file-name/file-type/interpreter 表、document format 表 |
| 2 | page / document registries | block page form writers、page element normalizers、page definitions/commands |
| 2 | document object registry | object kind 的 documentation 与 capabilities、inline resolvers |
| 3 | theme / face | theme 与 face 表；如果作者认为主题热加载不值得，可单列决定 |

`define-mode` 会通过 `INSTALL-MODE-KEYS` 写按键表，所以如果第一批只回滚 mode 对象而
不回滚按键，会留下无法解释的键位。command/keybinding provider 必须和 mode provider
一起纳入第一批，或者 mode provider 明确把自己的按键写入作为同一快照的一部分。

capability registry 已经有自己的 snapshot/restore。可以让它作为一个 provider 暴露，
也可以继续由 package transaction 管；在 task 实现前先写明选择，避免同一状态被两个
事务各回滚一次。

### 3.4 与 repair-attempt 的接线

当前 repair-attempt 在 `snapshot-definition` 为真、form 有 name 且不是 dry-run 时捕获
定义快照。注册表副作用不一定对应一个可恢复的 `DEF*` 名字，因此不能沿用“有 name 才
抓”的条件。

建议：

- 只要这次 patch 会 live load（不只是改源码），在 load 前捕获 live-state snapshot；
- definition snapshot 继续按现有规则捕获；两者独立保存，源码恢复失败时仍可恢复表状态；
- probe 失败时先执行现有 source/definition 回滚，再恢复 registry state；各层结果分别
  报告，不能因为定义恢复成功就声称注册表也恢复；
- 在结果文本中增加类似：

```text
REGISTRY COVERAGE: :RESTORED / :PARTIAL / :FAILED / :NOT-CAPTURED
REGISTRY PROVIDERS: mode :restored, hook :failed (condition), command :restored
```

- 现有 `selfmod-definition-coverage` 不改义；增加独立的
  `selfmod-state-coverage` / provider 摘要给 agent 和 `lisp-inspect` 使用；
- dry-run、只改源码不 load、或者 load 在快照前已明确拒绝的情况不捕获。

### 3.5 与普通 load 的边界

第一批只把 snapshot 接到 repair-attempt。普通 `lisp-load`、`lisp-source` 的
`compile-load` 等如果也想要失败回滚，需要单独定义“它们是否应该在成功时留下快照、
失败时是否恢复”的产品语义。把普通 load 默认变成事务会改变现有热开发行为，不在本任务
中顺手做。

## 4. 切片

### RG1.0 provider 框架

- 增加 provider 结构、登记/注销、snapshot/restore 对象和只读查询；
- 定义 provider 失败/顺序/重复加载的测试探针；
- 先不接任何业务注册表，用一个临时测试 provider 验证反向恢复和失败聚合。

### RG1.1 mode + hook + command/keybinding

- 让 mode registry、hook registry 和 command metadata/keybinding 提供 snapshot/restore；
- 接 repair-attempt 的 live load 快照；
- 加失败注入：定义带按键和钩子的临时 mode，probe 失败后检查 mode 表、定义序、
  hook 条目和按键表全部回到原状；
- 检查重复 load 一个定义时 provider 不重复登记、旧键位不残留。

### RG1.2 file type / document format / page / object

- 纳入文件类型和文档格式表、page writer/normalizer/定义表、object kind/document
  resolver 等；
- 每个 provider 写清“哪些值被深拷贝、哪些对象按身份保存”；
- 不抓派生缓存和按 buffer 分配的对象。

### RG1.3 repair 输出与覆盖率

- 扩展 repair-attempt 的返回文本，区分定义恢复和注册表恢复；
- `lisp-inspect`/self model 能列出已登记的 provider 和快照能力；
- 更新 self-modification 的覆盖表和 definition coverage 注释；
- 保留类布局/结构体/条件和 ASDF unload 的 restart 边界，不把恢复文案写成全部可热回滚。

### RG1.4 可选：theme/face 或其它 provider

按作者是否需要热改主题决定；不做“以后可能用”的抽象。

建议顺序：RG1.0 → RG1.1 → RG1.2 → RG1.3；RG1.4 按需。

## 5. 实现与验证记录

### 5.1 provider 框架

- 新增 `code/selfmod/state.lisp`：`selfmod-register-state-provider` /
  `selfmod-unregister-state-provider` / `selfmod-list-state-providers`，provider 是
  轻量结构（id/owner/snapshot/restore），重复登记同 id 原位替换。
- `selfmod-snapshot-live-state` 按登记顺序抓取 `(id . value)`，任一 provider 抓取失败
  整体发 `selfmod-state-snapshot-error`（带 provider id 和原因），不返回半截快照。
- `selfmod-restore-live-state` 按登记逆序恢复；单个 provider 失败/缺失不中断其余恢复，
  返回 `(:status :complete/:partial/:failed :providers ((:id … :status :restored/:failed/
  :missing-provider …)))`；`selfmod-state-coverage` 映射为
  `:RESTORED` / `:PARTIAL` / `:FAILED` / `:NOT-CAPTURED`。

### 5.2 已注册 provider（注册顺序）

| provider id | 回调系统 | 快照内容 |
| :--- | :--- | :--- |
| `:mode-registry` | `eikonal.base` | `*modes*`、`*mode-definition-counter*`、每个 mode 对象的绑定槽位（防原位 reinitialize 残留） |
| `:hook-registry` | `eikonal.base` | `*hooks*`、每个 hook 的 documentation 与 signature、全局 entries；不抓 buffer-local |
| `:file-type-registry` | `eikonal.base` | file-name / file-type / interpreter 三张关联表 |
| `:document-format-registry` | `eikonal.base` | `*document-formats*` 与 `*file-formats*` |
| `:page-registry` | `eikonal.base` | block page form writer、page element normalizer、page definitions、page commands |
| `:document-object-registry` | `eikonal.base` | registered object kinds、kind documentation 与 capabilities、inline resolvers |
| `:command-registry` | `eikonal.editor.base` | command sources/visibility/metadata、CLIM command table 注册表、每张表的 commands/line-names/menu/inherit-from/inherit-menu/keystroke |

恢复顺序是上表逆序（`command-registry` 最先恢复）；`extension-points` 新增
`:state-providers`，`self` 快照带 provider 数量，extension-points 文本逐项列出。
能力目录和 package transaction 仍由各自事务负责，不重复注册。

### 5.3 repair-attempt 接线

- `%patch-form-source` 在 live load 前调用 `selfmod-snapshot-live-state`；
  dry-run/不 load 不抓；快照失败在改源码前终止（输出 `PATCH FAILED`）。
- 探针失败时先恢复 source/definition，再单独恢复 registry，并分别输出
  `DEFINITION COVERAGE` 与 `REGISTRY COVERAGE` / `REGISTRY PROVIDERS`；load 失败也
  恢复已发生的注册表副作用。
- snapshot/failure 注入：provider snapshot 失败、provider restore 失败、缺失 provider、
  真实注册表注入（mode/hook/file-type/object-kind/resolver/command metadata/keybinding）
  后探针红、重复 restore 幂等。

### 5.4 验证

```text
dev/probes/check-registry-state.lisp                 RG1 24/24 通过
dev/probes/check-repair-attempt.lisp                 21/21 通过
dev/probes/check-self-modification.lisp              SE1 42/0 通过
make test                                            @@@ 核心检查合计 = 388，失败 = 0
```

输出片段：

```text
REGISTRY COVERAGE: :RESTORED
REGISTRY PROVIDERS: command-registry :restored, document-object-registry :restored, ...
```

### 5.5 仍未覆盖（保持 restart / 事务边界）

- `defclass` / `defstruct` / `define-condition` 的类布局、ASDF unload、已打开缓冲区和
  已存在的 mode 实例的整对象卸载；provider 只恢复表状态与已登记 mode 对象槽位。
- capability registry、package transaction 自己的表仍走各自事务 API。
- 普通 `lisp-load` / `compile-load` 不默认抓快照，只在 `repair-attempt` 失败回滚接入。

## 6. 验收口径

- provider 的 snapshot 失败、restore 失败、缺失 provider 都有结构化结果，不静默；
- 失败的 repair-attempt 不会留下半注册的 mode/hook/command/keybinding；
- 成功恢复不会改变已明确要求的非目标：类布局、ASDF 系统、已打开缓冲区；
- 重复 load/rollback 幂等，注册表没有重复条目或陈旧键位；
- 快照对象不跨重启持久化，包含对象时按身份恢复，不尝试反序列化函数；
- `make test` 和相关探针通过；真实集成路径按项目规则做离屏或真实窗口证据；
- self-modification 文档与实际覆盖一致，明确写出哪些状态仍需 restart。

## 7. 已决与剩余待确认

实施前的四个问题已按 §5 实施记录收口，当前无新增待作者确认的设计项：

- provider 公共接口用轻量结构与函数登记（`selfmod-register-state-provider` 等），
  不引入 CLOS 泛型；selfmod 不依赖上层系统（§5.1）。
- 普通 `lisp-load` / `compile-load` 不默认抓快照，也不在本任务增加可选回滚模式；
  只把 snapshot 接到 `repair-attempt`（§3.5、§5.5）。
- command table 不按表重建：保留表对象身份，commands/line-names 条目复制后回填，
  menu/inherit 列表拷贝，keystroke 按菜单项身份恢复（§5.2；实现见
  `code/gui/clim-esa/base/command-state.lisp`）。
- 已打开缓冲区和旧 mode 实例不卸载，也不增加下游修复协议；只恢复表状态与已登记
  mode 对象槽位，保持 restart 边界（§2.2、§5.5）。
