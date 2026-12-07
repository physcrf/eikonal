# KN1 · 按键表收敛：一个规范事件、一张名字表、一个描述函数（in-progress）

> 状态：**completed**（2026-12-07；K0–K4 全部落地）。
> 来源：作者 2026-12-07「为什么没有显示成 `C-@` 没有绑定，而是 `C-2`？很多和 shift 键
> 相关的按键都有这个问题」→ 追问「按键表设计再仔细思考一下，能否尽量统一，可参考
> emacs 的设计」。
> 相关：[CM1-caret-motion.md](CM1-caret-motion.md)（同一次「统一深层结构」的收敛线，
> 但 CM1 只碰 `code/gui/clim-esa`，本文跨 `eikonal` / `eikonal.clim` 两仓）、
> [../interaction-state.md](../interaction-state.md)（键盘路由一节）。
> 跨仓：K0 已改 `eikonal.clim`（`standard-keys.lisp`、`tests/keyboard.lisp`、
> `eikonal.clim.asd`），eikonal 侧改动与它的 pin 联动见 V3
> （[V-review-followup.md](V-review-followup.md)）。

## 0. 问题

作者按 `C-S-2`，迷你缓冲报 **`C-2 is not bound`** —— 一个他没有按过的键名；并指出
「很多和 shift 键相关的按键都有这个问题」。

排查下来不是拼字符串写错，而是**同一个键的「长什么样」被五个地方各自回答一次**，
而它们给的答案可以不同。更深一层：Emacs 在**入口**把按键事件规范化成一种形状，之后
匹配、显示、帮助全读那一个答案；我们在**出口**各自兜底，于是每一处都要重新猜一次
「这个事件到底算哪个键」。

## 1. 现状证据（2026-12-07 读码 + Emacs 实测）

### 1.1 五处判断点

| 决定点 | 位置 | 决定什么 |
| :--- | :--- | :--- |
| 后端补字符 | `eikonal.clim/backends/sdl2/keyboard.lisp:165-181` | 事件有没有 `character`（命令修饰键按住时靠 `find-keysym-character` 现算） |
| 匹配 | `eikonal.clim/toolkits/clim/extended-input/gestures.lisp:306-329` | `(or character key-name)` 选名字空间；Shift 清不清；**两遍匹配** |
| 未绑定消息 | `esclados/utilities/gesture-name.lisp:15-59` | `(and shifted-p (graphic-char-p character))` 再决定一次 |
| 帮助页 | `code/gui/clim-esa/help-keys.lisp:73-93` | 又一遍 `(and char (graphic-char-p char))`，自带修饰键列表 |
| M-x 短名 | `code/gui/clim-esa/extended-command.lisp:103-135` | 第四遍，连连接符都自己定 |

后果：同一把键能出现 `C-M-S-x` / `M-C-S-x` / `C-S-2` / `C-2` 四种写法。

### 1.2 名字表也是散的

| 表 | 位置 | 内容 |
| :--- | :--- | :--- |
| `+help-key-name-strings+` | `help-keys.lisp:17-28` | RET ESC TAB BS DEL SPC `<left>` … |
| `+command-gesture-names+` | `extended-command.lisp:91-101` | 同上再抄一遍 |
| `+help-gesture-name-strings+` | `help-keys.lisp:9-15` | 鼠标手势（另一类，应保留） |
| 修饰键名 ×2 | `help-keys.lisp:52-58`、`extended-command.lisp:103-105` | 两份 |
| 修饰键序 ×4 | 上述两处 + `gesture-name.lisp:20-26` + `help-keys.lisp:85` | 四份 |

### 1.3 Emacs 的对照（本机实测，2026-12-07）

```
(key-description (kbd "S-C-M-a"))  ⇒ "C-M-S-a"       ; 修饰键顺序固定
(key-description [?\S-\t])         ⇒ "S-TAB"         ; 命名键 + S- 前缀
(key-description [C-kp-enter])     ⇒ "C-<kp-enter>"
(function-key-map [kp-enter])      ⇒ [13]            ; 键名在查表前被解码成 Return 字符
(kbd "C-S-2")                      ⇒ #\2 + control|shift
(kbd "C-@")                        ⇒ #\NUL
```

三件套：**规范事件**（一个字符，或一个符号；修饰位单独挂）、**解码层**
（`function-key-map` / `input-decode-map`，在查绑定前归一）、**描述层**
（一个 `key-description`，反方向一个 `kbd`，27 起还有 `key-valid-p`）。

