# SK1 · Sketch 演示动画对象：移植到 eikonal，用 CLIM 画（design）

> 状态：**完成（2026-12-10，SK1.1–SK1.5；SK1.6 未做）**。方向已确认：鼠标/键盘都在 v1；键盘进入
> image 块后覆盖快捷键，只保留 `C-x`/`M-x` 给编辑器（`C-c`/`C-g` 归 sketch），
> Esc 退出；焦点只看光标是否还在对象上（作者 2026-12-10）。
> 细节与切片见 §6/§7/§9，未决口径见 §11。
>
> 来源：作者 2026-12-10「image 希望支持 vydd/sketch 这样的演示动画对象」，随后
> 明确方向：**不用原样使用 sketch，不要 SDL2/OpenGL 和外挂进程；把 sketch 的
> 编程模型移植进 eikonal，用 CLIM 做演示。**
> 相关：[image/README.md](../../eikonal.eikon/image/README.md)、
> [eikon-mode.md](../eikon-mode.md)、行内对象协议
> （`code/typesetting/clim/inline-objects.lisp`）、surface 动画定时器
> （`code/gui/clim-esa/document-surface-paint.lisp`）、导出
> （`code/export/svg.lisp` 的 `SVG-EMIT-INLINE-OBJECT`）。

**一句话**：做一个 `eikonal.sketch` 包，把 sketch 的 `defsketch` / `setup` /
`draw` / pen / 形状 / 变换这套 API 重新实现成 **CLIM 绘制调用**；文档里放一个
`sketch-object` 行内对象，按现有 surface 动画时钟逐帧重画它的矩形，导出时走现有
`draw-inline-object` → 录制流 → SVG 的路径。不碰 SDL2/GL，不开第二个事件循环。

## 1. 为什么这次能行

- 行内对象协议已经齐了：`inline-object-metrics`（宽/ascent/descent）+
  `draw-inline-object (object stream x y ascent)`；图片、公式、引用都走它。
- surface 已经有动画时钟：`animated-inline-object-p` / `-frame-token` /
  `-next-delay`，**只重画对象那块矩形**，20fps 上限，滚出视口就停
  （`document-surface-paint.lisp` §动画时钟）。
- 导出层会把行内对象画进离屏录制流再吐 SVG（`svg-emit-inline-object`），
  所以只要对象用 CLIM 基本图元画，**PDF/SVG 里就是矢量**，不用另做快照。
- CLIM 和 SVG 在这里都是 y 向下，sketch 默认的 y 轴语义能直接对上。
- 没有 SDL2/GL 依赖、没有事件泵冲突、没有 IPC；演示和编辑器共用同一个 medium。

## 2. 包与分层

- **`eikonal.sketch`**（新核心系统，`code/sketch/`）：Processing 风格 API +
  帧状态 + 把一帧画到 CLIM stream。只依赖 `eikonal.clim`（图元/变换/字体），
  不认识 document。
  - `packages.lisp`、`color.lisp`、`pen.lisp`、`matrix.lisp`、`shapes.lisp`、
    `sketch.lisp`（`defsketch`/生命周期）、`render.lisp`（帧 → CLIM）。
- **`eikonal.eikon`**：`sketch-object` 行内对象 + 页面操作符 + 保存/读取 +
  `M-x` 命令 + 动画钩子。依赖 `eikonal.sketch`。
- 清单 `:systems` 加 `eikonal.sketch`；README/`documentation/eikon-mode.md` 同步。

## 3. 移植的 API（v1 子集）

```lisp
(defsketch wave ((width 480) (height 320) (fps 20) (amplitude 80))
  (background (rgb 18 18 24))
  (with-pen (make-pen :fill (rgb 80 200 255) :stroke nil)
    (circle (+ (/ width 2) (* amplitude (sin *time*)))
            (/ height 2)
            40)))
```

- 生命周期：`defsketch` 生成类 + `prepare`/`setup`（第一次画前一次）/`draw`
  （每帧一次）/可选 `update`（每帧画之前一步）。`*sketch*`、`*frame*`、
  `*time*`、`*delta*` 在 `draw` 里可用。
