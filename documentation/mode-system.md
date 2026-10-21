# 模式系统（mode）：设计

> 2026-10-21。这份文档只讲**模式系统本身**：对象模型、定义形式、每缓冲区状态、组合规则、
> 生命周期、自省。**不含** M-x 的命令发现/排序（那是命令层的事），也不含语法/缩进协议的
> 具体内容（§6 只说接口该放在哪）。

## 0. 一句话

**模式名 = 类名 = 变量名。类给行为，实例给身份，state 给每缓冲区数据，registry 给管理，
priority 给确定的组合顺序。**

## 1. 现状：六条硬限制

模式层是 2026-09-28 加进来的（`78a5b95`），2026-10-20 扩成现在这样（`1419263`）。它解决了
"语言中立、可枚举、可热重载"，但**模式仍然只是一个配置容器**：

| 现象 | 代价 | 位置 |
| --- | --- | --- |
| `define-mode` 固定实例化 `mode`，没有 `:class` | 不能 `defmethod` 到具体模式，模式不能拥有行为 | `code/base/mode.lisp` 的模式类与展开 |
| `define-mode` 的 body 在**加载时**跑 | 没有每缓冲区初始化点，只能绕道 mode-hook | 同上，body 拼在 `register-mode` 之后 |
| 每缓冲区状态只能塞进 `editor-variable` | 无类型、无创建/销毁时机，重载后是旧数据 | `code/base/mode.lisp` 的变量查找链 |
| `:parent` 只用于变量继承 | 与命令表/视图的继承完全脱节，派生模式要重复声明 | `mode-variable` 是唯一读 `mode-parent` 的地方 |
| minor 的顺序是"最近开启的在前" | 同一个键谁赢取决于开关顺序，不可复现 | `active-minor-modes` / `all-active-modes` |
| `:view-maker` 是一个函数对象 | 注册表里看不出它是什么，不能特化、不能列出 | `code/gui/clim-esa/base/mode.lisp` 的 `make-view-for-buffer` |

**不打算推翻的三样**（这是比 Lem 和 Emacs 都强的地方）：

1. 注册表 + 定义来源 + 重名 warning（`register-mode` / `unregister-mode` / `find-mode`）；
2. 热重载保对象身份（`%ensure-mode-instance` 就地 `reinitialize-instance`）；
3. 扩展生命周期（`retire-extension` 撤模式、文件类型、钩子）。

## 2. 对象模型：一个名字，三个命名空间

```lisp
(define-mode lisp-mode (:parent prog-mode) ...)

;; 展开出三样东西：
(defclass lisp-mode (prog-mode) (...))                     ; 类   = 行为
(defparameter lisp-mode (make-instance 'lisp-mode ...))    ; 实例 = 身份
(register-mode lisp-mode)                                  ; 注册 = 管理
```

Lisp 的变量命名空间、类命名空间互不冲突，所以一个符号可以同时是模式变量与模式类。

| 东西 | 负责 | 谁读它 |
| --- | --- | --- |
| 类 | `defmethod` 特化、额外槽、类型判断 | 方法分派、`describe-mode` |
| 实例 | 注册表键、缓冲区里的指针、文件类型关联 | `find-mode`、`set-buffer-mode` |
| 类符号 | 父模式的超类 | `defclass` |

**为什么不用 Lem 的"类即身份"**：那样重载一个模式等于重定义类，注册表、文件类型关联、
缓冲区里的指针都要跟着换。这里身份仍是实例，类只提供行为，热重载的语义不受影响。

## 3. 定义形式

### 3.1 选项

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `:parent` | nil | 父模式。**字面符号**时同时是超类；表达式时只继承变量（见 3.3） |
| `:description` | nil | 给人看的长名 |
| `:priority` | 0 | 同类模式内的顺序，越大越靠前（§5） |
| `:lighter` | nil | 模式行短名；nil 表示不显示 |
| `:command-table` | nil | 命令表指称（符号/字符串/表对象） |
| `:state-class` | nil | 每缓冲区状态类，nil 表示这个模式没有状态（§4） |
| `:view-class` | nil | 显示这个模式用哪个视图类；`:view-maker` 的声明式替代（两者都给时 maker 优先） |
| `:analyzer-class` | nil | 这个模式的缓冲区用哪个分析器类；不给就用基础分析器 |
| `:comment-syntax` | nil | 行注释前缀（字符串，如 `";; "`、`"# "`）；不给就用 `";; "` |
| `:keys` | nil | `((command gestures)...)`；`gestures` 是手势表（见下），落进 `:command-table` |
| `:slots` | nil | 模式级全局槽（可选，v1 不做；需要时再定） |

