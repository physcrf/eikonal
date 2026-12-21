# eikonal 路线图（远期规划）

> 状态：current；最后核对：2026-12-21。
> 定位：只记录**暂不执行、未排期**的远期方向。这里不是任务队列，不承诺时间，
> 也不默认开工；真要执行时按 [tasks/README.md](tasks/README.md) 另建任务页，并从
> 本页移出。当前任务队列见 [tasks/README.md](tasks/README.md)。
> 2026-12 收敛路线图已完成并归档，本页不重开其中已完成的条目；历史查 git 提交
> 历史。当前没有正在推进的远期条目：下面只有一条暂不执行的规划。

## 0. 远期条目

| 编号 | 方向 | 状态 | 记录位置 |
| :--- | :--- | :--- | :--- |
| MF3 | 数学字体路线：HarfBuzz/OpenType MATH 与换字体 | 远期规划（暂不执行） | §1 |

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