- pen / 颜色：`make-pen`、`with-pen`、`with-fill`、`with-stroke`、`no-fill`、
  `no-stroke`、`background`；`rgb`/`gray`/`alpha` 映射到 CLIM ink。
- 形状：`rect`、`circle`、`ellipse`、`line`、`polyline`、`polygon`、`ngon`、
  `text`、`image`（吃 `image-object` / pattern）。v1 不做 `path` 的完整
  bezier 语义，需要时再加。
- 变换：`with-translation`、`with-rotation`、`with-scaling`、
  `with-transformation`、`push-matrix`/`pop-matrix`，映射到 CLIM
  transformation 栈。
- 字体：`with-font` / `:text-style`。
- v1 **不做**：channels、声音、`copy-pixels` 累积画布。鼠标见 §6，键盘见 §7。

## 4. 对象与文档格式

```lisp
(sketch "demos/wave.lisp" :class "WAVE"
        :width 480 :height 320 :fps 20
        :params (:amplitude 80) :alt "wave demo")
```

- 页面里只存**路径 + 类名 + 参数 + 盒尺寸 + fps + alt**，**不存 Lisp 代码**，
  读取时不 load/eval。类已在用户 image 里时也可以只写 `:class "WAVE"`。
- 打开文档：对象是**惰性**的——画占位框 + 「sketch 未运行：M-x
  sketch-run-at-point」。绝不因为打开 `.eikon` 就执行代码。
- `M-x sketch-run-at-point`：显示要加载的文件路径并确认，`load` 后
  `(make-instance class ...)`、跑 `setup`、开始播放；缺文件/类/编译错都进
  `%failure`，占位框写原因。
- `.eikon` 保存写回短名 `sketch`；`make-sketch` 仍是 Lisp 构造器。

## 5. 播放与绘制

- `inline-object-metrics` 用对象自己的 width/height（固定盒，不随帧重排）。
- `draw-inline-object`：`(with-clipping-region ...)` 到盒内，调
  `eikonal.sketch:render-sketch-frame` 画当前帧；未运行时画占位/原因。
- 新增一个核心钩子 **`animated-inline-object-tick`**（默认 NIL）：
  surface 的 tick 在比较 `frame-token` 之前对每个可见动画对象调一次；
  sketch 在这里 `update` 一步、`incf *frame*`、推进 `*time*`。**不能在
  `frame-token` 里推进**，因为 token 在绘制/登记/调度时都会被读，会多步。
- `frame-token` = 帧号；`next-delay` = 1/fps（surface 仍封顶 20fps）。
- 暂停/恢复/重置：`M-x sketch-pause/resume/reset-at-point`，对应
  `%running`/`%paused` 与 `setup` 重跑。
- 性能边界：每帧形状数上限（例如 2000）与帧时间检查；超限停止并写原因，
  不让一条坏 demo 把 frame 线程卡死。绘制只在 frame 线程，无后台线程。
- 确定性：默认有状态（照 sketch）；另给 `:deterministic t` 约定 `draw` 只依赖
  `*frame*`/`*time*`，导出和 seek 用得上。随机数用对象自己的
  `*random-state*`，同一 seed 可复现。

## 6. 鼠标交互

**考虑了，而且是 v1 的一部分。** 没有它，演示只能“看”；有它，才能像
Processing/sketch 一样点、拖、hover。

### 6.1 现有指针路径（要接的地方）

- **按下**：`document-surface-note-press` → `document-surface-click`
  （`code/gui/clim-esa/document-surface-hit-test.lisp`）；命中对象且
  `document-surface-object-editable-p` 时调
  `inline-object-click (object pane line column x y)`。x/y 是**对象左上角**起算的
  像素、y 向下（和 sketch 一致）。只读/演示文档由 translator
  `com-click-inline-object` 走同一个 `inline-object-click`。