关键在第 2 件：**所以 Emacs 不需要「匹配两遍」**。今天的第二遍
（`gestures.lisp:321-329`）是在查表阶段补做本该在入口做的归一。

诚实的一笔：Emacs 里 `C-S-2` 与 `C-@` 也**不是**同一个键（GUI 送来后者），绑
`C-S-2` 同样不生效。K0 把事件归一到 `C-@`，方向与 Emacs 一致。

### 1.4 K0 已落地的两点（2026-12-07）

1. **名字层**：`translate-name-and-modifiers` 补 `S-` 前缀（`gesture-name.lisp:15-43`），
   规则是「修饰位里还在的 Shift 就是没被字符吸收的那一个」，所以不会出现 `C-S-@`。
   顺带把修饰键序统一成 `C- M- S- s- H-`、多字符键名写成 `<backspace>`（此前是
   `C-S-BACKSPACE`）。
2. **数据层**：`standard-keys.lisp:140-146` 新增 `defdigits`（调用点 `:176`） —— 该文件头注释早就列了
   `:|2| #\@`、`:|6| #\^`，但 `defalpha`/`defmisc`/`defedit`/`deffuns` 一个数字都没定义，
   于是 Ctrl 压掉 `:TEXTINPUT` 后事件既无字符、键名又是 `:|2|`，
   `(#\@ :control)` 的绑定永远匹配不到。

## 2. 设计

目标形状（与 Emacs 对齐）：

```
后端(物理) → 归一(规范事件) → 查表(单遍) → 描述(一个 formatter)
                   ↑                            ↓
               解码表                  parse-key-description（反方向）
```

### 2.1 规范事件与「Shift 被吸收」的单一规则

规范事件 = **(键, 修饰位)**，其中键是「字符」或「键名符号」，二选一由入口定：

```lisp
;; 唯一一处；替掉 1.1 表里的第 1/2/3/4 行各自的判断
(absorbed-p = 该 keysym 有 shift-char，且 char ≠ base-char，且 char = shift-char)
```

推论：

| 事件 | 字符 | 吸收？ | 规范形 |
| :--- | :--- | :--- | :--- |
| `Shift+a` | `#\A` | 是（`#\A ≠ #\a`） | `#\A` |
| `Ctrl+Shift+2` | `#\@` | 是 | `C-@` |
| `Shift+Tab` | `#\Tab` | **否**（`defedit` 里 base = shift = `#\Tab`） | `S-TAB` |
| `Shift+Backspace` | `#\Backspace` | **否** | `C-S-<backspace>` |
| `Ctrl+<kp-enter>` | 无 | — | `C-<kp-enter>` |

这条规则把今天的两处特例变成推论，可以删：`gestures.lisp:324-325` 的
`(not (eql character #\Backspace))`、`gesture-name.lisp:56-58` 的 `graphic-char-p`。

### 2.2 一张表 + 三个函数

表放 `eikonal.clim`（`standard-keys.lisp` 隔壁，它已是键名权威），导出：

```lisp
(eikonal.clim:single-key-description event-or-spec)   ; "C-@" "S-TAB" "C-<kp-enter>"
(eikonal.clim:key-description sequence)               ; "C-x C-s"
(eikonal.clim:parse-key-description "C-S-2")          ; (#\2 :control :shift)
```

`gesture-name` / `help-gesture-string` / `command-gesture-string` 退化成薄封装；
`+command-gesture-names+` 与 `+help-key-name-strings+` 合并成一张；鼠标手势表
（`+help-gesture-name-strings+`）留在 app，它描述的是 CLIM 手势名而不是按键。

### 2.3 匹配改单遍

事件已规范 ⇒ 一次 `eql` 足够。顺带解决一个真问题：今天 `C-S-m` 同时命中
`(#\m :control :shift)` 与 `(#\m :control)`，谁赢取决于菜单顺序
（`gestures.lisp:314-316` 的注释自己承认）。

### 2.4 不做什么

- **不合并**后端的 `text-input.lisp:23-38` 键码表与 `standard-keys` 的 keysym 表：
  一张是「这台机器的键盘」，一张是「标准键的名字与字符」，职责不同。
- 不改 `parse-key-description` 之外的绑定语法（`bind-key` 继续接 sexp）。
- 不动鼠标手势的表示。

## 3. 阶段与验收

**K0（已落地，2026-12-07）**：数字键字符串 + `S-` 前缀 + 修饰键序 + `<name>` 写法。
验收：`run-audit gesture-names` 15/15；`make test` 382/382；`eikonal.clim/test`
2101 → 2139 全绿。见 §5。

