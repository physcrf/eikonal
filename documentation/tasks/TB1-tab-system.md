# TB1 标签页系统

> 状态：`completed`（待效果确认）（2026-12-27 立案并实现；作者试用反馈后已调整默认标签条
> 策略，待复验）。
> 来源：作者 2026-12-27「eikonal 目前没有标签页系统，参考 nyxt 设计一套」。
> 范围：frame 内「打开着的页面」的登记、顺序、切换、关闭与列表；覆盖 buffer、`.md` /
> `.eikon` tree document 和 builder page；接上现有分窗、聊天、自动保存与页面位置。
> 不做：把标签做成窗口布局工作区；多窗口/会话恢复；标签拖动、分组、固定；每标签聊天；
> 改 document 格式或存储类。
> 相关：[buffer-switch.lisp](../../code/gui/clim-esa/buffer-switch.lisp)、
> [buffers.lisp](../../code/gui/clim-esa/buffers.lisp)、
> [buffer-list.lisp](../../code/gui/clim-esa/buffer-list.lisp)、
> [files-open.lisp](../../code/gui/clim-esa/files-open.lisp)、
> [main-surface.lisp](../../code/gui/clim-esa/main-surface.lisp)、
> [gui-frame.lisp](../../code/gui/clim-esa/gui-frame.lisp)、
> [chat-page.lisp](../../code/gui/clim-esa/chat/chat-page.lisp)、
> [windows-ops.lisp](../../code/gui/clim-esa/windows-ops.lisp)、
> [autosave.lisp](../../code/gui/clim-esa/autosave.lisp)、
> [page-position.lisp](../../code/gui/clim-esa/page-position.lisp)。
>
> §1 保留立案时的现状；实现文件、命令、探针与结果见 §5.5。作者已确认：标签条进入
> 首批；`C-x C-f` 总是开新标签（文件已打开则切回）；关闭最后一张以新 scratch 接替。
> 2026-12-27 复核后作者再次确认：标签条默认始终显示（一张标签也显示），`:auto` 的
> ≥2 规则保留为可切换策略。

## 0. 一句话

**标签是 frame 的「打开页面表」中的一项；页面本体仍是 buffer / tree document，标签不拥有
第二份正文。** 一个 frame 一张稳定的标签表，多块编辑窗格各自显示其中一项；标签条、
`C-x b`、`C-x C-b` 都是这张表的投影。