- **移动**：`pointer-motion-event` 现在只做“按住拖选区”，没有对象级 motion。
- **松开**：只清拖动锚点。
- 语义差：`inline-object-click` 的时机是**按下**；sketch 的 `on-click` 是**松开**。
  移植时要拆成 down/move/up 三个事件，`on-click` 在 up 时发。

### 6.2 要加的核心协议（typesetting/clim）

新增默认 NIL 的泛函数，只让“自己收鼠标”的对象实现：

- `inline-object-mouse-p (object)`：本对象是否要收鼠标（sketch 只有**正在运行**
  且声明了鼠标 handler 时才为真）。
- `inline-object-mouse-down (object pane x y button)` /
  `-move` / `-up`：对象局部坐标、y 向下。
- `inline-object-hover (object pane x y)`：未按下时的移动；demo 声明 `:hover t`
  才收，避免每个对象都随鼠标重画。
- 可选 `inline-object-wheel (object pane x y delta)`：demo 声明 `:wheel t` 才
  消费，否则滚轮仍滚页面。

pane 上加一个 **pointer capture** 槽（对象 + 盒原点 + 显示缩放）：press 命中
`inline-object-mouse-p` 的对象时调 down、记 capture，并**跳过选区/光标**；
motion 在 capture 时调 move；release 调 up 后清 capture。capture 期间鼠标离开
对象盒也继续送坐标（和 sketch 一样，不夹紧），这样拖到盒外再松开仍然成立。

两个 press 入口（pane 的 `document-surface-click` 与 translator
`com-click-inline-object`）必须共用同一个 helper，否则一次按下会发两遍 down。
测试里要专门断言“按一下只收到一个 down”。

### 6.3 移植 sketch 的输入 API

- `on-click` / `on-middle-click` / `on-right-click`（左/中/右键**松开**）。
- `on-mouse-button button state x y`，再分发到
  `on-mouse-left/…` → `on-mouse-left-down` / `-up`（照 sketch 的层次）。
- `on-hover x y`、`on-enter` / `on-leave`（进入/离开对象）。
- 对象访问器：`mouse-x`、`mouse-y`、`mouse-down-p`、`mouse-button`，
  以及 `pmouse-x`/`pmouse-y`（上一帧，方便做速度/拖尾）。
- 和 sketch 一样：输入方法里只改状态，**不直接画**；下一帧 `draw` 读状态。
  我们额外允许输入后请求一次重画，但绘制仍只走 `draw`。

### 6.4 刷新、暂停与冲突

- 输入改变状态后重画**对象那块矩形**（现有 `document-surface-repaint-rect`），
  不整页刷新；hover/motion 事件用“标脏 + 下一拍”合并，避免鼠标一动就重画几十次。
- 动画暂停时鼠标仍然有效（暂停只停自动推进）；点一下只重画一帧。
- Shift+左键仍走文本选区，不抢给 demo；裸左键给 demo。右键/中键只在 demo
  有对应 handler 时消费，否则留给上下文菜单。
- 演示/只读文档里也能点（translator 路径本来就不要求可编辑）；但 `M-x`、
  迷你缓冲等模态输入在时，指针事件不会到 pane，不用特殊处理。
- 滚出视口后不再排 tick，也就收不到 hover；capture 中的拖动仍应一直送到
  release。

### 6.5 和键盘的关系

鼠标交互和键盘焦点是两件事，但共用“这个对象正在被操作”的状态：在 demo 上按下左键
会同时把键盘焦点给它（见 §7.1），`Esc` 退出。未运行的对象既不吃鼠标也不吃键盘。

## 7. 键盘交互（方向已确认）

**已确认（作者 2026-12-10）**：

1. 进入 image 块（sketch 对象）之后，**快捷键被 sketch 覆盖**，`Esc` 退出。
2. `C-x` / `M-x` 仍归编辑器。
3. `C-c` / `C-g` **不保留**，v1 也归 sketch；只有 `C-x`/`M-x` 两个编辑器前缀。
4. 焦点**只按“光标是否还在 sketch 上”判断**，不按命令类型：`C-x`/`M-x` 执行完
   命令后光标仍在对象上就保留焦点；命令把光标/选区移走、换 buffer/pane 或对象
   停止，焦点自动失效。