**K1 合一描述器与表**（只碰显示，不动匹配）：`single-key-description` +
`key-description` + `parse-key-description` 落到 `eikonal.clim`；三处各自实现的
formatter 改为调用它；删掉重复表。
验收：**属性测试**——遍历三张真实命令表（`global-table`、`text-editing-table`、
`document-surface-table`）的每条绑定，断言 `parse(describe(x)) = x`；帮助页、
M-x 候选、未绑定消息对同一手势输出**逐字相同**。

**K2 归一 + 解码表**：`canonical-key` + 解码表（`:kp-enter → #\Return`、
`:backtab → (S . :tab)`）落在 `extended-input/`；先只接到描述侧。
验收：`C-S-2` / `S-TAB` / `C-<kp-enter>` / `M-S-.` 四条与 Emacs 输出逐字一致。

**K3 匹配改单遍**：`event-matches-gesture-p` 去掉第二遍与 Shift 特判。
验收：改前改后各拍一次「按键 → 命中命令」快照，全部现有 `X+shift` 绑定
（`:left` / `:right` / `:tab` / `#\Backspace`，共约 15 处）命中不变；`make test` +
`eikonal.clim/test` 全绿。

**K4 迷你缓冲读统一入口**：`chat/chat-input-minibuffer.lisp:235-284` 不再自己读裸
手势、自己拼文案，改走同一个读键 + 描述器。
验收：读行里 Backspace / Tab / `C-n` / `C-p` 行为不变；未绑定消息由 formatter 生成。

## 4. 风险与约束

- **K3 的真风险是 `S-TAB` 这类「字符键的 Shift 绑定」**：单遍匹配下 `S-TAB` 只命中
  `(#\Tab :shift)`，不再同时命中 `(#\Tab)`；`help-buffer-commands-log.lisp:215`、
  `chat-list-keys.lisp:100`、`document-surface-table-navigation.lisp:116` 三处要逐条核。
- **热载**：`standard-keys.lisp` 顶层有 `defstruct`，装载器拒绝热载（试过，返回
  `RUNTIME_COMPILE_REFUSED`）；涉及它的改动必须重启验证。
- **跨仓**：K0 已改 `eikonal.clim`（3 个文件）。eikonal 仓的任务文件不拥有那三个
  文件，提交时分开；pin 规则见 V3。
- **不变量**：`make test`（eikonal）与 `eikonal.clim/test` 都要绿；K1 的属性测试
  是「统一」这件事唯一的客观判据，不要用「看起来一致」代替它。
- **拥有文件**（拆窗口时按条补全）：
  `esclados/utilities/gesture-name.lisp`、
  `code/gui/clim-esa/help-keys.lisp`、
  `code/gui/clim-esa/extended-command.lisp`、
  `dev/checks/check-gesture-names.lisp`；
  跨仓 `eikonal.clim`：`silex/windowing/standard-keys.lisp`、
  `toolkits/clim/extended-input/gestures.lisp`、`tests/keyboard.lisp`、
  `eikonal.clim.asd`。

## 5. 结果

K4（2026-12-07，已提交）：

- 把 `gesture-character` / `gesture-char-or-key-name` /
  `gesture-command-modifier-p` / `gesture-control-key-p` /
  `gesture-meta-key-p` 从 `chat/chat-input-minibuffer.lisp` 移到新文件
  `code/gui/clim-esa/gesture-read.lisp`，作为迷你缓冲、M-x 参数读取、提问面板
  共用的「同一个读键」入口；迷你缓冲不再拥有这些解释函数。
- 未绑定文案仍由 `eikonal.esclados.utils:gesture-name`（K1 描述器）生成；
  Backspace / Tab / C-n / C-p 的分支逻辑原样保留。
- 新检查 `dev/checks/check-gesture-read.lisp` 7/0：字符、关键字、事件字符/键名、
  Control/Meta 修饰、Shift 不算命令修饰。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；BUILD-OK；
  `check-gesture-names` 17/0。

K3（2026-12-07，已提交，`eikonal.clim`）：

- `event-matches-gesture-p` 的 key-press 方法改成**只归一一次、只匹配一次**：
  字符已吸收 Shift（大写、符号、Shifted 数字）时从修饰位去掉 Shift，再与
  物理手势 eql 匹配；删掉「完整修饰位 + 去掉 Shift」的第二遍。
- 行为：C-S-m 只命中显式 `(#\m :control :shift)`；Shift+Tab 只命中
  `(#\Tab :shift)`；Backspace 的 Shift 仍是独立手势；`C-@` 事件仍命中
  `(#\@ :control)`。
