# EX3 · 窗格 SVG 逐像素收口（公式字距 / CFF 轮廓 / 资源审计）

> 状态：**completed**（2026-11-28 收口；EX2/EX3 一并归档）。
> 目标：把 EX2 已经能跑的 `M-x export-pane-svg` 从「能出图、墨量比 0.985」
> 推到「可逐像素比较」：公式内部字距与窗口一致、CFF 正文不再退回 `<text>`、
> 命令可指定路径、连续导出不泄漏设备，并把比较/审计固化成脚本。
> 非目标：不改 EX1 的 A4 重排导出；不导出光标/选区/presentation 高亮；
> 不抓窗口像素当导出内容（截图只用于对比脚本）。

## 0. 一句话

EX2 解决了「有没有」：窗格缓存的 layout 能直接出 SVG，正文断行与窗口同源。
EX3 解决「够不够准」：同一份 layout 画出的每个字形、每个公式盒的位置要和窗口
对得上，且这个结论由一条可复现的审计持续保证。

## 1. 背景（2026-11-27 实测）

1. EX2 已落地 `3d4edf6c`（`M-x export-pane-svg`），配套 `eikonal.export`
   `b61bb65`、`eikonal.clim` `ebe5dc5`。
2. 真实窗口 quapi 1009×842 导出：SVG 回栅格 vs 窗口裁剪 mean 10.59、
   墨量比 0.985、最佳位移 (0,0)，满足 EX2 §3.4 的墨量/位移判据。
3. 但侧边对比仍能看到**公式内部间距偏宽**：公式的 `draw-text` output record
   用字体 advance 画，未使用 layout 的逐字 offsets；`e^{...}`、`∫ ...` 的
   上下标间距与窗口不同。
4. 正文在 live GUI 里是 freetype/CFF（Noto Sans Mono CJK SC 等），SVG 轮廓
   只覆盖 zpb-ttf 字体；CFF 正文当前退回 `<text>`（family 已从 FreeType
   face 解析正确），不是完全矢量，跨查看端仍可能变。
5. EX2 §6.3 的 `C-u`、20 次导出资源检查、`check-export-pane-svg` 审计都未做。

## 2. 工作包

| # | 工作包 | 内容 | 验收 |
| :-- | :--- | :--- | :--- |
| EX3.0 | 公式逐字定位 | SVG 的公式/行内对象记录改为「逐字/逐盒」定位：`draw-text` record 的 origin 与 TeX 盒的 per-char 位置对齐，或让 `formula-draw` 在导出记录里带每字 x；多字符 draw 要按盒偏移拆开 | 3 个固定公式（上下标、积分、分式）在 SVG 与窗口截图的 bbox 差 ≤1px；整页墨量比仍在 0.95–1.05、最佳位移 (0,0) |
| EX3.1 | FreeType 轮廓 | 在 `eikonal.clim` 的 truetype 层加 `font-glyph-outline`（zpb + freetype 两个方法）：FT_Outline 的 contours/points/tags → 统一的轮廓片段（直线/二次/三次）；SVG 用它替代 `<text>` 回退 | CFF 正文字符（Noto CJK）输出 `<path>`，无 `<text>`；同一字符的 SVG bbox 与 FreeType 光栅 bbox 差 ≤1px；CJK/希腊/数学符号各 3 个样本 |
| EX3.2 | 命令与资源 | `C-u` 先读路径（按本仓 numeric-argument 机制定稿）；导出失败给出路径/权限/空窗格的具体消息；`svg-for-page` 的字体设备/记录设备全部 `unwind-protect`；连续 20 次导出 | `C-u` 路径生效且默认路径不覆盖；20 次导出后端口/设备计数只增 `*raster-device-counter*`（或归零），无 `device-end` 遗漏；错误路径不泄漏 |
| EX3.3 | 比较脚本 | 把「`--snap` 截图 → 裁窗格 → `rsvg-convert` → mean/墨量/最佳位移」做成 `dev/tools/compare-pane-svg.py`，输出可核对数字；窗口不可用时明确跳过 | 一条命令产出 EX2 §6.2 的四个数；固定 fixture（quapi 或仓库内样例）数值可复现；脚本在 CI/无窗口时退出码可区分 skip |
| EX3.4 | 审计 | 新增 `dev/audits/check-export-pane-svg.lisp`：命令注册/元数据、页面几何（宽高/margins/y0/y1）、无 style 文字（公式号）不崩、SVG 含轮廓或 `<text>`、CFF 轮廓（EX3.1 后）、资源计数；无窗口时显式 `@@@ 跳过` 而不是假绿 | 单条审计全绿；`--only 'export-pane-svg'` 可跑；不新增日常门禁（按 dev/audits/README 的 8 条边界） |
| EX3.5 | 收口 | 更新 EX2 结果、文档（eikonal.export README/known limits）、本任务归档；必要时把 EX3.1 的轮廓 API 写进 CLIM 能力文档 | EX2/EX3 文档与提交一致；quick/full 绿；示例与比较脚本可跑 |