命名约定（由宏自动生成，不要手写）：

* 类名：模式名本身；
* 状态类：`<mode>-state`（只是约定，`:state-class` 仍要显式给）；
* 钩子：`<mode>-hook`、`<mode>-leave-hook`、`<mode>-enable-hook`、`<mode>-disable-hook`。

### 3.2 目标展开

```lisp
(define-mode lisp-mode
    (:parent prog-mode
     :description "Lisp"
     :priority 10
     :lighter "Lisp"
     :command-table 'lisp-table
     :state-class lisp-mode-state
     :keys ((com-newline-and-indent ((#\Return :control)))
            (com-save-buffer        ((#\x :control) (#\s :control)))))
  ;; body 照旧：加载时跑，通常是额外绑键或注册东西
  (bind-key 'lisp-table '(#\c :control) 'com-eval-defun))
```

```lisp
(progn
  (defclass lisp-mode (prog-mode) ())
  (define-hook lisp-mode-hook :documentation "Lisp 的钩子（进入/切换时跑，参数是缓冲区）。")
  (defparameter lisp-mode
    (%ensure-mode-instance
     'lisp-mode "lisp-mode"
     :name "lisp-mode" :description "Lisp" :parent prog-mode
     :priority 10 :lighter "Lisp" :command-table 'lisp-table
     :state-class 'lisp-mode-state
     :hook 'lisp-mode-hook
     :source (definition-source)))
  (register-mode lisp-mode)
  ;; :keys —— 命令在前，手势表照抄 TBL:SET-KEY 的第三参数
  (tbl:set-key 'com-newline-and-indent 'lisp-table '((#\Return :control)))
  (tbl:set-key 'com-save-buffer 'lisp-table '((#\x :control) (#\s :control)))
  ;; body
  (bind-key 'lisp-table '(#\c :control) 'com-eval-defun))
```

要点：

* **body 语义不变**：加载时执行。每缓冲区初始化是 `mode-enter`（§4），文档和
  `describe-mode` 都要说清楚，否则扩展作者会把它当 Emacs 的模式函数用。
* `:keys` 只是把"往命令表绑键"从 body 里提出来，好处是 `describe-mode` 能列出、审计能检查。
  `gestures` 照抄 `TBL:SET-KEY` 的第三参数：一个手势表，单键是 `((#\Return :control))`，
  两键序列是 `((#\x :control) (#\s :control))`。body 保留为逃生口。
* 已经存在的 `define-mode` 调用一行不用改。

### 3.3 `:parent` 的两种形态

* **字面变量名**（`prog-mode`，不加引号）：父模式的类就是超类，**类继承与变量继承合一**。
  要求父模式在本文件之前定义（现在也要求，只是从"实例要存在"变成"类要存在"）。
* **表达式**（`(find-mode "prog")`）：宏展开期拿不到类，超类退回 `mode`；`:parent` 仍被
  求值、用于变量查找。`describe-mode` 要标出"这个模式的类继承没有跟上父模式"。

**不要**给 `:parent` 一个求值成**符号或字符串**的形式（`'prog-mode`、`"prog"`）：宏展开期
拿到的是变量名、没问题，但运行期 `:parent` 的值必须是模式**对象**，否则变量查找会在
`mode-variables` 上出错（那个访问器只对模式对象有方法）。审计要报这种情况。

## 4. 每缓冲区状态

### 4.1 类与泛型

```lisp
(defclass mode-state ()
  ((%mode   :initarg :mode   :reader state-mode)
   (%buffer :initarg :buffer :reader state-buffer)))

(defgeneric make-mode-state (mode buffer))
(defgeneric mode-enter (mode buffer state))
(defgeneric mode-leave (mode buffer state))

(defmethod make-mode-state ((mode mode) buffer)
  (let ((class (mode-state-class mode)))
    (when class
      (make-instance class :mode mode :buffer buffer))))

(defmethod mode-enter ((mode mode) buffer state) nil)
(defmethod mode-leave ((mode mode) buffer state) nil)
```

模式作者只写：

```lisp
(defclass lisp-mode-state (mode-state)
  ((cache :initform (make-hash-table) :reader lisp-mode-cache)))

(defmethod mode-enter ((mode lisp-mode) buffer state)
  (setf (gethash buffer (lisp-mode-cache state)) (make-parse-state buffer)))
```

### 4.2 状态存在哪

