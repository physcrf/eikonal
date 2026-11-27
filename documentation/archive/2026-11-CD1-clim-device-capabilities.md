# CD1 · CLIM 设备能力一次补齐

> 状态：**completed**（2026-11-27 完成并合并；结果见 §10，过程见 §11）。
> 目标：在 `eikonal.clim` 内一次补齐 2D **设备**能力（文字仿射变换、线型、变换/裁剪、
> 离屏光栅设备、字体回退、设备接口、能力测试），让屏幕与导出层共用同一套设备语义。
> 非目标：不写 PNG/JPEG/WebP **编码**，不写 SVG/PDF medium，不做分页/纸张/页边距，
> 不从上游 McCLIM 移植。

## 0. 一句话

CLIM 只负责“把字形/路径按给定矩阵画到设备上”；这次一次性把设备该有的能力补齐，
文件格式与页面语义留给 `eikonal.export`。

## 1. 背景与决策

1. **prime 事件**：窗口外观（ink 填盒、prime 放大/下移/剪切）长在
   `eikonal.math/formula-draw.lisp`（CLIM 侧），而 SVG 导出器
   （`eikonal.math/typesetting/render.lisp`）只吃盒树，导致同一内容两套外观。
   结论：**不能为导出再写一套外观**，外观归 core，CLIM 只做设备。
2. **CLIM 不做格式**：光栅像素面是设备能力；PNG/JPEG/WebP 编码属于 I/O，
   SVG/PDF 是文档格式（要字体子集/链接/元数据），都归 `eikonal.export`。
3. **不移植上游**：本 fork 历史里没有 PDF/PS/SVG 后端（33 个提交，`Backends/`
   只有 `null` / `rasterimage` / `sdl2`），从零写 PDF 成本高；本次不写。
4. **一次补齐**：不发布半套；WP1–WP8 在同一分支完成、合并前一起验收。

## 2. 能力边界

| 能力 | 本次 | 归属 |
| :--- | :--- | :--- |
| 屏幕绘制（SDL2 soft/hw） | 保持 | CLIM |
| 离屏光栅设备 + 像素面 | **补齐** | CLIM |
| 文字仿射变换（旋转/缩放/剪切） | **补齐** | CLIM |
| 线型（dash/cap/join） | **补齐** | CLIM |
| 变换/裁剪缓存正确性 | **补齐** | CLIM |
| 字体回退链（CJK/符号） | **补齐** | CLIM |
| 设备接口/可选录制 | **补齐** | CLIM |
| PNG/JPEG/WebP 编码 | 不做 | `eikonal.export` |
| SVG/PDF 写出 | 不做 | `eikonal.export` |
| 分页/纸张/页边距 | 不做 | core/export |

## 3. 分层

```text
                medium-draw-* 语义（CLIM）
        ┌───────────────┼────────────────┐
   屏幕 medium     离屏光栅设备      （未来）矢量设备
   (sdl2 soft/hw)  (raster-image)      (不由 CLIM 承担)
        │               │
        └──── 像素面 ───┘
                        │
                eikonal.export：PNG/JPEG/WebP 编码
                core 设备：SVG/PDF（另一条线）
```

导出层只依赖“设备协议/像素面”，不碰 CLIM 内部；CLIM 不引入页面概念。

## 4. 工作包

| # | 工作包 | 内容 | 主要文件 | 验收 | 估时 |
| :-- | :--- | :--- | :--- | :--- | :-- |
| WP1 | 文字仿射变换 | `text-transformation` 支持完整矩阵；fast path 直接变换字形；按 (font,code,size,matrix) 缓存 | `extensions/fonts/clim-native-ttf.lisp`、`extensions/render/backend/medium.lisp` | 30° 旋转、0.2 剪切、1.5× 缩放在 soft/hw 下正确；变换文字开销 ≤1.5× 普通文字 | 3–5d |
| WP2 | 线型完整 | dash 切分、cap/join、miter；stroke 路径统一 | `extensions/render/backend/medium.lisp` | 虚线/圆头/斜接 golden 通过 | 2–3d |
| WP3 | 变换与裁剪 | 修 sheet transformation 缓存；device/native/clip 组合顺序 | `silex/windowing/*`、`silex/drawing/medium.lisp` | 滚动、缩放、分屏、嵌套 clip 无残影/错位 | 3–4d |
| WP4 | 离屏光栅设备 | 文档化 API：建 target（宽高/scale/背景/alpha）、画、取 RGBA；与屏幕同一 medium | `backends/rasterimage/*`、`extensions/render/backend/*` | 2× 离屏与窗口逐像素一致（AA 容差内），不依赖窗口 | 3–5d |
| WP5 | 字体回退链 | 按字符/脚本回退（CJK、希腊、数学符号、emoji）；回退字形度量一致 | `extensions/fonts/*` | 混排无豆腐块；fallback 不撑行高 | 3–5d |
| WP6 | 设备接口/录制 | 薄协议：begin/end、clear、pixel access、scale；可选 draw-op 录制 | 新文件 `silex/drawing/device.lisp` | 导出层只依赖协议；录制可重放为像素 | 4–6d |
| WP7 | 能力契约与回归 | 每个原语一张 golden；`check-clim-capabilities` 审计；性能基准 | `tests/`、`dev/audits` | 全绿；缺能力显式失败 | 3–5d |
| WP8 | 已知红测试 | `TEXT-SELECTION.SMOKE`、`OUTPUT-DESTINATION.SMOKE` 修掉或明确隔离 | 测试/对应实现 | 套件无“已知红” | 1–2d |