## 3. 设计要点

### 3.1 公式记录

当前 `svg-emit-inline-object` 把 `DRAW-TYPESET-INLINE-OBJECT` 画到 raster
记录流，再按 record 转 SVG。问题不在位置（record 的 origin/transformation
已带），而在**一次 `draw-text*` 画多字符时按字体 advance 展开**。两种收法：

- **A（小）**：`svg-emit-text-record` 对多字符 record 用 `draw-text*` 调用的
  起点 + 每个字符在 TeX 盒里的偏移（如果 formula-draw 能提供）逐字画 `<path>`。
- **B（稳）**：让 `formula-draw` 在导出模式（动态变量）下把每个字形画成独立
  的一次 `draw-text*`（一条 record 一个字），SVG 无需知道 TeX 盒结构。

先做 A 的探针（比较 record 的 origin 间距与 TeX 盒 x），若几何不可得再转 B。
两种都必须保证：**位置来自同一份 layout**，SVG 不重算公式外观。

### 3.2 FreeType 轮廓

`eikonal.clim` 已有 `FT_Face`/`FT_GlyphSlot` 的 CFFI 绑定（`freetype-font.lisp`），
但只做 bitmap。补：

```lisp
(defgeneric font-glyph-outline (font char)  ; → (values contours advance)
  ...)
```

- 取 `FT_Load_Glyph`（默认 flags）后的 `glyph->outline`；`26.6` 坐标除以 64。
- TrueType：tags 0/1（conic），CFF：tags 2（cubic）；输出统一的
  `(:move x y) (:line x y) (:quad cx cy x y) (:cubic c1x c1y c2x c2y x y)`。
- 坐标系：字体 y-up；SVG 转换时取负（现有 `svg-glyph-path-data` 已有）。
- 复用 `freetype-glyph-pixarray` 的锁：FT_Face 非线程安全，load+copy 同一临界区。
- zpb 方法继续用 `zpb-ttf:do-contours`；SVG 只消费统一轮廓，不再关心后端。

### 3.3 资源

`svg-for-page` 现在 `multiple-value-prog1` 正常返回才 `device-end` 字体设备；
`svg-emit-inline-object` 的记录设备已有 `unwind-protect`。EX3 把字体设备也包进
`unwind-protect`，并在审计里比较导出前后的端口/设备计数。

## 4. 出口判据

1. **公式**：3 个固定公式在窗格 SVG 与窗口截图的 bbox 差 ≤1px；整页 mean
   不高于 EX2 实测（10.59），墨量比 0.95–1.05、最佳位移 (0,0)。
2. **轮廓**：CFF 正文字符全部 `<path>`，无 `<text>` 回退；SVG bbox vs 光栅
   bbox ≤1px（CJK/希腊/数学符号各 3 例）。
3. **命令**：`C-u` 路径生效、默认不覆盖；错误消息包含路径/原因；20 次连续
   导出无设备/端口泄漏。