这和 Nyxt 的方向一致，但先纠正一个容易照抄错的地方：Nyxt 官方手册明确说它**用 buffer
而不是 tab**，每个 buffer 是「完全分开、各有自己的行为和设置」的一页
（[Nyxt manual: Buffers](https://nyxt-browser.com/documentation#buffers)）。所以要借的是
「一页是独立的一等对象、列表/命令操作它、窗口只是它的展示」，不是直接恢复一条浏览器式
标签栏。标签条可以做，但它不是这个系统的定义。

## 1. 现状与缺口

### 1.1 现在已有的

- 普通 buffer 已经具备「标签」的一部分性质：`FRAME:BUFFERS` 给有序表，
  `FRAME-BUFFER-ORDER` 记显示过的顺序，`FRAME-BUFFER-HISTORY` 记最近使用；`C-x b` 按名
  切换、`C-TAB` / `C-S-TAB` 轮转、`C-M-N` 新建、`C-M-W` 关闭。见
  [buffer-switch.lisp](../../code/gui/clim-esa/buffer-switch.lisp) 与
  [buffers.lisp](../../code/gui/clim-esa/buffers.lisp)。
- 切 buffer 是换窗格的 session，不是换 document；每个 buffer 的正文、模式、undo 各自保留。
- 分窗里的同一 buffer 可以有多个 session，各自光标/选区/滚动（见
  [windows-ops.lisp](../../code/gui/clim-esa/windows-ops.lisp)）。
- 聊天输入框不是页面：`FRAME:BUFFERS` 显式过滤它
  （[gui-frame.lisp](../../code/gui/clim-esa/gui-frame.lisp)）；buffer list / chats list
  这类一次性整页是临时窗口，关闭时不留在编辑器里
  （[temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp)）。
- 历史上确实有过窗口顶部标签栏，后来删掉；当前 GUI 的注释明确写着它已经去掉、名字改由
  底部 mode line 承担（[gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)）。
  旧实现是 view 时代的「一个 buffer 一个 view、输入只认 buffer」，不能拿来直接加回当前
  session 模型。

### 1.2 缺口在哪

1. **页面覆盖不全**：`.md` / `.eikon` 的 tree document 不是 buffer，不在
   `FRAME:BUFFERS` 里；它作为 session 装进主窗格时没有「标签表」这一层
   （[main-surface.lisp](../../code/gui/clim-esa/main-surface.lisp)、
   [files-open.lisp](../../code/gui/clim-esa/files-open.lisp)）。打开另一个 tree 页面
   是替换当前窗格的 session，不存在「切回上一页」的对象。
2. **没有后台页面的登记**：tree 页面离开窗口后没有存活的表项；`FRAME-PAGE-SESSIONS`
   只数当前可见窗格里的 session（[chat-page.lisp](../../code/gui/clim-esa/chat/chat-page.lisp)），
   不是打开的页面表。
3. **列表与命令只看到 buffer**：`C-x b` 补全、`C-x C-b` 清单都只列 buffer；
   `C-M-W` 碰到 tree 页面会拒绝关闭。现有 buffer list 见
   [buffer-list.lisp](../../code/gui/clim-esa/buffer-list.lisp)。
4. **自动保存只按可见 session 走**：现在没有「未显示但还开着」的 tree 页面；一旦页面
   入表，后台未保存页面必须纳入自动保存
   （[autosave.lisp](../../code/gui/clim-esa/autosave.lisp)）。
5. **视觉标签条不存在**：这是可见性缺口，但不是根因。没有页面表，恢复一条条形 UI 只会
   再次只覆盖 buffer。

### 1.3 不能破坏的既有语义

- **document 是内容真相**；标签不能复制正文、把 view 状态写进 document，或另开一个
  「标签内容」类。
- **一个窗格一个当前 session**；同一页面在多个窗格显示时，光标/选区/滚动仍互相独立。
- **buffer 仍是 buffer**：`FRAME:BUFFERS`、聊天编辑桥等仍要拿到 buffer 对象；tree 页面
  不能硬塞进原来的 buffer 类型。
- **临时窗口/辅助条不是标签**：聊天输入框、对话区、buffer list/chats list 的一次性整页
  不能因为「显示在编辑窗格上」就自动变成标签。
- **聊天只跟当前页面**：隐藏的标签不会自动把正文发给模型；切换活动页面后聊天面板仍跟
  该页面的锚点走。

## 2. Nyxt 参照了什么

### 2.1 Nyxt 的实际模型

- Nyxt 的基本显示单位是 **buffer**，不是 tab；手册原话是「Nyxt uses the concept of
  buffers instead of tabs. Unlike tabs, buffers are fully separated, each buffer having
  its own behavior and settings.」
- `window` 只有一个 `buffer` 槽（窗口是 buffer 的展示）；`browser` 拥有全局 buffer 注册表，
  `buffer-list` 按稳定顺序回答（[window.lisp](https://github.com/atlas-engineer/nyxt/blob/master/source/window.lisp)、
  [buffer.lisp](https://github.com/atlas-engineer/nyxt/blob/master/source/buffer.lisp)）。
- 开、切、关是命令：`make-buffer-focus (C-t)`、`switch-buffer (C-x b)`、
  `switch-buffer-next/previous`、`delete-current-buffer`，不是只有鼠标能做的按钮。
  `switch-buffer` 用 `prompt-buffer` 列 buffer；列表支持标记和批量删除。
- buffer 各自持有模式实例、标题等页面状态；status / message / prompt buffer 是辅助
  buffer，不是主 buffer 表里的普通页面。

### 2.2 采用的原则

1. **标签的身份是页面，不是一条 UI 记录。** 开一个页面就是打开一个页面对象；视觉标签只是
   它在当前窗口里的名字与位置。
2. **打开、切换、关闭是命令。** 列表、快捷键、鼠标和脚本都调用同一套操作；命令可以在
   M-x 里发现。
3. **页面独立保存自己的状态。** 切走再切回应保留模式/正文等页面状态，不能靠共享一个全局
   视图。
4. **不在前台显示的页面仍然存在。** 列表里能看见、能切回；关闭才释放。
5. **明确排除辅助面。** 输入框、临时列表、状态条不该污染页面表。

### 2.3 不照搬的地方

- Nyxt 的 `window` 只有一个 buffer，没有 Eikonal 的「同页分窗、各自光标」；因此 Eikonal
  的标签**不能拥有唯一的 session 或光标**。标签只能引用页面，显示状态属于窗格。
- Nyxt 的 buffer 同时是页面对象和显示单位；Eikonal 已经拆成 document / mode /
  session。继续这三层，不再造一个合并的 tab 类去覆盖它们。
- Nyxt 有全局多窗口注册表；Eikonal 现在只有一个 application frame，所以本任务先做
  **frame 内**标签表，不引入跨 frame 的 browser 单例。
- Nyxt 的 prompt-buffer 是一整套交互宿主；Eikonal 已有迷你缓冲、chooser、临时列表。
  本任务不移植 prompt-buffer，只让现有切页入口看见全部页面。
- Nyxt 没有浏览器式标签栏；本设计也不把标签条当作模型成立的前提。

## 3. 语义模型

### 3.1 三层与归属

```
frame
  tabs         T1 T2 T3            稳定顺序；页面打开期间持有页面对象
  tab-history  T2 T1 T3            最近使用；只服务默认切换与关闭后的替换
  pane A       current = T2        当前 session + 该窗格的视图快照
  pane B       current = T2        T2 可同时在两块窗格，各看各的光标
```

- **页面（page）**：内容真相，仍是既有的 `buffer`、`tree-document` 或 builder document。
  不新增「标签 document」类。
- **标签表项（tab）**：frame 级的打开页面索引。字段至少包括：标签号、页面对象、页面在
  非 buffer 场景下的 mode/backend/read-only 重建信息、页面键；**没有光标、选区、滚动和
  字体**。标签号只在本 frame 内唯一，不是页面身份。
- **窗格视图（pane view / session）**：某一个窗格当前显示某个标签时的 session、光标、
  选区、滚动和字体。窗格还可以保存它离开过的标签的**视图快照**（见 §3.6），这些快照
  仍属于窗格，不写回标签。
- **模式**：buffer 的模式仍在 buffer 上；tree / builder 页面的 major mode 记在标签上，
  因为它不在 buffer mixin 上。标签被关闭才丢这份页面级 mode；重建 session 时不能重新
  猜成另一个模式。
- **undo / 正文 / 注解 / 对象**：留在 document 和它的既有事务层，不成为标签状态。

### 3.2 身份与复用

- 一张标签最多引用一个页面对象；同一页面对象不会长成两张标签。
- 路径页面用「规范化路径 + 页面种类（buffer / tree / source 等）」作为**查找键**：
  打开一个已经在表里的路径时，选已有标签，绝不重新从盘上加载它，更不能用盘上旧内容覆盖
  未保存编辑。tree 文档尤其要在「切回」时使用表里保留的 document 对象，而不是重新
  parse。
- 同一路径可能出现不同的页面种类（例如 Markdown source buffer 与 tree document），
  它们不是同一页面；查找键必须带上种类，不能只看路径。
- 没有路径的 scratch / builder 页面以页面对象身份为主。`C-x b 新名字` 打开的新 scratch
  也是页面。
- `unique-buffer-name` 仍只解决 buffer 名称冲突；不能用它代替标签身份。两个不同目录的
  同名文件是两个页面，标签标题可以相同，列表要显示完整路径来区分。

### 3.3 顺序、当前页与历史

- 标签表顺序**稳定**：新标签追加在末尾；切换标签不移动它。设计不引入「最近使用自动排序」，
  最近使用单独放在 `tab-history`，否则标签会在用户眼前跳位。
- 「当前标签」不单独存一份 frame 索引；它由**活动编辑窗格的当前 session 的页面**反查
  标签表得到。因此窗口分窗切换活动窗格时，标签条高亮自然跟着换，不会出现两处真相。
- 一张标签可以被 0、1 或多块窗格显示。它不在任何窗格里时仍留在表中，可被列表找到。
- 临时窗口是盖在窗格原标签视图之上的层，不是另一个当前标签；它显示期间不从临时页反查
  标签，关闭后回到原来的标签视图。标签条在临时页上的显隐由呈现层决定（建议不显示，
  见 §4.3），不能因此新增一项。
- 标签历史记录「哪个标签被激活过」，用于 `C-x b` 空输入的默认目标与关闭当前标签后的
  替换；不等于标签表顺序。

### 3.4 打开、新建、关闭

- **新标签**（`C-M-N`）创建一张新的 scratch 页面并显示。`C-x C-f` / `C-M-o` 打开文件也
  放入新标签，旧标签留在后台；目标已在表中就切过去。这样「当前页有没保存的改动」不再
  被打开另一文件直接顶掉，和 Nyxt 的 buffer 独立存在一致。
- 活动页如果是**未改动、没有文件路径的空 scratch**，打开文件时先关掉这张空 scratch 再
  建文件标签，不留下两张无意义空白页。这里也不是「把 scratch 标签换成 tree 文档」：
  标签仍只引用一个页面，旧项被关闭，新项是新页面。
- **关闭标签**先确认是否保存；buffer 与 tree 页面同一套 Save / Discard / Cancel。成功后
  从标签表移除，并移除所有窗格对它的显示与视图快照；然后运行既有页面清理/关闭钩子。
  不能因为页面在后台没有 session 就跳过关闭清理。
- 关闭后，显示着它的窗格换到**标签历史中最近的另一张标签**；没有再按标签表右/左邻居；
  最后才新开一张 scratch。多块窗格同时显示被关标签时，用同一个替换页，避免留下空白窗格。
- 关闭最后一个标签不保留「最后一个不能关」的旧规则：按 Nyxt 的 `delete-current-buffer`
  思路，确认后创建一个新的 scratch 标签接替。这样「关掉最后一页」和「关掉别的页」语义
  一致。这是本设计的一项默认值，见 §8。
- 标签不是工作区：切换标签只改变活动窗格的当前页面，不保存/换回整组窗格布局；分窗由
  `C-M-2` / `C-M-3` 等继续独立管理。

### 3.5 同一路径的多个页面

- `C-x C-f` 先查表；命中已有标签只切过去，不重读。
- 同一个树页面在多个窗格里显示，仍是**一张标签、多份 session**。分窗时新窗格拿当前页面
  的 session 克隆并登记同一张标签，不创建新标签。
- 关掉一块窗格不等于关掉标签；`delete-window` / `delete-other-windows` 不动标签表。
- 反之，关掉标签会摘掉所有窗格里的它；这块窗格不会因此被拆掉。
- 保存/另存导致路径变化时，动态更新标签的查找键与标题；两个不同页面此后仍可指向同一
  路径，不自动合并，也不为了「去重」关掉其中一个。盘上文件同一时刻仍只有编辑器自己的
  保存纪律（本任务不解决多实例并发写，沿用现状）。

### 3.6 切走再切回：窗格的视图快照

当前切 buffer 会销毁旧 session；它靠 buffer point / `PAGE-POSITION` 恢复位置，但 tree
页面如果切到非当前窗格再回来，缺一份稳定的每窗格视图。标签系统要补这一层。

- 每个窗格对**它显示过的标签**保存视图快照：文档位置光标、选区、滚动、字体配置（若
  字体是窗格本地选择）；不存正文。
- 切换窗格标签时，先把当前页快照存到「窗格 × 标签」项，再安装目标标签的 session；目标
  有快照就恢复，没有就按文档起点或 `PAGE-POSITION` 的路径位置。
- 重建目标 session 时使用标签保留的**同一页面对象**和页面 mode/backend/read-only，不能
  重新读盘。tree 文档未保存的修改仍在 document 里。
- 默认不为后台标签保留活的 session，只留快照；否则全局 active-document/session 的查找、
  光标反射和焦点视图会把后台页也当成「正在显示」。需要恢复时再建 session。
- 新分窗从当前 session/视图克隆，之后两窗分别维护自己的快照；同一标签在不同窗格里不能
  争用一份光标。关闭窗格或标签时清理对应快照。

### 3.7 什么算标签，什么不算

判定放在**打开页面的入口**，不按文件后缀或文档类硬编码；否则未来新的页面类型会再次
漏掉，也会误把辅助面算进去。

- **算**：通过正常编辑入口打开并在主编辑区/编辑窗格查看的 buffer、tree document、
  builder page；scratch、只读帮助/清单页面只要走正常页面入口也算。
- **不算**：聊天输入框、对话区、状态条等辅助 surface；buffer list、chats list 这类由
  `open-temporary-window` 托管的一次性整页；分窗器的 gutter/separator 等非页面 sheet。
  它们有显示位置，但不是打开着的页面。
- 低层 `SHOW-BUFFER` / `display` 不自动登记标签。临时窗口正是复用它来显示的；登记必须
  在更高一层的「打开/切换页面」操作上做。否则每开一次清单都会多一个标签，临时页关闭时
  又留下幽灵项。
- 被临时窗口临时占用的编辑窗格要保留它原来的标签视图；临时页关闭时恢复原视图，而不是
  抢走标签。临时窗口存在时，标签命令不得把临时页登记成标签，也不得绕过临时窗口的恢复
  路径把它当目标；需要切换标签时先走现有临时窗口退出/恢复，再操作它下面的原标签。

## 4. 用户入口

### 4.1 命令与键位

现在能用的键尽量不动；用户可见的名称从「缓冲区」改为「标签」，因为 tree 页面不是
buffer。

| 键 | 命令 | 行为 |
| :--- | :--- | :--- |
| `C-M-N` | New tab | 新 scratch 标签并显示 |
| `C-M-W` | Close tab | 关当前标签；所有标签类型同一套确认与替换 |
| `C-TAB` / `C-S-TAB` | Next / previous tab | 在活动窗格内按标签表顺序轮转 |
| `C-x b` | Switch tab | 补全所有标签名；空输入取最近的另一张标签；不存在的名字开新 scratch 标签 |
| `C-x C-b` | List tabs | 打开临时标签清单；RET 切换，g 刷新，q 关闭 |
| `C-x C-f` / `C-M-o` | Find file / Open object | 打开文件或对象；已有标签则切过去，否则开新标签 |
| `M-x list-tabs` | List tabs | 同 `C-x C-b` 的 M-x 入口 |

- `C-x b` 的补全与 `C-x C-b` 清单都必须包括 tree / builder 页面；名称/路径二选一能命中。
  buffer list 原来的「清单自己不是标签」与过滤输入框的规则继续成立，并推广到所有辅助面。
- 命令对外叫 tab；内部旧的 `com-new-buffer` / `com-close-buffer` 等名称按本仓库的
  「不留兼容 shim」策略迁移到调用点。仍叫 buffer 的只应是确实返回 `BUFFER` 对象的 API
  （例如聊天桥的 `EDITOR-BUFFERS`）。这会影响脚本/agent 的命令名，是个明确的破坏点。
- 暂不增加数字跳转、标签拖动/重排、固定、标签组；它们不属于 Nyxt 的页面模型，也不是
  这套页面模型的前提。

### 4.2 标签清单（临时窗口）

- 在现有 buffer list 的页上升级为**所有页面**的清单，包含缓冲区与 tree/builder 页面。
  每行给出：当前标记、标签标题、种类/格式、路径或来源；没有路径的显示标签号/名字；
  修改中的页面有明确标记。当前活动窗格的当前标签用 `*` 或等价高亮。
- 清单本身是临时页，不是标签；打开/关闭仍走 `open-temporary-window` /
  `close-temporary-window`，关闭时恢复原标签视图，不额外制造标签。
- RET 切到该标签；g 刷新；q 关闭清单。Nyxt buffer source 的标记与批量删除先在设计中
  留作后续选择：本任务不要求移植整套 prompter，只复用现有临时页交互。若后续需要批量关
  标签，再单独加标记/动作，不把这一块并进必需切片。

### 4.3 标签条（专门的 UI 切片）

- 位置：编辑区一列的最上方，`split rack` 之上、底部 detail pane 之上；它不属于聊天列，
  不放进各分窗内部。编辑器收起时一起隐藏。
- 临时窗口占着编辑窗格时，标签条默认隐藏、不把临时页当当前标签；临时页关闭后按原标签
  视图恢复。标签命令不能因此关闭或新建临时窗口自己的标签。
- 默认始终显示（编辑区可见时，一张标签也显示）；`M-x cycle-tab-bar-visibility` 可在
  始终显示 / 自动（≥2 张）/ 始终隐藏之间切换。编辑区收起、帮助整窗和临时整页仍会暂时
  压过策略。只有跨越「1 ↔ 2」或显隐策略变化时才需要重新布局。
- 每项显示页面标题（过长省略）、未保存标记、当前活动窗格的当前标签高亮；关闭按钮只在
  当前/悬停时出现；末尾有新建按钮。标签条自己不是键盘焦点，不加入 Tab 顺序。
- 左键点标签：在活动编辑窗格切到它，并把编辑区焦点交回编辑器；点关闭按钮只关闭、不激活；
  中键关闭；点新建按钮新建标签。多块窗格显示不同页面时，标签条仍只有一份，高亮跟活动
  窗格走；不把同一标签按窗格重复画。
- 标签条只用鼠标命中测试；不要复用「没有命令循环就永远不触发的 presentation
  translator」那套旧办法。标签条不抢键盘事件、不改变聊天/编辑区的焦点归属。
- 溢出时优先保证活动标签可见；其余缩到最小宽度并省略，另留一个清单入口。是否支持横向
  滚动是呈现细节，但必须保证被裁掉的标签仍能从清单和轮转命令到达。
- 重画只由标签表投影变化触发：顺序、当前项、标题、修改标记、显隐。不能因为键入正文或
  切换光标就让标签条重排整页；正常切换标签仍会刷主编辑区和聊天，那些是既有成本，标签条
  只多画自身。

## 5. 与现有系统的衔接

### 5.1 分窗 / 当前页面

- `FRAME:BUFFERS` 仍是「只返回 buffer 的投影」，聊天编辑桥、buffer 专用模式等无需改类型
  契约；新增的页面级查询从标签表回答。不要把 tree 页面塞进 `FRAME:BUFFERS`，否则现有
  `(typep ... 'base:buffer)` 调用会静默出错。
- `FRAME-BUFFER-ORDER` 不再作为第二份顺序表；它的消费者迁到标签表投影。`BUFFER-HISTORY`
  与标签历史统一，不能一边记「切 buffer」一边记「切标签」。
- `EDITOR-PAGE-SESSION` / `EDITOR-PAGE-DOCUMENT` / 当前页描述仍以**活动编辑窗格**为
  准；它们不需要知道标签表，但切标签必须走同一个命令边界，让编辑器表面、聊天面板和
  模式行一起更新。
- `C-x b` 空输入、`C-x C-b` 清单中当前项、`C-M-W` 关闭对象都取活动编辑窗格，不取聊天
  输入框/对话区。这与现有 `buffer-switch.lisp` 对 `EDITOR-WINDOW` 的取舍一致。
- 资源清理：关标签要调用既有的关闭钩子/窗口观察者清理，并清掉 `*TREE-DOCUMENT-FRAMES*`
  之类按对象/路径登记的残留（仅适用于本路径使用的登记，不误删独立 document-editor
  frame）。后台页面不应因为标签表持有页面而继续被当成当前页显示。

### 5.2 聊天

- 一个 frame 仍只有一个聊天面板；标签**不拥有**聊天会话。切换标签让当前页锚点变化，
  按现有 `REFRESH-CHAT-PANEL` 逻辑换到该页面/目录的会话。
- 随回合给模型的仍然只有活动页正文；后台/隐藏标签不自动附上。`C-x C-f` 打开一个新
  标签时不应发送任何旧标签正文。
- 聊天输入框、对话区不是标签；标签条不能把输入框挤进标签表。当前页 persona、goal、
  editor bridge 的「当前页面」取法不变。
- 批量关标签或关闭整个 frame 时，聊天侧仍按现有生命周期收尾；不新增「每标签聊天」。

### 5.3 自动保存与页面位置

- 自动保存改为按**标签表**遍历页面，而不是只遍历可见 session；否则切到后台的未保存
  tree 页面在崩溃时会丢。只对实际打开且符合条件的页面拍快照，暂停的临时窗口/辅助条
  不算。
- `PAGE-POSITION` 的持久表仍按路径记，不改成按标签号；本任务不做退出后恢复标签表。
  退出前应尽量为每张标签的最近视图记一次位置，这样下次重新打开文件仍回到它最后所在处。
- 恢复 autosave 的树页面时走正常打开路径，会得到标签；文本快照恢复仍可能生成独立
  buffer 标签，二者不冲突。
- 后台标签的外部队列/文件监听保持「只当前页面/显式 session」的既有触发方式，不因为页面
  入表就自动为所有后台文件启动重读；但关闭标签必须能释放它已有的监听。

### 5.4 模式、只读与重载

- tree/builder 页面重建 session 所需的 major mode、backend、read-only 必须从标签保存的
  页面信息取，不能只靠后缀再猜一次；用户改过 mode 后切走再回来应保持。
- `set-mode` 等会改变页面 mode 的命令，若作用于 tree/builder 页面，必须同步更新标签里的
  页面 mode；否则下次切回会还原旧模式。buffer 页面仍以 buffer 自己的 mode 为准。
- 只读页面可以入标签；它没有修改确认，但关闭、重建、模式显示与普通页面一致。重建
  session 时不能把它误转成可写。

### 5.5 本轮实现与验证记账（2026-12-27）

**切片**：TB1.1–TB1.5 实现完成；TB1.6 的离屏验证、截图与文档已完成，真实窗口手试
待作者确认。

**新增文件**：

- [tabs.lisp](../../code/gui/clim-esa/tabs.lisp)：`EDITOR-TAB`、frame 标签表/历史、按
  页面或路径查找、按标签切页、统一关闭、每窗格视图快照、`C-x b` 的名称/路径匹配、标签
  命令（`new-tab` / `next-tab` / `previous-tab` / `close-tab`）。
- [tab-bar.lisp](../../code/gui/clim-esa/tab-bar.lisp)：标签条显隐策略
  （默认 `:always`；另有 `:auto` / `:never`）、布局/截断/溢出、命中、悬停、左/中键动作、绘制、
  页面投影缓存刷新、`M-x cycle-tab-bar-visibility`。

**改动**：

- 布局：`gui.lisp`、`gui-layout.lisp`、`windows-layout.lisp`、`windows-tree.lisp` 增加
  `tab-bar-pane`、frame 槽位和几何；编辑区列从标签条下面开始，隐藏时高度为 0。
- 页面入口：`files-open.lisp`、`main-surface.lisp`、`buffer-switch.lisp`、`buffers.lisp`、
  `buffer-list.lisp` 把打开/切换/关闭/清单迁到标签；`C-x C-f` 先查已有标签，命中只切回
  不重读；从临时窗口 / dired 打开路径前先退出覆盖层；`C-x b` 和清单覆盖 tree 页面；
  旧 `com-new-buffer` / `com-close-buffer` /
  `com-next-buffer` / `com-switch-to-buffer` 与 `com-cycle-buffer` 路径删除。
- `gui-frame.lisp`：`FRAME:BUFFERS` 仍是 **buffer-only** 的投影：标签表里的 buffer
  在前，非标签辅助 buffer 在后；tree/builder 页面不混入。
- 数据与生命周期：`autosave.lisp` 遍历标签表里的后台 tree/builder 页面；`chat-lifecycle.lisp`
  的清理按同一 buffer 集合；文档变更监听和 after-command 只在标签条投影真正变化时重画；
  关窗/关标签清理监听者与视图快照。
- 错误与边界：关 tree 页面时 `DOCUMENT-SAVE` 返回 NIL（外部冲突选择取消）不再当成
  保存成功；标签条用 `compose-space` 覆盖 CLIM stream-pane 的“输出高度即最小高度”，
  否则画过一次的标签条隐藏后会被下一次 CLIM 布局重新撑到 32px。
- 历史表：删掉 `FRAME-BUFFER-HISTORY` 及其 `OTHER-BUFFER` 旧辅助；`C-x b` 默认值与
  关闭替换只看 `FRAME-TAB-HISTORY`。`FRAME-BUFFER-ORDER` 只保留非标签辅助 buffer 的顺序。
- 命令：`C-M-N` New tab、`C-M-W` Close tab、`C-TAB` / `C-S-TAB` Next/Previous、
  `C-x b` Switch tab、`C-x C-b` / `M-x list-tabs` List tabs；标签条策略默认 `:always`，
  `M-x cycle-tab-bar-visibility` 按 `:always` → `:auto` → `:never` 循环；标签条上的左键、
  中键、关闭与 `+` 按钮和溢出 `…` 都是同一张标签表的投影。
- `FRAME:BUFFERS` 的现有消费者（聊天编辑桥、清理、模式选择等）继续拿 buffer 对象。

**验证记录**（本轮实际运行）：

- `make test`：388 项 / 0 失败。
- `make smoke`：25 项 / 0 失败。
- `make doc-refs`：0 失败。
- `dev/probes/check-tabs-frame.lisp`（离屏 frame，frame 线程执行）：28 项 / 0 失败。
  覆盖：scratch 自动收掉、tree/buffer 入表与 `FRAME:BUFFERS` 契约、已有 tree 标签
  不重读、同一 document 保留未保存正文、tree/buffer 光标快照、`C-x b` 未知标签、
  标签清单与 RET、修改页 Cancel/Discard/Save、只读重建、后台 tree 自动保存且不重复、
  分窗/关标签/关窗、最后一张标签接替。
- `dev/probes/check-tab-bar.lisp`（离屏 frame，真实 `pointer-button-press` /
  `pointer-motion` 事件；设置 `EIKONAL_TAB_SHOT_DIR` 时写截图）：25 项 / 0 失败。
  覆盖：默认 always、单文件一张标签也显示、auto/never 切换与隐藏后的消息重绘、点选、
  悬停后关闭不激活、hover 清理、
  `+` 新建、空 scratch 自动收、19 张标签溢出、当前标签可见、左右 `…` 入口、
  临时清单隐藏/恢复、中键关闭、`C-x e` 隐藏/恢复编辑区。
- `dev/probes/check-tabs-overlays.lisp`：13 项 / 0 失败。dired 临时 document 与
  `*Chats*` 临时 window 都不增标签、标签条高度为 0，关闭后恢复原标签视图；从临时窗口
  / 临时文档里打开新文件会先退出覆盖层，再把新页登记进标签表。
- `dev/probes/check-tabs-help-full.lisp`：6 项 / 0 失败。从聊天-only 布局开帮助进
  help-full，标签条隐藏且不占高度；q 的定时恢复清掉 help-full 后标签条回来、标签表回到
  原数量。
- 既有回归抽查：`check-window-close` 4/0、`check-rotate-window` 6/0、
  `check-table-cell-tab` 9/0、`check-dired-paths` 4/0。

**尚未完成 / 边界**：

- 本轮的自动验证用离屏 SDL frame 和合成 CLIM 鼠标事件；作者实际打开一个文件时反馈看不到
  标签条，已确认希望单标签也显示，并把默认策略改为 `:always`，待复验。
- builder 页走同一套非 buffer page 分支（mode/backend/read-only 由标签保存），本轮
  没有单独构造 builder 页面做视觉探针；buffer 与 tree 页面的入口/切回/关闭均已验证。
- `cycle-tab-bar-visibility` 是运行时策略，重启镜像回到 `:always`；没有把它接进持久化
  配置。标签拖动、重排、固定、分组、多窗口和每标签聊天仍按本文范围不做。

## 6. 实施切片（建议）

开工时一次只推进一个切片；每片在任务页 §5 记账。切片可按作者选择缩减，但不应把 §3 的
所有权关系反向实现。

| 切片 | 内容 | 出口 |
| :--- | :--- | :--- |
| TB1.0 | 基线与审计：列出现有 buffer 切换、tree 页面、分窗、聊天、autosave 的全部调用点；写纯层/离屏探针骨架。 | 不改行为；知道哪些行为会被替换，旧路径都有探针或人工检查口径。 |
| TB1.1 | 标签表模型与 buffer 迁移：frame 标签表、标签历史、标签号、查找键；`FRAME:BUFFERS` 保留 buffer 投影；`FRAME-BUFFER-ORDER` 消费者迁移。 | 旧 buffer 行为不回退；纯层验顺序/历史/投影。 |
| TB1.2 | 页面统一与命令：tree/builder 页面入表；`C-x C-f` 新标签语义；`C-x b` / `C-x C-b` / `C-M-W` 覆盖所有页面；临时窗口不登记。 | 普通与 tree 页面能互切、互关；`C-x C-f` 打开已有文件不重读。 |
| TB1.3 | 窗格视图与分窗：每窗格视图快照、切回恢复、分窗不新增标签、关窗不关标签、关标签清所有视图。 | 分窗且同页多窗格的光标/选区不串；切标签不丢 tree 修改与模式。 |
| TB1.4 | 跨系统：聊天当前页、自动保存遍历标签、页面位置记录、模式/只读重建、agent 编辑桥的当前页语义。 | 后台未保存 tree 页面可被 autosave；聊天不附隐藏页；旧桥类型契约不变。 |
| TB1.5 | 标签条 UI 与清单呈现：高度、显隐、命中、溢出、焦点；可先只做清单，再做条。 | 真实窗口里鼠标切换/关闭/新建、不抢焦点；离屏 frame 有绘制/命中证据。 |
| TB1.6 | 收尾：真实窗口试用、文档（architecture/README 中当前事实）、探针与必要清理。 | 试用后确认；不达标的行为重新开 bug ledger。 |

**改动边界**：

- 新增的标签模型/命令放在 GUI 层（`code/gui/clim-esa/` 内新文件或现有
  [buffer-switch.lisp](../../code/gui/clim-esa/buffer-switch.lisp) 附近），不放进
  `code/document` / `code/base` 的内容模型，也不进 `eikonal.api` 公共契约；这类系统先是
  编辑器内部的展示/打开状态。
- 预计会碰：`buffer-switch.lisp`、`buffers.lisp`、`buffer-list.lisp`、`files-open.lisp`、
  `main-surface.lisp`、`gui-frame.lisp`、`gui-layout.lisp`、`windows-ops.lisp`、
  `chat/chat-page.lisp`、`autosave.lisp`、`page-position.lisp` 及它们对应的系统加载顺序；
  标签条另需一个在布局后装载的新 GUI 文件。
- 不要求改 document 节点/存储、tree 读写 codec、模式模型、聊天模型；只要求这些层提供
  通用的页面 mode、保存、关闭和摘要入口。
- 依赖排序要在实现前重新核对：标签模型会在 tree 页面装载之前被命令引用，可能需要在
  早期文件里留 ftype 或把页面操作放到较晚的 `files` 系统；不要用重复的状态表绕过加载
  顺序。

## 7. 验证口径

按本仓库的规则，GUI 改动要有真实窗口或离屏 frame 证据；纯函数全绿不等价于交互完成。
这些是探针，不写成推送门禁。

**纯层 / 无窗**：

- 标签表顺序稳定、标签号唯一、标签历史去重且不移动表顺序；`FRAME:BUFFERS` 仍是纯
  buffer 投影。
- 同一页面对象不会有两项；路径 + 页面种类查找命中已打开标签；已修改 tree 页面切回不
  重新 parse、不覆盖正文；不同目录同名文件仍是两张标签。
- `C-x b` 空输入不取当前项；关闭后的替换顺序按 §3.4；只有一张标签时关闭后得到新
  scratch；辅助面/临时窗口不登记。
- 自动保存遍历后台标签，但不拍临时页/辅助条；关闭标签后相关清理与监听被释放。

**离屏 frame**：

- scratch → 两个 tree 页面 → 切回：正文、未保存修改、页面 mode、光标位置各自保留。
- `C-x C-f` 打开已经开着的文件：切到原标签，内容不被重新读盘覆盖。
- `C-x C-b` 清单同时列 buffer 与 tree 页面；RET 切换，关闭清单后回到原标签。
- 分窗显示同一标签：两块光标独立；关一块窗格标签仍在；关该标签时两块的显示和视图都
  被清掉并换到替换页。
- 聊天面板在切标签后跟当前页面；隐藏标签的正文不入聊。`C-x C-f` 新标签不触发旧页
  上下文进入新聊天回合。
- 自动保存探针覆盖后台 tree 页；页面位置恢复路径不依赖标签号。
- 旧的 buffer 专用行为回归：`C-x b` 名字/TAB 补全、`C-M-N/W`、分窗、模式设置、关闭
  修改确认、临时窗口恢复、focus 目标、聊天输入框不被当页。

**真实窗口（带标签条时）**：

- 点标签、点关闭、点新建、中键关闭；关闭按钮不误激活；操作后焦点不丢到标签条。
- 溢出、窄窗、不同 DPI/字号下标签条不裁剪文本区、不把标签条画进聊天列；活动标签可见。
- 悬停、移动鼠标不应触发整帧重画或文字区域布局抖动；切标签只应发生既有页面/聊天刷新，
  不因标签条额外做一次全帧重排。标签条不进入光标闪烁或输入法路径。

**记录方式**：

- 每个切片把改动文件、跑过的探针/命令、真实窗口检查、遗留写回本任务 §5。
- 探针可作为 `dev/probes/check-tabs-*.lisp`（纯层）和离屏 frame 探针；真实窗口试用记录
  截图或文字观察，不把「离屏通过」当验收。
- `make test` / `make smoke` / `make doc-refs` 与对应子系统的探针只作为回归证据，不设
  额外门禁。

## 8. 默认值与确认

2026-12-27 作者确认：标签条进入首批；`C-x C-f` 总是开新标签（文件已打开则切回）；
关闭最后一个标签以新 scratch 接替。同日复核后，作者确认打开一个文件也应看到标签条，
因此默认改为始终显示（编辑区可见时，一张标签也显示）；`:auto`（≥2 张）和 `:never`
保留为 `M-x cycle-tab-bar-visibility` 的可选策略。其余按上表实现。

| 议题 | 本文默认 | 备选 |
| :--- | :--- | :--- |
| 标签是什么 | 页面索引，不是布局工作区 | Emacs tab-bar 式工作区（本期不做） |
| 标签条 | TB1.5 做；默认始终显示（一张也显示），位置在编辑列顶部 | 自动 ≥2 / 始终隐藏 |
| `C-x C-f` | 开新标签，旧页留在后台；已有标签则切过去 | 在当前标签内导航（旧页仍需在后台保留） |
| 关最后一个标签 | 确认后新建 scratch 接替 | 继续拒绝关闭最后一个 |
| 新标签位置 | 追加到标签表末尾，切页不移动 | 插到当前标签右侧；或按最近使用排序 |
| 用户可见词汇 | 叫 tab；buffer 仍指 `BUFFER` 对象，命令调用点迁移 | 保留 buffer 命令名，只让实现覆盖 tree 页 |
| 页面范围 | 正常打开入口的 buffer/tree/builder 都是标签；临时页/辅助条不是 | 只把文件页当标签 |

实现结果见 §5.5；真实窗口手试与效果确认仍留给作者。
