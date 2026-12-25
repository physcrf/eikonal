# eikonal 路线图（远期规划）

> 状态：current；最后核对：2026-12-25。
> 定位：只记录**暂不执行、未排期**的远期方向。这里不是任务队列，不承诺时间，
> 也不默认开工；真要执行时按 [tasks/README.md](tasks/README.md) 另建任务页，并从
> 本页移出。当前任务队列见 [tasks/README.md](tasks/README.md)。
> 2026-12 收敛路线图已完成并归档，本页不重开其中已完成的条目；历史查 git 提交
> 历史。当前没有正在推进的远期条目：下面有 MF3、RD7、EX6、ST1 与 RD9 五条暂不执行的规划。

## 0. 远期条目

| 编号 | 方向 | 状态 | 记录位置 |
| :--- | :--- | :--- | :--- |
| MF3 | 数学字体路线：HarfBuzz/OpenType MATH 与换字体 | 远期规划（暂不执行） | §1 |
| RD7 | 框架层呈现优化：页面/slab 纹理与 scroll-aware present | 远期规划（暂不执行） | §2 |
| EX6 | 导出输出记录协议：SVG/PDF 共享公式轮廓翻译 | 远期规划（暂不执行） | §3 |
| ST1 | 存储结构：分块持久节点序列与文本分块 | 远期规划（暂不执行） | §4 |
| RD9 | 规模文档的增量布局与分配/GC | 远期规划（暂不执行） | §5 |

## 1. MF3 数学字体路线：HarfBuzz/OpenType MATH 与换字体

> 状态：**远期规划（暂不执行，未排期）**。不开任务窗口、不改代码、不承诺实施。
> 来源：作者 2026-12-21 连续追问 Pango、HarfBuzz 对 eikonal.math 的帮助，并明确
> 以后需要更换数学字体。
> 范围：未来数学字体的来源、字体数据读取、OpenType MATH 和字形 shaping；默认
> Computer Modern/TFM 路径保持不变。不含公式盒布局、TeX spacing、断行、光标/选区
> 和现有 PNG/SVG 绘制语义的改写。
> 边界：本路线不要求在 RD4 的呈现效率任务里引入 HarfBuzz 或 Pango，也不改变 RD4
> 「当前效率杠杆不在文字整形」的结论。
> 相关：[typesetting.md](typesetting.md)、[math-mode.md](math-mode.md)、
> [math-font.lisp](../code/math/typesetting/math-font.lisp)、
> [render.lisp](../code/math/typesetting/render.lisp)、
> [ams-unicode-targets.lisp](../code/math/ams-unicode-targets.lisp)。

### 1.1 一句话

以后换字体时，由 HarfBuzz 负责 OpenType 字体数据和字形 shaping，由
eikonal.math 继续负责数学布局；不手写 OpenType 解析器，也不把 Pango 当作数学
后端。

总的说：**HarfBuzz 对 eikonal 有用**（主要在将来的 OpenType MATH/字体层），
**Pango 对数学布局没有必要**，也不值得作为直接依赖引入；只有将来普通文字需要
完整的 fallback/bidi 文本布局时，才需要单独评估 Pango。现有 SVG 导出经
`rsvg-convert` 间接使用 Pango 的情况不变。

### 1.2 现状

- 当前数学字体是 TeX 度量的 CM/TFM 模型：`math-font` 保存字符宽高深、斜体
  校正、参数表、字号变体和 extensible parts；公式盒布局、样式、间距和断行由
  `eikonal.math.typesetting` 自己完成。
- 当前没有 OpenType MATH 字体后端，也没有 HarfBuzz 依赖；普通文字的字形/字体
  解析走 FreeType、zpb-ttf 和 Fontconfig。
- Pango 只在 SVG `<text>` 经 `rsvg-convert` 的路径里间接出现；数学结构不在
  Pango 里。`fonts.conf` 已记录 librsvg/Pango 对光学字号别名解析不了，需要做
  family 映射。
- 以后支持 New Computer Modern Math、Latin Modern Math、STIX Two Math 这类带
  OpenType `MATH` 表的字体，不能只替换字体文件：还需要字体数据读取、
  Unicode/数学字母映射、脚本样式、变体/拼接策略，以及与现有盒布局的度量接口。

### 1.3 首轮可行性摸底（2026-12-21，只读探针）

对当前可用字体和 eikonal 的 AMS Unicode 目标表做过核对，**仅为规划证据，没有
实施 OpenType 后端**：

- **New Computer Modern Math**（`NewCMMath-Regular.otf`，GUST Font License）有
  `MATH` 表，覆盖当前 eikonal AMS Unicode 目标表的 206/206 项；NewCM 文本有
  08/10pt 光学尺寸，数学 face 目前只有 Regular/Book/Bold，没有单独的 7/5pt
  数学光学设计。它能作为 CM + AMS 的 OpenType 候选，但度量和字形设计不等于
  现有 CM/TFM。
- **Latin Modern Math**（项目已自带）有 `MATH` 表，但当前 AMS 目标缺失 24/206；
  不能在不补字形的情况下作为 CM + AMS 的唯一替换。
- **MnSymbol** 的 OpenType face（5–12pt 与 Bold）**没有 `MATH` 表**；当前
  MnSymbol 模式已经采用「TFM 度量 + OTF 轮廓」的混合方式。若将来要求公式完全
  走 OpenType MATH 度量，必须为它补 `MATH` 表或接受继续保留 TFM。