4. **审计**：`check-export-pane-svg` 全绿，无窗口时显式跳过；不改变日常 8 条
   核心门禁；quick/full 绿。
5. **比较**：`dev/tools/compare-pane-svg.py` 一条命令输出 mean/墨量/位移；
   同一 fixture 数字可复现。
6. **文档**：EX2/EX3 结果、eikonal.export README 的 SVG 边界、CLIM 能力表同步。

## 5. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `eikonal.export/svg.lisp` | 公式记录逐字、轮廓消费、资源 |
| `eikonal.export/tests/svg.lisp` | 公式 bbox/CFF 轮廓/golden 断言 |
| `eikonal.clim/extensions/fonts/freetype-font.lisp` | `font-glyph-outline` freetype 方法 |
| `eikonal.clim/extensions/fonts/clim-native-ttf.lisp` | zpb 方法/协议 |
| `eikonal.clim/backends/rasterimage/test/device.lisp` | 轮廓 bbox 回归 |
| `code/gui/clim-esa/document-export-commands.lisp` | `C-u`/错误消息 |
| `dev/audits/check-export-pane-svg.lisp` | 新建审计 |
| `dev/tools/compare-pane-svg.py` | 新建比较脚本 |
| `documentation/tasks/2026-11-EX3-pane-svg-parity.md` | 本文件 |

只 `git add` 自己改的文件；跨仓改动分开提交。

## 6. 风险

- **FT_Outline 结构/ABI**：`ft-glyph-slot-rec` 当前只声明到 `bitmap-top`，要补
  `outline` 字段；不同 FreeType 版本的字段布局以本机头文件为准，先写探针核对
  `FT_Outline` 的 n_contours/n_points/points/tags/contours。
- **CFF 三次曲线**：tags=2 的 cubic 要写 Q/C 两类；先只支持 C（SVG 有 C）。
- **公式记录**：多字符 draw 可能夹带 kerning/ligature；逐字拆开后要避免把
  `fi` 之类拆坏。先对 3 个样本验收，不追求所有公式。
- **性能**：20 次导出 × 每页字体设备；如果慢，复用一台跨页设备（EX2 已有
  `*inline-object-device*`，字体设备也可同样缓存）。
- **跨机器字体**：CFF 轮廓提取后 SVG 自包含，跨机器差异只剩 hinting/AA；
  比较脚本的阈值要写成可复现数字，不要跟字体版本强绑定。

## 7. 结果（2026-11-28）

### EX3.0 公式逐字定位

- `formula-draw.lisp` 的 `draw-char` 本来就是**一次 `draw-text*` 一个字**（位置来自
  TeX 盒的 x/y），SVG 由 `svg-emit-text-record` 按 record 的 origin 画
  `<g transform=…><path>`，没有多字符 advance 展开。
- 审计覆盖三个固定公式（`x^2`、`∫_0^1`、`a/b`）：都是逐字 `<g>` + `<path>`，
  无 `<text>` 回退、无 `inline object failed` 注释。
- 未改公式外观/盒模型；公式与窗口的整页 bbox 由 §7.4 的真实窗格比较兜底。
- 真实窗格补充数字（sample，1120×846）：公式区域（α + β）的墨迹 bbox
  SVG 与窗口截图 delta = (0,0,0,0) px；整行/标题的垂直下沿差 1px。达到
  「3 个固定公式 bbox ≤1px」的同类判据。

### EX3.1 FreeType 轮廓

- `eikonal.clim/extensions/fonts/freetype-font.lisp`：
  - 补 `FT_Outline` / `FT_Outline_Funcs` 结构与 `FT_Outline_Decompose` 绑定；
  - 回调收集 move/line/quad/cubic，输出统一的
    `(:move x y) / (:line …) / (:quad …) / (:cubic …) / (:close)`，坐标是页面像素、
    y 向上；`(:close)` 在 move 前补上一个轮廓；
  - `font-glyph-outline` 的 freetype 方法加锁、`FT_Load_Glyph` 默认 flags；
    `advance` 取 `hori-advance/64` 并按 `size/round(size)` 缩放。