**键盘也在 v1 范围里。** 路径和鼠标不同：键盘走命令表/命令循环。公式编辑器已经
解决过同一个问题，照它的做法最稳：

- 焦点状态挂在 **view state 的包私有槽** `api:view-state-package-state`
  （键 `+sketch-focus-state-key+`）；`eikonal.math` 的 `formula-edit-state` 就是
  这么放的（`eikonal.math/formula.lisp:583`）。
- `api:session-command-table-override` 方法在焦点活着且文档光标还在 sketch 上时
  返回 `sketch-keys-table`，否则 NIL（`eikonal.math/editor-table.lisp:106` 是
  同一个模式）。
- `sketch-keys-table` 用 `make-command-table :inherit-from (document-editor)` 建；
  不绑 `C-x`/`M-x`，它们仍解析到编辑器的前缀命令。

### 7.1 焦点模型

- 只有**正在运行**的 demo 能被聚焦。进入方式：在 demo 上单击（鼠标 down 同时置
  键盘焦点），或 `M-x sketch-focus-at-point`。
- 聚焦时：对象画 2px 焦点框；`draw` 里 `*focused*` 为真；mode line 显示
  `SKETCH KEYS`；`inline-object-caret-p` 建议返回真、隐藏块光标，避免和 demo
  自己的光标混淆。
- 退出：`Esc`（`sketch-keys-table` 里绑 `com-sketch-exit`，优先于继承的
  `com-focus-escape`）、点击别处、`M-x sketch-blur`、对象停止/出错。退出时清
  view-state 焦点、把文档光标放到对象后面、重画对象擦掉焦点框。
- 光标离开对象后 `session-command-table-override` 自然不再生效；下一次绘制把
  焦点框擦掉，不需要额外的全局钩子。
- **焦点保留规则（已确认）不是命令白名单**：`C-x`/`M-x` 执行完仍保留焦点，只要
  文档光标还在这个对象上；命令把光标/选区移走、换 buffer/pane、对象停止就自动
  失效。实现上就是 `sketch-focus-active-p` = 状态存在 **且** 光标还落在对象节点
  上，与 `eikonal.math` 的 `formula-edit-state-caret-on-formula-p` 同构。
- 换 buffer / 关窗 / 停 demo 必须清状态（状态挂在 view-state 上，随会话走，
  不会串到别的会话）。
- **未聚焦的 sketch 不吃任何键**：打字、方向键、Enter 都是普通文档编辑。

### 7.2 路由：临时命令表（v1）

一次覆盖全部快捷键，而不是逐个实现行内对象协议：

| 按键 | sketch 映射 |
| :--- | :--- |
| 可打印字符 32–126、空格 | `com-sketch-type` → `on-text` + 合成 `on-key` |
| `←→↑↓`、Home/End、PageUp/PageDown | `on-key :left/…/:home/:end/:pageup/:pagedown` |
| Backspace/Delete、Enter、Tab、Insert | `on-key :backspace/:delete/:return/:tab/:insert` |
| F1–F12 | `on-key :f1`…`:f12` |
| `C-a`…`C-z`（除 `C-x`）、`C-0`…`C-9` | `com-sketch-key` + `*modifiers*` |
| `M-<char>`（除 `M-x`） | `com-sketch-key` + `*modifiers*` |
| `Esc` | `com-sketch-exit` |

- 没绑的键仍落回继承表，不会把编辑器锁死。已在表里的键不会再进文档：打字不会
  漏进正文，方向键不会同时移光标。
- `C-x`/`M-x` 不绑，前缀照旧。`C-c`/`C-g` **已确认不保留**，v1 归 sketch；
  只保留 `C-x`/`M-x` 两个编辑器前缀；需要编辑器命令时 Esc 退出焦点。
- 焦点是否保留不看命令类型：执行完 `C-x`/`M-x` 命令只要光标还在对象上就继续
  拦截按键；光标被命令移走就自然落回普通编辑（见 §7.1）。