- **STIX Two Math** 有 `MATH` 表且覆盖当前 AMS 目标，但数学字形设计与 CM 不同，
  只能作为另一套字体目标，不是 CM 的无缝替换。

因此「当前 TeX 字体全部切到 OpenType」要拆成两句：**CM/AMS 可以换成带 `MATH`
的 OpenType 字体（NewCM 最接近 CM）；MnSymbol 目前只能继续混合或另做 MATH 表。**
仅把 Type1/TFM 轮廓包成 OTF 不会得到数学数据，也不会改变布局模型。

### 1.4 如果将来执行，倾向的路线

#### 字体层用库

- **HarfBuzz**：读 `cmap`、OpenType 特性、`MATH` 表；需要时做受控的 shaping。
  `hb_ot_math_*` 覆盖数学常量、斜体校正、accent 附着、glyph kerning、字号变体
  和可伸缩字形 assembly。官方文档明确说它只提供数据读取，不实现数学布局，见
  [hb-ot-math](https://harfbuzz.github.io/harfbuzz-hb-ot-math.html)。
- **FreeType 或现有 zpb-ttf**：取字形轮廓、栅格化和基础度量。轮廓仍从字体取，
  HarfBuzz 只给 glyph ID/数据，不负责生成轮廓。
- **Fontconfig**：只在查找/管理字体时使用；公式应固定字体文件与 face，不能
  依赖系统 fallback 决定公式字体。
- **不手写** OpenType 容器、`cmap`、GSUB/GPOS、`MATH`、变体字体和子集化解析；
  这些正是 HarfBuzz 已经覆盖、自己写会持续踩字体兼容性坑的部分。

#### 布局和语义仍归 eikonal

- HarfBuzz **不是数学排版引擎**：不解析 TeX/MathML/Unicode math，不负责分数、
  根号、上下标、矩阵、公式间距和断行，也不做 bidi 或字体 fallback。
- eikonal 继续掌握盒布局、math style、spacing、断行、结构光标和命中测试。使用
  外部数学引擎会丢掉交互式编辑所需的公式树与盒映射，因此不作为本路线的主方案。
- TeX 命令/数学类别/正体-斜体-粗体-花体等语义仍映射到 Unicode 和字体；ASCII
  字符不会因为选了数学字体就自动变成数学斜体。`ssty` 等特性按公式层级的需要
  显式请求。
- 不把整条公式交给 unrestricted shaping：公式符号的间距由 eikonal 控制，只对
  受控的 atom/文字 run 使用 shaping，避免 ligature/kerning 改变数学间距。
- 公式内缺字**明确报错**（可见缺字盒和诊断），不静默 fallback；普通文字的
  fallback/bidi 若以后需要，另走 Pango 或 ICU/FriBidi 等文本层方案。

#### 两条换字体路线

| 路线 | 适用 | 字体数据来源 | HarfBuzz |
| :--- | :--- | :--- | :--- |
| A. TeX/TFM 字体 | 换另一套 TeX 数学字体，保持 TeX 度量语义 | TFM/TeX 度量与字形表 | 不需要 |
| B. OpenType 数学字体 | 支持任意带 `MATH` 表的现代数学字体 | HarfBuzz `cmap`/GSUB/GPOS/`MATH` | 需要 |

两条路线不混用度量：一个公式固定一个 metric backend；不能在同一条公式里悄悄
混用 TFM 和 OpenType 的宽高深。

### 1.5 库和工具定位（如果将来做）

| 组件 | 定位 | 本路线中的使用 |
| :--- | :--- | :--- |
| HarfBuzz | 字形 shaping + OpenType `MATH` 数据 | 路线 B 的核心字体层依赖 |
| FreeType / zpb-ttf | 轮廓、栅格化、基础度量 | 继续用，不重写 TrueType/CFF 解析 |
| Fontconfig | 字体查找和系统 fallback | 发现字体；公式固定文件/face |
| Pango | 文本布局、fallback、bidi | 只用于普通文字或 `\text{}`；**不读 MATH、不做公式布局** |
| ICU / FriBidi + libunibreak | bidi、分段、断字 | 只有不引入 Pango 时才考虑 |
| cl-harfbuzz | Common Lisp 的 HarfBuzz 绑定 | 先核对是否覆盖 `hb_ot_math_*`；否则用 CFFI 薄封装所需 API |
| MicroTeX / MathJax / KaTeX | 完整公式渲染库/参考实现 | 只在将来决定替换现有数学布局时评估；不是字体后端 |
| TeX/LuaTeX/XeTeX | 权威参考实现 | 作基准和导出对照，不嵌入编辑内核 |
| fontTools / hb-subset / hb-view | 离线检查、度量和子集化工具 | 开发/导出期工具，不作运行时依赖 |

### 1.6 将来可能的工作包（当前不拆任务、不排期）

这些只是将来如果要开工时的备选拆分；当前没有对应任务页，也不按优先级调度。

| 工作包 | 将来开工时的出口 |
| :--- | :--- |
| MF3.1 目标与范围 | 选定首批目标字体（例如 New Computer Modern Math / Latin Modern Math / STIX Two Math）、用途和许可证边界；明确 CM/TFM 的默认地位 |
| MF3.2 HarfBuzz 绑定与字体探针 | 核对 cl-harfbuzz 的 MATH/变量字体覆盖；必要时 CFFI 薄封装；headless 探针能报告 `has_data`、常量、variant、assembly 和斜体校正 |
| MF3.3 字体度量接口 | 把当前 TFM 专用的度量访问收成可替换接口；TFM backend 行为不变；OpenType face 能产出供盒布局读取的宽高深、参数和字形映射 |
| MF3.4 变体、拼接与重音 | 字号变体、可伸缩定界符/根号、italic correction、accent attachment 的选型和拼接策略有对照与探针 |
| MF3.5 样式与字母映射 | Unicode 数学字母、正体/斜体/粗体/花体、脚本样式和缺字诊断打通；不把 ASCII 当数学斜体 |
| MF3.6 文字 shaping 与 fallback（可选） | 只为 `\text{}` 等文字 run 接入受控 shaping；fallback/bidi 策略明确，不动公式符号的布局间距 |
| MF3.7 编辑面与导出一致性 | 同一度量在 GUI、SVG、PDF 一致；导出采用轮廓或可控的子集嵌入；真实窗口/离屏 frame 证据齐 |
| MF3.8 验收与默认定案 | 与 TeX 基准的差异分「字体设计差异/引擎差异/缺字」记录；决定是否默认、是否开放用户选字体；保留回退路径 |

### 1.7 将来开工时的验收口径

- 默认 CM/TFM 路径不受影响；不改变现有公式缓存、断行、光标/选区、导出视觉
  的基线。
- 目标字体有可重复的探针输出：MATH 常量、italic correction、accent attachment、
  variants、assembly 的值和字体/版本/文件哈希可追溯。
- OpenType 路线不依赖 TFM 专用假设；每个公式固定 metric backend，缺字不静默
  fallback。
- 公式仍由 eikonal 盒布局控制；shaping 只作用于受控 run，切换字体不改变
  math class 的 spacing/换行语义。
- GUI 变化有真实窗口或离屏 frame 证据；纯层数值通过不等于编辑交互通过。
- SVG/PDF 的度量与 GUI 同源；轮廓/字体嵌入可重复，不因 rsvg/Pango/Fontconfig
  的系统选择漂移。
- 新依赖有许可证和版本记录；不以效率为理由把它们混进 RD4。

### 1.8 真要开工时要先定的问题（现在不决策）

- 首批目标字体及许可证；是否允许用户提供任意字体文件。
- 接受 NewCM 的新度量/字形与当前 CM 精确对齐二选一；是否允许数学字号改用
  OpenType MATH 缩放，放弃现有 10/7/5pt 三套光学设计。
- MnSymbol 是继续保留 TFM 度量，还是另立工作包为它生成 `MATH` 表。
- CM/TFM 是否永远是默认，还是以后允许按文档切换默认数学字体。
- HarfBuzz 绑定选 cl-harfbuzz 还是自维护 CFFI 子集；SBCL 镜像里如何加载/钉版本。
- 轮廓来源统一到 FreeType 还是继续用 zpb-ttf；两者度量不一致时的单一真源。
- 变量字体、字体子集嵌入、PDF 字体资源是否进入首期；倾向先排除。
- `\text{}` 的 fallback/bidi 是否放到独立任务，避免和公式字体后端耦合。
- TeX 对照的验收口径：OpenType 字体与 CM 的字形设计不同，不能用像素相等作
  唯一判据。

### 1.9 这条路线的边界

- 不重写数学盒布局，不替换成外部公式引擎。
- 不手写 OpenType shaping/`MATH` 表解析器。
- 不把 Pango 当数学字体/排版后端；它没有 MATH API。
- 不在公式里静默 fallback 或放任整条公式的自由 shaping。
- 不在本路线里引入新的系统依赖或改变默认字体；不把本路线并入 RD4。

## 2. RD7 框架层呈现优化：页面/slab 纹理与 scroll-aware present

> 状态：**远期规划（暂不执行，未排期）**。不开任务窗口、不改代码、不承诺实施。
> 来源：作者 2026-12-22 讨论「为什么 LaTeX PDF 浏览顺滑、eikonal 卡顿」并确认
> 应用侧优化见 RD6 后，明确「动框架的规划写进路线图，暂不执行」。
> 范围：`eikonal.clim` 的呈现/光栅/分层/damage/staging 架构：页面或 slab 纹理、
> 纹理坐标滚动、只上传露出带、内容/chrome/overlay 分层、后台 tile/page 预取、
> 增量失效和热路径零分配。document、排版、presentation/hit-test 语义仍留在 CPU
> 侧，不交给 GPU 重写。
> 边界：本路线不是「把整个 CLIM 渲染栈改成 GPU」。当前 `:sdl3-hw` 已有 GPU
> 最终纹理合成，缺的是纹理/页面缓存和 present 语义。全量 GPU 文本/矢量渲染只在
> 页面纹理与分层仍不够时再评估；不引入 HTML/CSS/JS、不换 SDL3 后端、不改文档/
> 命令/焦点语义。
> 相关：RD5（滚动/输入基线）与 RD6（无框架应用侧优化）的已完成任务页已按归档规则
> 移除，历史见 git 提交历史；
> [medium-hw.lisp](../../eikonal.clim/backends/sdl3/medium-hw.lisp)、
> [staging.lisp](../../eikonal.clim/backends/sdl3/staging.lisp)、
> [damage.lisp](../../eikonal.clim/silex/windowing/damage.lisp)、
> [projection.lisp](../../eikonal.clim/toolkits/clim/panes/projection.lisp)、
> [document-record.lisp](../code/gui/clim-esa/document-record.lisp)、
> [document-surface-repaint.lisp](../code/gui/clim-esa/document-surface-repaint.lisp)。

### 2.1 一句话

滚动要顺，核心不是先把所有文字和路径搬到 GPU，而是让 **present 层持有页面/slab
纹理或 tile**：滚动只改变显示源矩形/纹理坐标，只绘制并上传新露出的窄带；内容、
chrome、overlay 分层，page/tile 缓存按内容与样式键失效，输出记录和命中的 CPU
语义保持原样。

### 2.2 现状与已知证据（2026-12-22）

- `:sdl3-hw` 把 CLIM-RENDER 维护的 CPU 图像按 dirty region 上传到 streaming
  texture，再交给 SDL renderer 呈现（[medium-hw.lisp](../../eikonal.clim/backends/sdl3/medium-hw.lisp)）。
  GPU 目前主要用于最后一步纹理合成，不是每帧内容的绘制。
- 正常滚动已经走 retained page + blit-scroll：RD5 记录 `refresh=0`、`rebuild=0`，
  没有每步排版；但搬运目的区 + 露出带 + 光标区合起来仍近乎整窗，present 面积
  仍然很大。RD5.2 后普通滚动约 4–9ms，剩余 15–50ms 离群与 retained history
  平移造成的 GC 相关。
- retained page 保存的是 CLIM output record（绘制指令/命中信息），不是已经
  栅格化的页面纹理；跨页、窗口 resize、主题/字体/宽度变化或编辑后仍可能回到
  record/replay 路径。
- 目前没有 page/slab/tile 纹理缓存、scroll-aware present、内容/chrome/overlay
  独立层、后台 tile 预取或按 tile 增量失效。应用侧的 RD6 只处理当前能测到的
  GC/重复工作，不改变这个上限。

### 2.3 如果将来执行，倾向的路线

#### 阶段 A：页面/slab 纹理 + scroll-aware present（首选）

- 把 retained page 或比视口更大的 slab 光栅化为纹理，缓存键至少包含文档
  revision、宽度、排版/样式、主题、DPI/scale 和字体状态；
- 滚动时只改变纹理源矩形/显示偏移，不重新画内容；只在越出缓存区时补画并上传
  新露出的 strip/tile；
- present 层增加「纹理 + 源矩形/偏移」的语义，避免把滚动后近乎整窗的 damage
  当普通 repaint 重新上传；
- 页面纹理只保存内容；caret、selection、decoration、菜单、chooser、tooltip
  等 overlay 不烘进页纹理；
- output record/presentation/hit-test 继续在 CPU 侧维护，纹理只是缓存后的像素，
  不作为语义真值。

#### 阶段 B：内容、chrome、overlay 分层

- 内容层（正文/页面纹理）、chrome 层（状态栏、信息条、滚动条）和 overlay 层
  （caret、选区、decoration、浮层）分别持有自己的可失效/可呈现区域；
- 光标移动、状态文字变化、选择/装饰变化不失效内容纹理；滚动时不重复上传
  chrome；
- 先做最小协议，不把 eikonal 应用自绘的所有卡片都强制改成 CLIM 层。

#### 阶段 C：后台 tile/page 预取与帧合并

- 在帧线程外准备下一屏/相邻页的 tile 或 slab，frame 线程只做纹理交换、合成和
  present；
- 合并过时滚动帧，丢弃被新帧覆盖的结果；present 按 vsync/帧节拍，不用应用层
  sleep 伪造顺滑；
- 任何跨线程工作都使用不可变的排版/绘制快照；CLIM 的可变 sheet/record/焦点
  状态不跨线程写。线程安全边界先写清，不能拿竞态换帧率。

#### 阶段 D：增量失效与缓存上界

- 编辑一个段落/块时只失效对应 tile 或页面区域；主题、字体、宽度、DPI 变化才
  全页/全纹理失效；
- 页面/slab/tile 缓存有明确内存上界、LRU/回收策略和可观测的命中率；
- 不能为了页纹理缓存引入第二份文档正文或第二套 hit-test 坐标；缓存只回答
  「哪些像素可用」。

#### 阶段 E：present/paint 热路径零分配

- 复用 staging buffer、像素缓冲、glyph/几何缓存等长寿对象；能放 foreign memory
  的像素/图集不再每步由 Lisp 分配；
- 记录/replay 只保留命中语义所需的 metadata；不把纹理/缓存对象塞进需要 GC
  扫描的 Lisp 堆热路径；
- GPU 化之后仍需测 consed/GC，不能假定「上了 GPU 就没有卡顿」。

#### 阶段 F：GPU 文本/路径渲染（条件后续）

- 只有页面纹理 + 分层 + 预取后，全页重绘、缩放、主题切换、HiDPI 或复杂内容
  仍构成障碍时才做；
- 方向包括 glyph atlas、批量矢量路径、GPU clip/transform、离屏纹理/合成；
  保留 CPU 回退，presentation/hit-test/排版仍在 CPU；
- 不把全量 GPU 渲染当作滚动问题的前置条件，也不为了它重写 document/CLIM 语义。

### 2.4 将来可能的工作包（当前不拆任务、不排期）

| 工作包 | 将来开工时的出口 |
| :--- | :--- |
| RD7.1 测量与语义 | 记录每步 present 面积/上传字节、record/replay、纹理命中、GC；定义 scroll damage 与 repaint damage 的边界 |
| RD7.2 页面/slab 纹理 | 页面/条带纹理缓存、源矩形 present、只上传露出带；像素、命中、选择和滚动条等价 |
| RD7.3 分层 | 内容/chrome/overlay 最小层协议；状态栏/光标/选区变化不失效内容纹理 |
| RD7.4 后台预取 | 下一屏/相邻页的 tile/page 预取；过时帧合并；线程/锁边界可审计 |
| RD7.5 增量失效 | 按段/块/tile 失效；主题/字体/宽度/DPI 全失效；内存上界与命中率统计 |
| RD7.6 零分配 present | staging/像素/glyph 缓存复用；热路径 consed/GC 显著下降；真实窗口证据 |
| RD7.7 GPU 文本/路径（条件） | 只在 RD7.2–RD7.6 后仍不达标时评估；有 CPU 回退和像素/命中回归 |

### 2.5 真要开工时的验收口径

- 滚动步骤不再上传/重画整帧；present 面积、上传字节或等价的呈现统计显著下降。
- 1×/2×、offscreen、X11、Wayland 都记录 p50/p95/max、≥10ms 步、GC 与纹理命中；
  不把离屏数字当作真实窗口验收。
- 像素与现有内容一致；presentation/hit-test、点击、选区、拖动滚动条、IME、
  caret、折叠、撤销/重做和窗口 resize/主题切换不回归。
- 编辑只失效必要 tile/page；缓存内存有上界；跨线程预取不产生竞态或悬空 sheet。
- 不以删除功能、降低字形/抗锯齿质量、全局 GC 调参或丢弃事件换数字。

### 2.6 真要开工时要先定的问题（现在不决策）

- 先做整页纹理、slab，还是直接 tile；纹理粒度与内存预算是多少。
- 纹理缓存键/失效粒度和 LRU；页面纹理是否允许跨页重叠。
- scroll-aware present 是公开 CLIM 协议还是 eikonal.clim 内部机制；需要改哪些
  现有 present/damage 接口。
- 后台栅格化使用什么不可变快照；哪些 CLIM 对象能在帧线程外读；锁/队列边界。
- overlay/chrome 分层的范围和兼容方式；eikonal 自绘组件是否只作为消费者。
- 是否、以及在什么条件下才做 GPU 文本/路径后端；保留哪些 CPU 回退。
- 与 RD6 的边界：RD6 先独立做应用侧 GC/重画；RD7 不抢先把应用问题归到框架。

### 2.7 这条路线的边界

- 不把 document、排版、presentation/hit-test、焦点协议迁到 GPU。
- 不先做全量 GPU 渲染器；不把「已经用 SDL 纹理合成」误当作「内容已 GPU 化」。
- 不改 HTML/CSS/JS、不换唯一窗口后端、不引入浏览器引擎。
- 不把 RD6 的无框架优化、CL2 的新组件、CL3 的视觉现代化混进本路线。
- 不在本路线里改应用命令、文档模型、字体映射或滚动交互语义；需要时另开任务。

## 3. EX6 导出输出记录协议：SVG/PDF 共享公式轮廓翻译

> 状态：**远期规划（暂不执行，未排期）**。不开任务窗口、不改代码、不承诺实施。
> 来源：2026-12-23 修复公式 PDF 导出后，SVG 与 PDF 已共用 `eikonal.export`
> 的公式轮廓辅助函数；作者明确目前只考虑 SVG 和 PDF，不引入正式通用协议，
> 将协议整理放入远期路线图。
> 范围：`eikonal.export` 中 output record 翻译的公共宿主、公式轮廓记录的共享
> 翻译，以及未来是否升级为 CLIM/独立协议包上的泛型接口。
> 边界：不改公式排版、盒布局或当前 SVG/PDF 的输出；不新增第三导出器；不把
> 公式改成文本层；不引入 cl-pdf。
> 相关：[eikonal.export packages](../code/export/packages.lisp)、
> [svg.lisp](../code/export/svg.lisp)、
> [eikonal.pdf/pdf-records.lisp](../../eikonal.pdf/pdf-records.lisp)。

### 3.1 一句话

当前 SVG 和 PDF 共用一个导出的轮廓辅助函数就够；只有当出现第三种导出格式或
更多自定义 output record 时，才把动态查找升级为正式协议。

### 3.2 现状

- 公式字形在录制流上是 `eikonal.math` 的 `OUTLINE-CONTOURS-OUTPUT-RECORD`；
  SVG/PDF 都需要把其中的轮廓翻成后端自己的路径。
- 目前共用的是 `eikonal.export` 导出的
  `outline-contours-output-record-contours`：定义在 `svg.lisp`，通过
  `find-package`/`find-symbol` 懒查 math 的类和 reader，因此 `eikonal.export`
  不静态依赖 `eikonal.math`。
- SVG 的记录翻译器和 PDF 的 `pdf-emit-record` 都调用它；PDF 把记录中的多条
  轮廓写成一条非零环绕填充的路径，和 SVG 的 `fill-rule="nonzero"` 保持一致。
- 现在没有 CLOS 泛型协议，也没有记录类型注册表。只考虑 SVG/PDF 时尚无重复
  实现，协议升级不是当前需求；辅助函数放在 `svg.lisp` 只是历史位置，不影响
  行为。

### 3.3 如果将来执行，倾向的路线

#### 阶段 A：公共宿主整理

- 把 `outline-contours-output-record-contours` 从 `svg.lisp` 移到
  `eikonal.export` 下的共享模块（例如 `output-records.lisp`），调整
  `eikonal.export.asd` 的加载顺序，保持导出名和调用方不变。
- 这一步只整理模块归属，不改 SVG/PDF 输出、不改依赖边界；如果始终只有这两种
  导出器，做到这一步即可停止。

#### 阶段 B：正式协议（按需）

- 在 `eikonal.clim` 或独立的轻量协议包中定义泛型，例如
  `output-record-contours`；`eikonal.math` 为
  `outline-contours-output-record` 实现方法。
- SVG/PDF 改调泛型，删除运行时对 math 包名、类名和 reader 的动态查找。
- 新记录类型由所属包实现方法，不再往单个辅助函数里堆分支；未知记录保持
  现有的递归/跳过语义。
- 协议放 `eikonal.clim` 还是独立包要按依赖图决定：math 和两个导出器都已依赖
  CLIM，但不应为了一个协议制造新的系统环。

### 3.4 将来可能的工作包（当前不拆任务、不排期）

| 工作包 | 将来开工时的出口 |
| :--- | :--- |
| EX6.1 公共宿主 | 辅助函数移出 `svg.lisp`，SVG/PDF 调用不变，`eikonal.export` 测试通过 |
| EX6.2 正式协议 | 泛型 + math 方法落地；SVG/PDF 不再做包/类名动态查找 |
| EX6.3 扩展与退路 | 新记录类型的接入方式明确；未知记录和缺失 math 包仍安全回退 |
| EX6.4 验收 | SVG/PDF 公式矢量输出一致；现有导出测试不回归 |

### 3.5 验收口径与边界

- SVG/PDF 的公式输出与当前视觉一致，仍是矢量轮廓，不可选中/搜索。
- `eikonal.export` 不静态依赖 `eikonal.math`；引入泛型后也不能形成系统依赖环。
- SVG 与 PDF 共用同一份轮廓语义；不再出现只属于某一个导出器的公式分支。
- 只在出现第三种导出格式、或第二种需要轮廓/矢量翻译的自定义记录类型时，才
  升级到阶段 B；不为未来的假想需求提前抽象。

### 3.6 真要开工时要先定的问题（现在不决策）

- 只做阶段 A，还是直接做泛型协议；是否需要记录类型注册表。
- 协议放在 `eikonal.clim`、`eikonal.export`，还是独立协议系统。
- 泛型的返回值/坐标系约定；是否包含记录位置偏移和裁剪信息。
- `eikonal.export` 是否允许依赖 `eikonal.math`，还是继续保留无 math 包的降级路径。

## 4. ST1 存储结构路线：分块持久节点序列与文本分块

> 状态：**远期规划（暂不执行，未排期）**。不开任务窗口、不改代码、不承诺实施。
> 来源：作者 2026-12-24 连续追问文档节点序列（链表、双向链表、跳表/B-tree、分块）
> 与光标前后移动的代价；现有 document 根层是节点向量，节点数多时一次编辑复制
> 整个向量的成本随节点数线性增长（`make typing-latency` 在 20 万行、920 万字符上
> 实测约 4.4 ms/键），因此记录为远期的结构升级方向。
> 范围：节点序列的物理存储（根层以及将来必要的大块 children）、子树统计与派生
> 行/版面索引的配合、单段超长文本在叶子内部的表示。不改 document 节点语义、
> 路径位置与缝隙代数、事务/undo/annotation/projection/布局契约。
> 边界：不为“光标往前移动”立项——当前读路径是向量下标和路径运算，已是
> O(1)/O(嵌套深度)，块内 children 的 `nth` 只是局部代价；也不把裸双向链表、
> 跳表或 gap buffer 直接作为整个 document 的主存储。本路线不是当前任务。
> 相关：[document-model.md](document-model.md)、[document-contract.md](document-contract.md)、
> [simple-document.lisp](../code/document/simple-document.lisp)、
> [simple-document-edit.lisp](../code/document/simple-document-edit.lisp)、
> [text-document.lisp](../code/buffer/storage/text-document.lisp)、
> [storage-spike.lisp](../dev/bench/storage-spike.lisp)、
> [check-typing-latency.lisp](../dev/probes/check-typing-latency.lisp)、
> [eikon-large-edit-latency.lisp](../dev/bench/eikon-large-edit-latency.lisp)。

### 4.1 一句话

把节点序列的物理存储升级为**持久化 B+ tree / rope**：叶子块存节点数组（或文本
chunk），内部节点存子树节点数/字符数/行数等统计，叶子之间保留 next/prev 顺序链；
位置仍用逻辑 `path + offset`。单段极长文本再在叶子内部用 chunked string/gap/piece
后端。**不把链接指针放进不可变节点对象，也不把整篇文档改成纯文本 gap buffer。**

### 4.2 现状与证据

- `simple-document` 的根层 `%nodes` 是向量；`%splice-node-vector` 每次插入/删除
  都分配新向量并复制全部根层节点。即使在 text-run 内敲一个字符、走“合并回同一
  run”的快路径，最终仍替换该 run 并复制整个节点向量，成本是
  O(根层节点数)。
- `text-document` 的行索引是 `%line-starts` 向量，按 edit epoch 惰性重建，行定位
  二分查找；光标/缝隙移动走 `document-gap-prev` / `document-gap-next`，按路径
  和 offset 运算。读路径并不慢，主要结构性成本在写入和根层复制。
- 块节点的 children 是 list，`document-node-at-path`、`%child-at` 用 `nth`；
  很大的列表/表格块里前后查找是局部 O(child 下标)。这是第二个候选热点，但不在
  本次路线中默认承担全局重写。
- 已有尖刺 [storage-spike.lisp](../dev/bench/storage-spike.lisp)：40MB 单字数组的
  COW 插入约 87ms，gap buffer 接近 0ms；但它测的是**单个巨大字符串**，且 piece
  table 只是粗略模型。另有 `make typing-latency`（多节点文本）和
  `make large-edit-latency`（42MB 多段页面，历史观察认为瓶颈在布局盒克隆/GC）。
  因此不能把“换文字存储”当作解决所有大文档延迟的充分条件；先分清节点序列复制、
  单 run 字符串复制和 layout/GC 三类成本。
- 当前没有证据要求立刻换存储；本文只是把将来可选的物理结构写下来，避免把
  “双向链表/跳表”误当作首选。

### 4.3 如果将来执行，目标形态

#### 节点序列

- 根层节点序列用持久化 B+ tree / rope；叶子存 32～128 个不可变节点对象的数组，
  叶子间有 next/prev（便于顺序移动和范围扫描）。
- 内部节点存子块指针及子树统计（节点数、字符数、行数，按需要加其他聚合）；
  按位置/缝隙定位靠子树统计往下走，O(log n)。
- 插入/删除在叶子内局部进行；叶子过满分裂、太空合并，保持高度平衡。
  事务快照/undo 用路径复制或根指针快照，不复制整棵树。
- 小块/小文档可以保留向量快速路径，达到阈值再切换；块 children 也只在实测
  需要时迁移成同样结构，不强制全部块都用树。
- 位置仍是逻辑 `path + offset`：物理树的分裂/合并不改变“第几个 child”的逻辑
  下标；annotation、选区、布局命中仍按现有位置协议行走。
- 节点对象继续保持不可变与跨投影共享；树/链指针由 document/backend 拥有。

#### 单段超长文本

- 如果实际工作负载出现极长 text-run / 单行文本，再在文本叶子内部使用 chunked
  string、gap buffer 或 piece table；优先 chunked/rope，因为它和持久化、绝对
  位置、多视图、布局缓存更容易共存。
- gap buffer 只在文本后端完全局部化、没有多视图/持久快照需求时考虑；piece
  table 的 pieces 若需要按位置查找，仍要树索引，不要停在裸链表/裸向量。
- text-run 的对外 API（`node-text`、位置映射、line index）不能变成第二份真相；
  超出当前范围，按需另立任务。

#### 派生索引

- 行索引和 layout content-line 继续是派生缓存，按 document edit epoch 失效；
  若树已经保存了行数/字符数统计，可由统计加速定位，但不把统计当内容真相。
- 保持当前“唯一存储、派生可重建”的不变量（见
  [document-contract.md](document-contract.md)）。

### 4.4 非目标

- 不做 CRDT、多人协同、网络同步。
- 不用 gap buffer、piece table 或双向链表取代语义节点树；不把文本缓冲区的
  `(行, 列)` 投影变成新的存储语义。
- 不改变 `document-gap-*`、`document-position`、annotation、undo 与事务的对外
  行为；不为存储升级引入新门禁。
- 不因为“光标左移/块边界”开窗；当前移动路径已经够用，先把真正的复制/布局
  热点测出来。
- 不预设必须自研或必须外部依赖；选型在真要开工时再定。

### 4.5 将来可能的工作包（当前不拆任务、不排期）

| 工作包 | 将来开工时的出口 |
| :--- | :--- |
| ST1.1 基线与目标规模 | 用 `typing-latency` / `large-edit-latency` / storage spike 定位三类成本；明确目标文档/节点规模和成功指标，若节点序列不是热点则不执行 |
| ST1.2 序列抽象 | 一个可替换的持久分块序列（叶子数组 + 子树统计 + 分裂/合并），先不改变 `document-node-at/count/nodes` 的语义；随机编辑/路径/行索引性质测试通过 |
| ST1.3 根层迁移 | 先改 `text-document` 的行级节点，再评估 tree document；位置、缝隙、annotation、undo、事务回滚语义不变；20 万行与目标规模性能复测 |
| ST1.4 大树块 children | 只在实测热点出现时把大块的 child list 迁到同一分块序列；小块保留向量 |
| ST1.5 文本叶子 | 如出现单 run 极长，再评估叶子内部 chunked string/rope/gap/piece；不把 gap buffer 提升为整个 document 后端 |
| ST1.6 验收 | 现有 document/position/transaction/property 测试不回归；光标、选区、布局、注释、保存/导出与真实窗口行为一致；性能预算达到并记录基线 |

### 4.6 真要开工时要先定的问题（现在不决策）

- 目标是“节点数很多（代码/多行文本）”还是“单段很长（大字符流）”，权重是多少。
- 根层必须做持久化，还是可接受事务期间 copy-on-write；undo 是否需要根指针快照。
- 自研持久 B+ tree / rope，还是引入/复用成熟的持久序列库；依赖与许可证取舍。
- 叶子大小、内部聚合字段（节点/字符/行/对象数）、叶子链是否值得维护。
- 文本 run 的 `node-text` 字符串接口是否保留；长 run 是拆成更多节点还是做文本级
  叶子后端。
- `path` 位置在树分裂/合并中的保持与测试范围；块 children 是否也迁移。
- 是否保留小文档/小块向量快速路径，以及阈值如何定。

### 4.7 验收口径

- 节点/位置/缝隙代数、annotation、undo/事务、projection、布局与保存/导出语义
  全部保持不变；只换物理存储，不出现第二份内容真相。
- 可替换序列有随机编辑/路径/行索引/光标移动的性质测试；根指针快照能恢复
  内容，失败事务可回滚。
- 性能结论必须有基线与当次测量：区分根层复制、块内查找、layout/GC 和文本内部
  字符串复制；不把单次 spike 当发布声明。
- 沿用 [no-gates.md](no-gates.md)：探针/基准用于判断与记录，不升级成提交门禁。

## 5. RD9 规模文档的增量布局与分配/GC

> 状态：**远期规划（暂不执行，未排期）**。不开任务窗口、不改代码、不承诺实施。
> 来源：2026-12-25 完成 RD8 后，用 [check-rd8-paper.lisp](../dev/probes/check-rd8-paper.lisp)
> 复跑完整论文（7398 节点 / 2552 公式）时，公式键入的 band 高度正常，但每次编辑后的
> 版面重建带来约 41–47MB/键的分配和几乎每键一次 GC，把完整论文的键入 p95 推到 30ms 以上。
> RD8 明确「如需后续优化则另立切片，不在本任务暗扩」，故记在这里。
> 范围：整篇文档编辑后的增量版面组装、行/段缓存复用、每公式度量/盒缓存与惰性段/盒，
> 以及相关的分配/GC 削减；布局与排版语义、公式数学结果、文档格式不变。
> 边界：不把公式排版或绘制管线交给外部引擎；不使用全局阈值/惰性盒开关绕过基线；不把论文
> 或图片资产加入仓库；不降低绘制质量或关闭 scene/选区/焦点 overlay。
> 相关：[debugging.md](debugging.md)、[check-rd8-paper.lisp](../dev/probes/check-rd8-paper.lisp)。

### 5.1 一句话

**让大文档的「改一处」只重算那一处的版面**，而不是每次键入都重建整篇的 line/段集合、
分配几十 MB 内存并触发 GC；先把规模键入的 p95 压回 30ms 以下，再评估更大的缓存。

### 5.2 已测基线（2026-12-25，离屏 frame）

- 打开 `../main_v2.eikon` 到 `open-path` 返回 3.5–3.8s（7 次 full refresh）；打开后主面
  首屏 full refresh 约 49–51ms。
- 顶部四行 array display 公式键入 20 键：band p50 25 / p95 37ms；alloc/key 41.1MB；
  GC/键 1；full/fallback 0。
- 普通 40–120 字符 display 公式键入 30 键：band p50 14 / p95 68ms；alloc/key 47.2MB；
  GC/键 1；full/fallback 0；结构 `sqrt` 命令走 band 1 次、full 0。
- 含公式正文段（text-run 54）键入 20 键：总 p50 750ms，其中 `ensure-caret-visible` 内的
  版面重算 p50 689ms；band/edit-tail p50 40ms；full/fallback 0。
- band 高度：普通公式一行为主，实测 88px；尖峰不是 band 跨屏，而是分配/GC 与版面重建。

### 5.3 暂时不决策的假设

- 主要成本在完整 layout 的 line/段组装和临时对象分配，还是在段落 typeset 的重复计算；
  RD9.1 先用 alloc/cpu profile 拆分。
- 是否需要按「公式密度」动态启用惰性盒/段，还是先做可复用的每公式度量/盒与不变段落缓存；
  没有 profile 不动阈值。
- 缓存生命周期（文档 revision、edit epoch、字体/主题/scale/宽度）与失效代价；不能靠
  降低版面/绘制正确性换数字。
- 完整论文每次键入是否必须走一次完整 layout，还是可以让编辑后的行带生成绕开全篇子序列。

### 5.4 如果将来开工，倾向的工作包

| 工作包 | 将来开工时的出口 |
| :--- | :--- |
| RD9.1 规模 profile | 用论文探针拆出 open/首次 layout、每次键入的 layout、band、分配和 GC；记录 CPU/alloc 热点与节点/公式规模 |
| RD9.2 布局重建分配 | 整篇编辑不重建所有行的临时对象；热路径不生成每行 signature/list；alloc/key 与 GC/键 显著下降 |
| RD9.3 段/公式缓存 | 有证据时缓存不变的段落/每公式盒/度量或惰性段；缓存键含 revision/edit epoch/字体/宽度，失效正确 |
| RD9.4 规模回归 | 论文首次布局、含公式正文段、display 公式键入、结构编辑复测；公式键入 p95 ≤30ms，无视觉/交互回归 |
| RD9.5 收口 | 若仍慢，再决定下一层缓存或惰性策略；不扩成重写排版/绘制后台 |

### 5.5 验收口径

- 完整论文的 7398 节点/2552 公式计数不变；首次打开、正文段、display 公式和结构编辑
  的基准重复可跑；同机、同字体/theme/scale 对比。
- 公式键入/删除的 refresh/band p95 ≤30ms；正文键入和首次布局记录但不拿单次 spike 当
  发布声明；无整窗 fallback 静默算绿。
- `make test`、`make test-fast`、相关帧/结构探针通过；点击/presentation/折叠/选区/undo/
  底栏无回归；图形变化有离屏或真实窗口证据。