* **major 与局部 minor**：存在缓冲区上，按模式对象索引（`mode-mixin` 加一张 alist）。
* **global minor**：不按缓冲区存；它的状态归模式对象自己（实例槽或全局变量）。理由：
  global minor 对所有缓冲区生效，每缓冲区一份既贵又容易忘记清理。
* **配置 vs 状态**：缩进宽度这类用户可改的继续走 `editor-variable`；解析缓存、overlay
  集合这类运行时数据进 `mode-state`。两者的区别写进文档：变量可以被用户 `setf`，state
  不行。

### 4.3 生命周期

`set-buffer-mode` 的目标时序：

```
旧模式： mode-leave(mode, buffer, state) → leave-hook → 丢弃 state
换指针： buffer-mode := new-mode；失效命令表缓存
新模式： state := make-mode-state → mode-enter → mode-hook
视图：   每个显示该缓冲区的窗格重建视图（沿用现有逻辑）
```

开关 minor：

```
enable：  state := make-mode-state → mode-enter → enable-hook → mode-hook
disable： mode-leave → disable-hook → mode-hook → 丢弃 state
```

错误策略：每一步都用自己的 `handler-case` 包住，出错只 `display-message`，不打断命令循环。
`make-mode-state` 失败时 state 置 NIL，后续 `mode-enter` 仍被调用（参数是 NIL），模式照样
切换——编辑器不能因为一个扩展的状态类坏了就切不动模式。

热重载：类重定义后，已有实例由 MOP 自动更新；`%ensure-mode-instance` 仍是
`reinitialize-instance`，缓冲区里的指针不变。state 实例同理（类重定义即升级）。

### 4.4 切模式时缓冲区自己的变量

**保留**（当前行为）：用户用 `(setf (editor-variable ...))` 设过的值压过模式默认值，切模式
不冲掉。这与 Emacs 的 `kill-all-local-variables` 相反，是有意的：用户改过的设置不该因为
切一下模式就丢。

代价是两个模式共用同一个变量名时，旧值会"串味"。**结论**：模式自己的运行时数据不许放进
`editor-variable`（那只放用户可配置项），这条写进规范；将来若真的需要隔离，再加
`:reset-variables` 之类的声明，而不是改成默认清空。

## 5. 组合规则

### 5.1 只有一份活动模式表

所有消费者都用同一个函数：

```lisp
(defun active-modes (buffer)
  (append (order-modes (buffer-minor-modes buffer))
          (let ((major (buffer-mode buffer))) (and major (list major)))
          (order-modes *global-minor-modes*)))

(defun order-modes (modes)
  (stable-sort (copy-list modes)
               (lambda (a b)
                 (let ((pa (mode-priority a)) (pb (mode-priority b)))
                   (or (> pa pb)
                       (and (= pa pb)
                            (< (mode-definition-order a)
                               (mode-definition-order b))))))))
```

* **类别顺序固定**：局部 minor → major → global minor。和 Emacs / Lem 一致：minor 的键表
  永远在 major 前面，这是"临时叠加层"的语义。
* **同类内**：priority 降序，同分按**定义顺序**（不是开启顺序）。定义顺序由 `register-mode`
  时发的一个递增计数器给。
* `mode-definition-order` 是实例槽，`register-mode` 首次登记时赋，重载不变。

### 5.2 消费者

| 消费者 | 顺序来源 | 备注 |
| --- | --- | --- |
| 命令表叠加 | `active-modes` | 见 `effective-command-table` |
| 变量查找 | 缓冲区 → major（父链）→ 局部 minor → global minor → 全局 → 默认 | 见 `editor-variable` |
| 每缓冲区状态 | 每个模式各一份，不排序 | major 与局部 minor |
| 模式行 | `active-modes` 顺序，取 `:lighter` 或名字 | major 的 `lighter` 通常不显示，由 `view-name` 负责 |
| 钩子 | 生命周期绑定，不参与 priority | `run-hook-for-buffer` |

## 6. 视图与分析器

`view-maker` 从函数槽改成泛型，视图因此也是"可特化的类型"：

```lisp
(defgeneric make-mode-view (mode buffer)
  (:method ((mode mode) buffer)
    (let ((class (mode-view-class mode)))
      (if class
          (make-instance class :buffer buffer)
          (make-instance 'fundamental-view :buffer buffer)))))
```