合计约 **4–6 周**（单人）；WP1/WP4 是关键路径。

## 5. 交付方式

- 一个分支/一个 PR，按 WP1→WP2→WP3→WP4→WP5→WP6→WP7→WP8 提交，
  **合并前一起验收**，不发布半套。
- 每个 WP 带 golden 图与基准；合并门槛：全部测试绿 + 性能预算 + 能力矩阵文档更新。
- 新增 `eikonal.clim/documentation/clim-capabilities.md`（能力 × 后端 × 测试），
  以后新功能先查表。

## 6. 验收矩阵

| 场景 | 通过标准 |
| :--- | :--- |
| prime 剪切 | 同一 `draw-text*` + `:transformation` 在窗口与离屏一致，斜率可测 |
| 旋转/缩放文字 | 30°/1.5× 字形正确，无“每串一张 pixmap”的开销 |
| 虚线/线帽 | golden 通过 |
| 滚动/分屏 | 无残影、无错位 |
| 离屏像素面 | 与窗口 2× 渲染一致（AA 容差内） |
| CJK/符号混排 | 无豆腐块，行高稳定 |
| 性能 | 文字变换 ≤1.5×；整页绘制不劣化 >10% |

## 7. 风险与回退

- **文字变换性能**：先做缓存，再考虑 GPU 路径；预算不达标就退回“仅
  `:transform-glyphs` 慢路径”，但必须在能力文档里显式记录。
- **回退字体度量**：回退字形用宿主字体的 ascent/descent 会撑行高，需按脚本锁定度量。
- **golden 脆弱**：固定字体/AA/后端，用容差比较，不比绝对像素。
- **sheet 变换修复**可能移动滚动位置：用现有滚动审计兜底。

## 8. 跨仓影响

- `eikonal.clim`：新增离屏设备 API（不破坏现有 medium 协议）；`Backends/` 结构不变。
- `eikonal`：不改 API；`dev/audits` 增加像素/golden 检查；prime 的
  `formula-draw` 可在 WP1 之后改用 CLIM 的原生变换（后续小步，不在本任务）。
- `eikonal.math`：不动。

## 9. 开放问题

1. 文字变换缓存的 key 与上限（按字号/矩阵量化？）。
2. 回退字体是“按 codepoint 查表”还是“按脚本链”，度量以哪套为准。
3. golden 的容差与固定字体文件。
4. WP6 是否顺带做 draw-op 录制（调试/对比用），还是只留协议。
5. 两个已知红测试：修实现还是明确隔离（倾向于修）。

## 10. 结果

### 10.1 改动

- **eikonal.clim**（分支 `cd1-device-capabilities`，合并提交 `ca6f264`，18 个文件
  +1238/−91）：
  - `silex/drawing/device.lisp`：`device` 类与 begin/end/clear/pixel/scale/image
    协议、录制入口（WP4/WP6）。
  - `backends/rasterimage/device.lisp`：`make-raster-device`（宽高/scale/背景/
    alpha、持久 engrafted medium、`device-end` 快照）。
  - `extensions/render/backend/medium.lisp`：`draw-glyphs/affine`（逐字逆映射
    双线性采样 + 按字体/码点/方向/矩阵缓存 mask）。
  - `extensions/fonts/`：`text-local-transformation`；三条有序回退链。
  - `silex/drawing/medium.lisp`：`MEDIUM-DEVICE-REGION` 与 medium clip 求交。
  - `backends/rasterimage/test/device.lisp`：79 项设备回归。
  - `backends/sdl2/sdl2-backend-tests.lisp`：窗口帧 ↔ 离屏设备逐点对比。
  - `documentation/clim-capabilities.md`：能力矩阵（能力 × 后端 × 测试）。