- eikonal 侧三处既有 X+shift 绑定（help Tab、chats Tab、table Tab）本来就写成
  显式 shift 形式，命中不变。
- `eikonal.clim/tests/keyboard.lisp` 加 single-pass 测试；clim 套件 **2179 检查
  0 失败**；`make test` 382/0；`check-gesture-names` 17/0。

K2（2026-12-07，已提交，`eikonal.clim`）：

- 新增 `+key-decode-table+` 与 `canonical-key`（`eikonal.clim` 导出）：
  `:kp-enter` → `#\Return`；`:backtab` / `:iso-left-tab` → `#\Tab` + `:shift`；
  `:linefeed` → `#\Newline`。未知键原样返回。
- **描述侧不应用解码**：Emacs 仍把数字键盘回车显示成 `C-<kp-enter>`；K1 的事件
  归一已经满足 K2 的四条验收（`C-S-2` 事件 → `C-@`、`S-TAB`、`C-<kp-enter>`、
  `M->`）。解码表留给 K3 的匹配单遍使用。
- `eikonal.clim/tests/keyboard.lisp` 加 3 条 `canonical-key` 检查；
  `asdf:test-system "eikonal.clim"` **2178 检查 0 失败**（2139→2178）。
- 跑过：`check-gesture-names` 仍 17/0；`make test` 382/0；BUILD-OK。

K0（2026-12-07，未提交）：

- 改动：`esclados/utilities/gesture-name.lisp`（`S-` 前缀、序 `C-M-S-s-H`、
  `<name>` 写法）；`eikonal.clim` 的 `silex/windowing/standard-keys.lisp`
  （`defdigits`）；新增 `eikonal.clim/tests/keyboard.lisp`（38 条）并在
  `eikonal.clim.asd` 注册；新增 `dev/checks/check-gesture-names.lisp`（15 条）。
- 跑过：`make test`（eikonal）382 检查 0 失败、`@@@ TEST-OK`（加载+运行 11438 ms）；
  `eikonal.clim/test` 2101 → 2139 检查 0 失败；`run-audit gesture-names` 15 检查 0 失败。
- 遗留：`standard-keys.lisp` 需重启生效（活 image 里用 `define-keysym` 手工补了
  10 个数字键用于当场验证）；K1 之后三张描述器与两张名字表才能删。

K1（2026-12-07，已提交，跨两仓）：

- `eikonal.clim` 新增 `silex/windowing/key-description.lisp`（`eikonal.clim` 导出
  `single-key-description` / `key-description` / `parse-key-description`）：
  - 一张修饰键表（序 `C- M- S- s- H-`）、一张字符拼写表（SPC/RET/LFD/TAB/ESC/BS/DEL）、
    `:name` → `<name>` 的键名规则；
  - 事件先归一再描述：Shift 被字符吸收则不重复写（`C-S-2` 事件 → `C-@`），
    `Shift+Tab` → `S-TAB`，没有字符时用键名（`C-S-<backspace>`）；
  - 描述/解析互逆：字符 spec 与同物理键的符号 spec 写法不同，`parse(describe(x))=x`。
- `esclados/utilities/gesture-name.lisp`、`help-keys.lisp`、`extended-command.lisp`
  三处 formatter 改成薄封装；删掉 `+help-key-name-strings+`、
  `+command-gesture-names+`、`+command-modifier-names+`、`help-character-string`、
  `help-key-name-string`、`help-modifier-prefix`、`command-keystroke-string`。
  鼠标手势表 `+help-gesture-name-strings+` 按设计留在 app。
- `dev/checks/check-gesture-names.lisp` 扩到 17 条：原有 K0 15 条 + 新增两条属性测试。
- 跑过：`check-gesture-names` 17/0；属性测试覆盖 global/text-editing/document-surface
  三张表 **533 条绑定**，`parse(describe(x))` 全部回环；帮助页 / M-x / 未绑定消息
  对同一手势 **533/533 逐字相同**。`EIKONAL_RUN=0 ./run.sh` BUILD-OK / 0 own
  warnings；`make test` 382/0。
- 跑过（补）：`eikonal.clim/test` 2172 检查 0 失败（K0 后 2139，新增 33 条）。
- 未跑：真窗口按键（无活动 frame）。
- 遗留：`help-gesture-parts` 仍被 help-describe/命令读取路径使用（读键逻辑，K4
  才收）；K2 的解码表已落在 `eikonal.clim`，K3 已把匹配收成单遍。