* `:view-class` 是声明式写法；`make-mode-view` 的 `:around`/`:after` 留给需要装饰视图的扩展。
* `:view-maker` 保留，行为不变，标记 deprecated；`describe-mode` 要提示"这个模式还在用函数"。
* 分析器：`EIKONAL.SYNTAX.FUNDAMENTAL:MAKE-MODE-ANALYZER` 按模式分派（视图初始化时调用），
  `:ANALYZER-CLASS` 是声明式写法；默认是基础分析器。
* 注释：`:COMMENT-SYNTAX` 是**有消费者的**——GUI 的 `com-comment-line` / `com-uncomment-line`
  （`M-;` / `C-M-;`）用 `BASE:BUFFER-COMMENT-SYNTAX` 取前缀，再调 `TEXT.EDITING` 的
  `COMMENT` / `UNCOMMENT`。
* 缩进：扩展点是 `BASE:MODE-INDENT-LINE` 泛型（模式是类，直接 `DEFMETHOD`），默认把
  当前行对齐**上一个非空行**。消费者是 GUI 的 `com-indent-line`（`TAB`）。**词法类别**
  （按语法类别走 word motion）还没做：它要改 `text.editing` 的运动协议，先等真实需求。

## 7. 自省与审计

模式系统必须能解释自己：

* `describe-mode`（新命令）：类、来源、父链、priority、lighter、state 类、命令表的
  **实际顺序**、开着的 minor、几个关键变量解析后的值、钩子。
* `mode-summary`：返回 plist，给审计和程序用，`describe-mode` 只是它的一个渲染。
* `dev/audits/check-modes.lisp`：
  * 没有来源的模式；
  * `:parent` 是符号但类不存在（类继承退化）；
  * 同一类别里 priority 相同、定义了同一个命令表的两个模式（冲突提示）；
  * `:state-class` 不是 `mode-state` 的子类；
  * `:view-class` 解析不到；
  * 模式名与 `mode` / `minor-mode` / `global-minor-mode` 重名。

**规则：给模式加的每一个槽，都必须至少被 `describe-mode` 或审计消费。** 没有读者的元数据
不写——Lem 的 `mode-commands`（只写不读）就是反例。

## 8. 迁移

| 步骤 | 改动 | 兼容性 | 验收 |
| --- | --- | --- | --- |
| 一 ✅ 2026-10-21 | 每个模式生成类；`:parent` 符号 → 超类；`:priority` / `:lighter`；`active-modes` 统一；`describe-mode` | 现有 `define-mode` 调用不改；父模式需先定义 | `dev/audits/check-modes.lisp` 通过（当时 29 项）；`check-all.sh` 绿 |
| 二 ✅ 2026-10-21 | `mode-state` + `mode-enter/leave`；重写 `set-buffer-mode` 时序（`:keys` 暂缓，见 §12） | `:state-class` 缺省为 NIL，行为不变 | `check-modes.lisp` 通过 |
| 三 ◐ 2026-10-21 | `make-mode-view` / `make-mode-analyzer` 泛型、`:view-class` / `:analyzer-class` / `:comment-syntax` / `:keys` / 缩进已落地；词法类别未做 | `:view-maker` 保留且优先 | `check-modes.lisp` 64 项通过 |

## 9. 不做

* 命令发现、M-x 排序、操作目录（另立设计）；
* 动态合成类（Lem 的 `ensure-class` 那套）；
* 对任意函数做 advice；
* 每缓冲区符号值（Emacs 的 buffer-local）——显式 `mode-state` 替代；
* 把闭包塞进模式对象当配置——一切进槽。

## 10. 验收

1. 加一门语言只写扩展文件，核心零改动；
2. `describe-mode` 能完整解释一个模式；
3. 两个 minor 抢键的结果与开启顺序无关；
4. 热重载后缓冲区里仍是同一个模式对象，state 仍在；
5. 现有测试与 `tools/check-style.py` 全绿。

## 11. 开放问题

* `:slots`（模式级全局槽）要不要做？多数模式不需要，但 `global-minor-mode` 可能需要。
* global minor 的每缓冲区状态是否要"首次访问时懒创建"？
* `:keys` 是否加字符串语法（`"C-c C-c"`）？目前只有 `gesture-name`（格式化），没有解析器。
* 切模式时 `editor-variable` 的保留策略要不要做成可声明（见 §4.4）。

## 12. 实现状态

**第一步已落地（2026-10-21）**：

* `code/base/mode.lisp`：`mode` 加 `%priority` / `%lighter` / `%definition-order` 三个槽；
  `%expand-mode-definition` 先 `defclass` 再建实例，类名 = 模式名，`:parent` 字面变量名即超类；
  `register-mode` 首次登记时发定义序；`active-minor-modes` / `all-active-modes` 改走
  `order-modes`（priority 降序、定义序兜底）。