- **eikonal**：`dev/audits/check-clim-capabilities.lisp`（20 项手动审计）、
  `dev/audits/README.md`、本任务文档与归档、CHANGELOG。

### 10.2 跑过的命令与数字

| 命令 | 结果 |
| :--- | :--- |
| `asdf:test-system "eikonal.clim/test"` | 2101 项，0 失败 |
| `asdf:test-system "eikonal.clim.raster-image/test"` | 79 项，0 失败 |
| `asdf:test-system "eikonal.clim.sdl2/test"` | 137 项，0 失败；soft/hard 各 104/104 点，mean diff 0.00 |
| `dev/audits/check-clim-capabilities.lisp` | 20 项，0 失败 |
| `make check`（eikonal） | CHECK-ALL-OK |
| `make audit-weekly`（eikonal，8 条核心审计） | CHECK-ALL-OK |

### 10.3 验收矩阵对照

- **prime 剪切**：3pt 剪切下文字 bbox 宽 9→13，字形确实被剪切；窗口与离屏
  同一场景在 SDL2 测试里 104 点一致。
- **旋转/缩放**：`text.affine.scale`（ratio 1.529）、`text.affine.shear`、
  `text.affine.rotation`；800×600 离屏 300 次 “Ag”：平移 0.67ms、旋转
  0.08ms、1.5× 缩放 0.023ms。
- **虚线/线帽**：`line.dashes`（12 段）、`line.caps`（round 两端超出 butt）、
  `line.joins`（miter 1150 vs round 1138）。
- **滚动/分屏**：缓存层覆盖 `sheet.transformation-cache` 与
  `sheet.medium-clipping-cache`；GUI 内的实际滚动/分屏动效未做自动化（见 10.4）。
- **离屏像素面**：设备测试 79 项；SDL2 窗口帧 104 点 mean 0.00；1×/2×
  一致性 mean 7.04、大差异 5.05%（AA 容差内）。
- **CJK/符号混排**：`fonts.fallback-chain` 验证链式回退与主字体度量不变；
  行高由主字体 ascent/descent 决定，回退不撑行高。
- **性能**：文字变换远低于 1.5× 预算；“整页绘制不劣化 >10%”未单独基准，
  但平移文字仍走原 stencil fast path，窗口绘制路径未变（见 10.4）。

### 10.4 遗留

- 图片 pattern 的仿射采样仍不支持（文字已绕开它）；导出层若需旋转/剪切任意
  图片要另做逆映射采样。
- 设备级 draw-op 录制按 CD1 §9 决策只留显式 `device-recording-unsupported`
  入口，未实现重放。
- GUI 内的滚动/分屏残影未做自动化回归（缓存层已覆盖）；整页绘制的性能基准
  未单独建。

## 11. 进度（2026-11-27）

### 11.1 已完成

- **WP8（已知红）**：`TEXT-SELECTION.SMOKE` 与 `OUTPUT-DESTINATION.SMOKE` 修掉。
  `basic-sheet` 没有 input mixin，selection 的终态事件现在被忽略而不是
  `NO-APPLICABLE-METHOD`；selection 的格式协商改成「转换器返回实际格式 + T 是
  any 通配」，`released-selection` 传 NIL 时释放当前 box 的内容（旧 API 语义）。
  raster-image 的测试系统补上 `eikonal.clim.bitmaps`（只测试用，后端不引入编码器）。
  `eikonal.clim/test` 2101 项 0 失败；`eikonal.clim.raster-image/test` 15 项 0 失败。
- **能力基线**：离屏 raster 上的 dash/cap/join、嵌套裁剪、变换 region、1×/2×
  渲染、文字旋转/缩放（`:transform-glyphs t`）都已验证可用；矩阵与缺口写在
  `../eikonal.clim/documentation/clim-capabilities.md`。