- 键名映射用 `keyboard-event-key-name` / `keyboard-event-character` /
  `key-modifier-keywords`；`on-key` 收关键字（`:a`、`:left`、`:space`…），
  `on-text` 收字符。
- **v1 限制**：命令表一次按键只给一个动作，没有真实 key-up；`on-key` 的 down/up
  是合成的，`key-down-p` 只适合点按，不适合长按。真实 key-up 见 §7.3。
- 只读/演示文档：表覆盖不要求文档可编辑，`M-x sketch-focus-at-point` 就能进；
  退出后翻页键等恢复。

### 7.3 完整捕获（可选，SK1.6）

需要真实 key-up/按住状态、或命令表覆盖不到的边角的“游戏式” demo：

- `M-x sketch-play-at-point`：像 isearch 一样进入 `read-gesture` 输入循环
  （`isearch.lisp`、`help-commands.lisp` 已有先例），每次按键直接交给
  `on-key`/`on-text`；`Esc`/`C-g` 退出；mode line 显示 `SKETCH PLAY`。
- 循环遇到 `C-x`/`M-x` 时先 `unread-gesture` 再把控制权交回编辑器，作者要求的
  “前缀归编辑器”在模态模式里也成立。
- key-up：Silex 后端**有** `key-release-event`
  （`eikonal.clim/silex/windowing/events.lisp`），但 `read-gesture` 是否把 release
  交给应用要先写探针；确认不了就退化为每个 press 合成一次 up，并明说限制。
- 循环期间动画 tick 要继续：`read-gesture` 会处理 timer/event；若不会，用
  `:timeout` + 手动处理下一事件的循环（isearch 有先例）。

### 7.4 与鼠标/文本编辑的关系

- 点击运行中的 sketch（鼠标 down）同时置键盘焦点；Esc 退出后点击别处恢复文本编辑。
- 未聚焦时行内对象按键协议保持现状（公式等不受影响）；sketch 的焦点路由是
  **会话级命令表覆盖**，不修改 `document-surface-try-inline-object-*` 那一串
  可编辑性判断。
- 焦点状态不写进文档、不进 `.eikon`，只是 view 状态；重新打开页面时 demo 仍是
  惰性的，需要显式 run/focus。

## 8. 导出

- SVG/PDF：导出层把 `draw-inline-object` 画进离屏录制流再发射 SVG，所以
  矢量图元（线、圆、多边形、文字）**直接是矢量**；`image` 会作为嵌入 PNG。
- 导出取哪一帧：默认第 0 帧（`setup` + 一次 `draw`）；可加 `:snapshot-frame N`。
  动态演示导出成静态快照是合理口径，文档里写清。
- LaTeX：走现有行内对象导出，得到首帧 PNG/矢量。

## 9. 切片

- **SK1.1（渲染核心）**：`eikonal.sketch` 系统；`defsketch`、帧状态、pen/
  颜色/形状/变换；`render-sketch-frame`。测试用
  `eikonal.clim.raster-image:make-raster-device`（无窗口）渲染一帧，断言尺寸/
  关键像素；导出测试断言录制流里有对应图元。
- **SK1.2（文档对象）**：`sketch-object` + 页面操作符 + 保存/读取 + 占位 +
  `M-x sketch-run/pause/reset`；`animated-inline-object-tick` 钩子；live 窗口
  里 20fps 播放、滚出停。
- **SK1.3（鼠标交互）**：`inline-object-mouse-p/-down/-move/-up/-hover`、
  pane 的 pointer capture、sketch 的 `on-click`/`on-mouse-*`/`on-hover` 移植、
  只重画对象矩形；按下只发一次 down 的回归测试。
- **SK1.4（键盘交互，v1）**：view-state 焦点状态（`api:view-state-package-state`
  + `+sketch-focus-state-key+`）；`session-command-table-override` 返回
  `sketch-keys-table`；表覆盖可打印字符/方向/编辑键/Tab/F 键/修饰组合，`C-x`/`M-x`
  不绑；`com-sketch-exit`（Esc）；焦点框、mode line、`inline-object-caret-p`；
  点击/`M-x sketch-focus-at-point` 进入；换 buffer/停 demo 清状态；验收测试。