* `code/base/packages.lisp`：导出 `mode-priority` / `mode-lighter` / `mode-definition-order` /
  `mode-summary` / `mode-summary-string`。
* `code/gui/clim-esa/mode.lisp`：新增 `com-describe-mode`（一行摘要）。
* `dev/audits/check-modes.lisp`：29 项断言，`sbcl --non-interactive --load check-modes.lisp`。

**第二步已落地（2026-10-21）**：

* `mode` 加 `%state-class` 槽；`mode-state` 基类（`state-mode` / `state-buffer`）；
  `make-mode-state` / `mode-enter` / `mode-leave` 三个泛型，默认实现是「无状态、什么都不做」。
* `mode-mixin` 加 `%mode-states`（`(模式 . 状态)` 的 alist）；`buffer-mode-state` 读写，
  非标准缓冲区返回 NIL。
* `enter-mode` / `leave-mode` / `drop-mode-state` 是生命周期原语；`set-buffer-mode` 的顺序是
  `MODE-LEAVE` → 离开钩子 → 丢状态 → 换指针 → `MODE-ENTER` → 模式钩子 → 重建视图；
  minor 开关同顺序（关掉时状态留到钩子跑完）。
* 生命周期错误不打断切换：`*mode-error-reporter*`（默认 `WARN`），命令循环把它绑到
  `mini:display-message`。
* `dev/audits/check-modes.lisp` 扩到 44 项（含状态创建/清理、minor 状态、清成 NIL、
  `MODE-ENTER` 报错不阻止切换）。

**第三步（部分，2026-10-21）**：

* `mode` 加 `%view-class` / `%key-bindings`；`define-mode` 接受 `:view-class` 与 `:keys`。
* `EIKONAL.EDITOR.BASE:MAKE-MODE-VIEW` 是泛型：`:VIEW-MAKER`（逃生口，优先）> `:VIEW-CLASS`
  > fundamental 视图；`make-view-for-buffer` 改为先问模式，再问这个方法。
* `:KEYS` 的落表走安装器钩子：base 定义 `INSTALL-MODE-KEYS-HOOK` 与 `INSTALL-MODE-KEYS`，
  GUI 挂 `INSTALL-MODE-KEY-BINDINGS`（用 `TBL:SET-KEY` 写进 `:COMMAND-TABLE`）；GUI 加载时
  还会补一遍已登记的模式。`:KEYS` 没给 `:COMMAND-TABLE` 时在宏展开期报错。
* `check-modes.lisp` 扩到 51 项（视图类、maker 优先、`:KEYS` 落表与展开期校验）。
* 分析器：`mode` 加 `%analyzer-class`，`define-mode` 接受 `:analyzer-class`；
  `EIKONAL.SYNTAX.FUNDAMENTAL:MAKE-MODE-ANALYZER` 按模式分派（默认用声明的类或基础分析器），
  视图初始化时调用它。`check-modes.lisp` 扩到 54 项。

* 注释：`mode` 加 `%comment-syntax`，`define-mode` 接受 `:comment-syntax`；`buffer-comment-syntax`
  取前缀；GUI 新增 `com-comment-line` / `com-uncomment-line`（`M-;` / `C-M-;`，文件
  `comment-commands.lisp`）。`TEXT.EDITING` 的 `UNCOMMENT` 改为接受 `:comment-syntax`；
  顺带修了 `COMMENT` 行注释方法的特化：光标参数写 `T` 会被块注释那条 `(C:CURSOR, T)`
  盖住（先比第一个参数），改成 `C:CURSOR` 才对。`check-modes.lisp` 扩到 60 项。

* 缩进：`BASE:MODE-INDENT-LINE` 泛型（默认对齐上一非空行；`null` 模式也走默认），
  GUI 新增 `com-indent-line` 绑到 `TAB`（字符与 `:TAB` 键名两种手势，文件
  `indent-commands.lisp`）。`check-modes.lisp` 扩到 64 项。

**还没做**：词法类别（按语法类别走 word motion）——要改 `text.editing` 的运动协议，
等真实需求。前两步
保持向后兼容：所有现有 `define-mode` 调用不用改，`read-only-mode` / `chat-input-mode`
现在也各有一个同名类。

已知边界：`describe-mode` 目前只打一行（迷你缓冲只有一行）；完整字段用 `mode-summary`。