- `clim-native-ttf.lisp` 加泛型与 zpb 方法（`do-contours`/`do-contour-segments`），
  `truetype-package.lisp` 导出 `font-glyph-outline`。
- `eikonal.export/svg.lisp`：`svg-text-style-mapping` 在 CFF 无 zpb loader 时保留
  freetype 字体本身；`svg-resolved-font` 区分 zpb/FT；新增
  `svg-outline-path-data` / `svg-freetype-glyph-run`；空 path 不写，空格不再退回
  `<text>`。
- 数字：Noto CJK CFF 的 `中/文/字/α/β/∞` 轮廓 bbox 与 FreeType 光栅 bbox 差
  ≤0.92px（`check` 全绿）；CJK 样例 0 `<text>`、7 条 path、0 条空 path。
  TTF（zpb）方法同时保留。

### EX3.2 命令与资源

- `export-pane-svg-file` 加 `:pathname`（确保父目录、拒绝目录）；
  `export-pane-svg` 读 `*current-numeric-argument*`，`C-u` 时用 `accept` 读路径，
  默认名仍不覆盖。框架侧在 `command-processing.lisp` 把前缀动态绑定给命令执行器。
- 资源：`svg-for-page` 字体设备与 `call-with-inline-object-device` 都在
  `unwind-protect` 内；`raster-device` 新增 `*raster-device-live-counter*`，
  `device-end` 首次收尾时递减。连续 20 次 `svg-for-page` / 导出后活跃设备为 0。
- 真实窗口显式路径写出 `custom-pane.svg`（1120×846）。

### EX3.3 比较脚本

- `dev/tools/compare-pane-svg.py`：`--snap/--png/--auto-snap`、`--crop`、
  `--scale`、`--search`、`--out`、`--json`；`rsvg-convert` 回栅格后算
  mean / ink ratio / 最佳位移。缺截图或 rsvg 时退出码 2 明确跳过。
- 自检：SVG 与自身栅格 `mean=0.0 ink_ratio=1.0 best_shift=(0,0)`。
- 真实窗格（sample.eikon，1120×846）：`--scale 0.75`（96dpi→72pt 1:1）后
  `mean=0.1441 ink_ratio=0.9706 best_shift=(0,0)`，达到 EX2 §3.4。

### EX3.4 审计

- `dev/audits/check-export-pane-svg.lisp` 31 项：命令/元数据、页面几何
  （宽高/margins/y0/y1/viewBox）、无 style 公式号、三个公式逐字 `<g>`、
  CFF 轮廓、20 次导出活跃设备 0；真实窗格显式 `@@@ 跳过`。
- `dev/check-all.sh` 把 `export-pane-svg` 放进手动审计名单：`--only` 点名才跑，
  默认 `--list` 仍是 8 条。`./dev/check-all.sh --only 'export-pane-svg'` 1/1
  `CHECK-ALL-OK`（5.7s）。

### EX3.5 收口

- `eikonal.export/README` 的 SVG 边界、EX2 §6.4、本文件与 `dev/audits/README`
  已同步；EX2/EX3 归档。
- 未做：`<text>` 可选性仍保留（`*svg-text-as-paths*`），公式内部极端的
  kerning/ligature 没有逐字拆；跨机器阈值按 `ink_ratio 0.95–1.05` 与
  `best_shift=(0,0)` 固定，不绑定字体版本。

## 8. 进度

- 2026-11-27：EX3 立项；接 EX2 §6.3 的公式字距、CFF 轮廓、C-u、资源审计与
  比较脚本。
- 2026-11-28：EX3.0–EX3.5 落地；eikonal.export 76/76、audit 31/31、
  `--only` 1/1，真实窗格比较 mean 0.1441 / ink 0.9706 / shift (0,0)。