- **SK1.5（打磨）**：形状/时间预算、错误显示、`image`/`text`、`snapshot-frame`、
  导出、文档与 README。
- **SK1.6（可选）**：`M-x sketch-play-at-point` 完整捕获（真实 key-up/按住状态；
  `C-x`/`M-x` 仍 `unread-gesture` 交回编辑器）、channels/累积画布、更多 sketch
  API（path/bezier 等）。

## 10. 判据

- 不加载 sketch、不依赖 SDL2/GL；`eikonal.sketch` 只依赖 `eikonal.clim`。
- 打开含 sketch 的 `.eikon` 不执行任何代码；显式 run 才加载。
- 有/无 CLIM 窗口都能测：无窗口用 raster device 渲染，有窗口 20fps 播放且
  滚出视口停止。
- 鼠标：press/drag/release 的局部坐标、y 向下、缩放换算正确；一次按下只发一个
  down；拖拽不启动文本选区；hover 只重画对象矩形；暂停时点击有效；只读/演示
  文档里也能点。
- 键盘：进入焦点后所有绑定的快捷键都进 sketch，打字不漏进文档、方向键不同时移
  光标；`C-x`/`M-x` 前缀仍解析到编辑器；`C-c`/`C-g` 进 sketch；Esc 退出焦点并
  恢复普通编辑；未聚焦时所有键行为与没有该对象一致；只读/演示文档可显式聚焦。
- 焦点保留：用 `C-x`/`M-x` 执行命令后光标没动 → 焦点仍在、下一键仍进 sketch；
  命令把光标/选区移走或换 buffer → 焦点失效、`sketch-keys-table` 不再生效、
  焦点框消失。
- 导出 SVG/PDF 里是矢量图元；`check-eikon-format`、`make test` 不回归。
- 一条 demo 每帧有形状/时间上限，超限只停该对象，不卡编辑器。

## 11. 开放问题

1. API 范围：先做上面这批图元够不够？有没有必须的 sketch 函数（例如
   `path`/`bezier`、`with-shape`、`push-pop-pen`）？
2. 演示代码只认文件路径 + 已注册类，还是也允许 `.eikon` 内联源码？
   建议只认路径/已注册类，内联源码等于打开文档执行 Lisp。
3. 是否需要“演示模式”下自动运行（显式信任整份文档之后）？还是永远手动 run？
4. 对象盒尺寸是否允许 `:fit`（按 sketch 的 width/height 自动）与用户改宽
   （缩放画面）同时存在？
5. 鼠标策略：Shift+左键留给选区、裸左键给 demo，可以吗？hover 默认关、
   demo 用 `:hover t` 开，够不够？右键/中键和滚轮默认不抢，是否要按 demo
   声明逐项打开？

键盘口径已定，不再列为开放问题：进入 sketch 后只保留 `C-x`/`M-x`，`C-c`/`C-g`
也归 sketch；Esc 退出；焦点只看光标是否还在对象上（见 §7）。

## 12. 结果（2026-12-10）

状态：**完成（SK1.1–SK1.5）**；SK1.6（`M-x sketch-play-at-point` 完整捕获、
真实 key-up、channels/累积画布、path/bezier 等更多 API）按原计划留作可选，未做。

### 改了什么

核心仓（提交 `feat(sketch): add eikonal.sketch and inline mouse/keyboard protocols`）：

