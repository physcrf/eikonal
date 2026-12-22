# eikonal 品牌与开屏

> 状态：current（设计稿）；最后核对：2026-12-22。
> 资源目录：`documentation/assets/brand/`。这是视觉资产与使用说明，不代表启动界面已接入代码。

## 0. 概念

图标是一个**横向驻波/概率波波函数（standing-wave probability diagram）**：

- 一条被 Gaussian 包络约束的横向振荡，正负波瓣（lobes）用深浅蓝交替填充，
  包络在两端渐隐；不是 ψ 字母、不是 e，也不是泛化的周期波；
- 琥珀色换成了一个**平面 violet marker**：小圆点平涂 `#B48CFF`，不加光晕/渐变/
  高光，放回横轴中心；它作为 origin / caret / 视觉锚点，不再声称是一个“概率测量点”
  （横轴上中心是 standing-wave 的节点，概率为零）；
- 波瓣围绕节点交替呈现“正/负相位”，开屏背景的三圈低频波纹是概率/相位波前的
  回声。

开屏中间是图形与字标，下面是英文标语 **“resolved into view”**。底部是一条
loading 线和“正在打开工作区…”。技术行只保留 `COMMON LISP · CLIM · HARNESS`。
应用内空对话使用竖排品牌组合（波形在上，下面是 logo + tagline + 技术行），
默认浅色主题用 `on-light` 版，深色主题用 `on-dark` 版。横向 logo 与竖排组合里的
波形都是透明底，不套深色圆角方块；深色圆角底只保留给 `eikonal-mark` 应用图标。
运行时用 SVG 源按实际显示宽度栅格化；PNG 只作预览。

## 1. 文件

| 文件 | 用途 |
| :--- | :--- |
| `eikonal-mark.svg` | 512 方形应用图标（深色圆角底） |
| `eikonal-mark-transparent.svg` | 透明底图形，用于开屏/组合 |
| `eikonal-mark-512.png` / `-128` / `-64` / `-32` / `-16.png` | 应用图标/预览位图 |
| `eikonal-logo-on-dark.svg` | 横向组合，适配深色背景 |
| `eikonal-logo-on-light.svg` | 横向组合，适配浅色背景 |
| `eikonal-logo-on-dark.png` / `-on-light.png` | 横向组合的位图预览（带对应主题底色；正式使用请用透明 SVG） |
| `eikonal-lockup-on-dark.svg` / `-on-light.svg` | 横向 logo（透明波形）+ 标语 + 技术行；横向使用 |
| `eikonal-lockup-on-dark.png` / `-on-light.png` | 上述组合的透明底位图（1680×860） |
| `eikonal-empty-on-dark.svg` / `-on-light.svg` | 竖排空对话组合：波形在上 + logo + 标语 + 技术行 |
| `eikonal-empty-on-dark.png` / `-on-light.png` | 上述组合的透明底位图（1120×1080） |
| `eikonal-splash-dark.svg` / `.png` | 深色开屏（1600×1000） |
| `eikonal-splash-light.svg` / `.png` | 浅色开屏（1600×1000） |

SVG 里的字标仍用可编辑文本（Inter SemiBold）；如果要把字标作为发行资产分发，
可用 Inkscape `--export-text-to-path` 转成轮廓。中文字体回退使用
Noto Sans CJK SC，等宽小字使用 JetBrains Mono。

## 2. 颜色

| token | 深色 | 浅色 |
| :--- | :--- | :--- |
| 背景 ink | `#0F1115` | `#FFFFFF` / `#F6F8FB` |
| 抬升表面 | `#171B22` | `#F6F7F9` |
| 细边 | `#2B313A` | `#E1E4E8` |
| 主蓝 | `#5B9DFF` | `#2563EB` |
| 亮蓝（图形渐变起点） | `#8AB4FF` | `#5B9DFF` |
| 深蓝（图形渐变终点） | `#4B8BF5` | `#2563EB` |
| 主文字 | `#F6F7F9` | `#1F2328` |
| 次要文字 | `#AEB7C4` | `#57606A` |
| 静音文字 | `#6F7A89` | `#6E7781` |
| marker violet | `#B48CFF` | `#B48CFF` |

配色沿用 eikonal 的 light/dark theme 语义：蓝色是链接/焦点/强调，暖色点只承担
origin/marker 的小面积强调，不扩展成第二主色。

## 3. 使用规则

- 图形周围保留至少 **0.25 × 图标边长**的净空；横向组合中图形与字标间距约
  50/240 图形边长，不把字标直接贴到图形边缘。
- 图标最小位图建议 16px；32px 以下使用简化测试过的 `-32`/`-16` 位图，不用带
  细笔画和背景波纹的 SVG 直接缩到不可辨认的尺寸。
- 横向组合用于横幅、文档首图和启动页；不要在浅色背景上使用 `on-dark` 的浅字。
- 不在驻波或背景波纹上叠加额外描边、投影、渐变文字或徽章；marker 保持平面，不加
  发光/投影/第二强调色。
- 图形本身是“standing-wave lobes + flat marker on the horizontal axis”；不要把它改回
  字母 e/ψ，不要删掉正负波瓣，也不要把包络磨平成一条无始无终的周期线。

## 4. 开屏规格（设计稿，未接入）

- 画布：1600×1000 逻辑像素；中心安全区约 80%，可缩放到窗口但不拉伸字形。
- 布局：mark 视觉中心位于水平中线，y≈330（设计稿坐标）；字标基线 y=590，字号 132，
  Inter SemiBold，字距 -4；英文标语 y=660，字号 35、字距 .6；技术行 y=718，17/5 的
  JetBrains Mono（内容为 `COMMON LISP · CLIM · HARNESS`）；底部 loading 线 y=884，宽 240，
  高 3，文字 y=934。
- 背景：深色为 `#0F1115` 基底 + 低透明度蓝紫 radial ambient + 80px 网格 + 三圈
  `r=350/470/610` 的低透明度波纹；浅色相同结构换成白色/浅灰与 `#2563EB` 线。
- 动效建议（实现时再定）：背景三圈概率波纹以 1.8s 为周期由内向外轻微呼吸，驻波
  波瓣保持静止，marker 保持静态；底部 loading 线为不定进度（不使用假百分比）；启动完成
  后 180ms 淡出到工作区。`prefers-reduced-motion` 或等价设置下全部静态。
- 生命周期建议：workspace 第一帧可显示后立即结束；如果启动很快，避免闪一下
  开屏，可设最小显示时间/直接跳过；不要为了开屏阻塞文档加载。开屏期间不拦截
  用户退出/错误恢复。

## 5. 与现有主题的关系

这不是新的 eikonal.theme face 体系；它只是品牌视觉。开屏和启动页可以按当前
light/dark 主题二选一，颜色由上面的 token 决定；不要在品牌图里写入
`eikonal.theme` 的私有 face 名。