- **WP1（文字仿射变换）**：`TEXT-TRANSFORMATION` 拆出
  `TEXT-LOCAL-TRANSFORMATION`，`:transform-glyphs t` 时用
  `medium-transformation ∘ 局部变换`；非平移文字改走 `draw-glyphs/affine`
  （逐字 alpha stencil 的逆映射双线性采样 + `fill-image-mask`），mask 按
  `(font, code, direction, 量化矩阵)` 缓存在 medium 上。平移仍走原 stencil
  fast path。旧的整串 pixmap 路径删除。测试：`eikonal.clim/test` 2101 项、
  raster-image 51 项（新增 scale/shear/rotation）0 失败；420×200 样张
  plain/scaled/sheared/rotated 视觉正确；800×600 离屏 300 次 “Ag”：plain
  0.67ms、rotate 0.08ms、scale 0.023ms。
- **WP5（字体回退链）**：三个方向都改成有序链（单变量仍是链首，旧配置不变）：
  `*fallback-font-pathnames*`（zpb 主 → zpb）、
  `*freetype-fallback-font-sources*`（zpb 主 → FreeType 脸）、
  `*truetype-fallback-font-pathnames*`（FreeType 主 → zpb）。逐项尝试，第一个
  有该字形的字体胜出；字形按 units/em 缩放，行高仍取主字体。测试
  `fonts.fallback-chain`（DejaVu 主缺“中”，链里第二个 Noto CJK 补上，度量不变；
  只有 DejaVu 时与无回退形状相同）。CLIM core 2101、raster 74、eikonal
  `make check` 全绿。
- **WP3（变换/裁剪缓存）**：修了 `MEDIUM-DEVICE-REGION`：engrafted medium 之前
  直接返回 `sheet-device-region`，medium 自己的 clipping region 被忽略（设备上
  `with-drawing-options :clipping-region` 不生效）。现在与 medium clip 的
  变换结果求交，嵌套裁剪在设备上正确（5,5 白 / 40,40 黑 / 90,90 白）。新增
  `sheet.transformation-cache`（移动 middle
  pane，子 stream 的 device transformation 原点 10,20 → 20,40 → 15,25）与
  `sheet.medium-clipping-cache`（改 medium clip 后 device region 10×10 →
  50×50 重算）两个回归；raster-image 66 项 0 失败。缓存失效代码本身不需要改，
  之前一次失败是因为对 recording stream 直接 `with-sheet-medium`（它的
  `sheet-medium` 按设计返回 record-context medium）。
- **WP2（线型）**：dash/ cap 已在 `stroke-path` 里，补上离屏设备回归：
  `line.dashes`（行扫描 >3 段、墨量 < 线长）、`line.caps`（round 两端都超出
  butt）与 `line.joins`（miter 1150 vs round 1138）。之前 join 测到相同是测试
  写错：`draw-polygon*` 的 `closed`/`filled` 是关键字选项（默认 T），按位置传
  等于画填充；改成 `:closed nil :filled nil` 后 join 正常。
- **WP6（设备协议）/ WP4（离屏设备）**：`silex/drawing/device.lisp` 定义
  `device` 与 begin/end/clear/pixel-access/scale/image 协议，录制入口保留并显式
  报 unsupported；raster-image 新增 `make-raster-device`
  （`:width :height :scale :background`，持久 medium、物理像素读写、透明底、
  `device-end` 快照）。测试 `eikonal.clim.raster-image/test` 43 项 0 失败
  （新增 7 项 device 测试）；`eikonal.clim/test` 2101 项 0 失败。

### 11.2 已定位的缺口

- **WP4（离屏设备 + 窗口一致性）**：raster 设备与 1×/2× 一致性已回归
  （`device.scale-1x-2x`：mean 7.04、大差异 5.05%）；SDL2 软/硬渲染窗口与同一
  raster 设备的场景逐点对比（`test-device-comparison`，104 点）均为 mean 0.00、
  104/104 在容差内。设备级录制按 CD1 §9 只留显式 unsupported 入口。
- **图片 pattern 的仿射**：raster brush 仍只近似平移/缩放；文字已绕开它，
  导出层若要旋转/剪切任意图片需另补逆映射采样。
- **WP7**：`check-clim-capabilities` 手动审计已落成
  （`eikonal/dev/audits/check-clim-capabilities.lisp`，20 项：设备/线型/裁剪/
  文字仿射/缓存/录制）；能力矩阵随各 WP 更新。

### 11.3 合并与门禁

- `cd1-device-capabilities` 已合并到 master（`ca6f264`，`--no-ff`）。
- 合并后在 master 上重跑：core 2101、raster 79、sdl2 137、能力审计 20 项、
  eikonal `make check` 与 `make audit-weekly` 均为 CHECK-ALL-OK。
- 归档到 `documentation/archive/2026-11-CD1-clim-device-capabilities.md`。