- 新系统 `eikonal.sketch`（`code/sketch/`，只依赖 `eikonal.clim`）：
  - `packages.lisp`、`conditions.lisp`、`color.lisp`、`pen.lisp`、`matrix.lisp`、
    `shapes.lisp`、`sketch.lisp`、`input.lisp`、`render.lisp`；
  - `eikonal.sketch/user` 便利包（形状/颜色/`*time*` 不限定）；
  - `eikonal.sketch/tests`（raster device 离屏，48 项）与
    `dev/probes/check-sketch.lisp`；
  - `defsketch` 生成类 + `draw`，`setup`/`update` 可选；pen/颜色/形状/变换/
    字体/文本；帧预算（形状 2000 / 单帧 0.25s）与失败原因；
  - 输入协议：`on-click`/`on-mouse-*`/`on-hover`/`on-enter`/`on-leave`/
    `on-key`/`on-text`，`mouse-x`/`mouse-down-p`/`pmouse-*`/`key-down-p`。
- 编辑器协议/管线：
  - `animated-inline-object-tick`（绘制前推进；token 只读）；
  - `inline-object-mouse-p/-down/-move/-up`、`inline-object-hover-p/-hover/
    -pointer-leave`；
  - pane 指针捕获槽 + `document-surface-inline-mouse.lisp`（一次按下只发一个
    down、拖动不拉选区、拖出对象盒继续送、hover 50fps 节流）；
  - `session-plugin-command-table` 注册表（不覆盖 math 的 `session-command-
    table-override` 方法）；`focus-target` 在模式表之前问它；
  - `documentation/eikon-mode.md` §13、`documentation/systems.md`、
    `documentation/project-index.sexp`、`CHANGELOG.md`。

eikonal.eikon 仓（提交 `feat(sketch): .eikon sketch-object with lazy run,
mouse and keyboard focus`）：

- `sketch.lisp`：`sketch-object`（来源/类名/盒/fps/params/alt/snapshot-frame；
  运行状态只在 view）、页面操作符 `sketch`、`make-load-form`、惰性占位、
  `sketch-object-run/pause/resume/reset/stop`、鼠标方法、焦点状态/命令表/
  provider、Esc 退出、焦点框、`inline-object-caret-p`；
- 命令：`sketch-insert`、`sketch-run/pause/resume/reset/stop-at-point`、
  `sketch-focus-at-point`、`sketch-blur`（进 `:commands` 与
  `eikonal-package.sexp`）；kind `:sketch` 与 provider 随 eikon 卸载；
- `demos/wave.lisp` + `demos/wave.eikon`；README 更新；
- `tests/check-sketch.lisp`（30 项）、`tests/sketch-wave-demo.lisp`、
  `tests/sketch-input-demo.lisp`。

### 跑过的命令与数字

- `make test-fast` → 231/0，TEST-FAST-OK（1974 ms）。
- `make test` → 383/0，TEST-OK（5988 ms）。
- `dev/probes/check-sketch.lisp` → 48/0。
- `eikonal.eikon`：`tests/check-sketch.lisp` → 30/0（页面往返/惰性/运行/tick/
  离屏像素/一次 down/键盘投递/焦点 provider/绑定表）；`check-eikon-format`
  → 42/0；`check-eikon-package` → 11/0。

### 与设计的偏差 / 遗留

- **导出取当前帧**：没运行的对象导出占位，导出器不会替你 `load`（保留「打开文档
  不执行代码」）。`:snapshot-frame N` 已实现为「运行后从第 0 帧推进到 N 帧」。
- **mode line 的 `SKETCH KEYS` 没做**：状态栏标签是 buffer mode 名，没有按焦点
  覆盖的钩子；视觉提示目前是对象上的 2px 焦点框 + 隐藏方块光标。要加需在
  gui.lisp 的 info 行引入一个 provider（未做，避免为 SK1 动状态栏）。
- **hover/键盘没有真窗口回归**：`check-sketch` 用对象协议与 gesture 查询验证；
  真窗口的拖动/按键链路按设计仍需人工试用（本环境没有可用窗口）。
- `rgba` 的 alpha 在当前 raster 后端按实色画（CLIM uniform compositum 已生成，
  后端忽略 alpha）；SK1.5 只保证 API 与不透明路径。
- 滚动中拖动依赖捕获时记的版面原点；版面在拖动中重排（窗口改变宽度）时局部
  坐标会以旧原点为准，松开后恢复。v1 未做重排追踪。
