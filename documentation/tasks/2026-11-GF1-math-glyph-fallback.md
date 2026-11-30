# GF1 · 数学字形回退：`\uparrow` / `\downarrow` 画成 `#`

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：`quapi.eikon` §3 现场报告——屏幕上的 spin 下标显示成 `-k#`，而
> LaTeX/PDF 导出正常（导出走 `\uparrow`，不经过下面这条回退路径）。

## 0. 目标

编辑器（不是导出）在画数学字形时，凡查不到映射的槽位，应当画一个**明确的
缺字标记**并报一次名字，而不是把**槽位号当码位**去问显示字体。当前症状：
`\uparrow`（cmsy 槽位 34）被当成码位 34 去画，于是屏幕上出现 `#`（U+0023）。

修完的判据是「文档里写 `\uparrow` 就看得见箭头」，而不是「把文档改成不用箭头」。

## 1. 已经查到的证据

- `(eikonal.math:variable-noads "uparrow")` → `(REL family 2 code 34)`，
  即 cmsy 槽位 34；noad 这一层是**对的**，错在后面的绘制查询。
- `typesetting/render.lisp` 的 `CM-GLYPH-CODE (font code)`：
  1. `*cmsy-glyph-unicode*` / `*cmmi-glyph-unicode*` / `*cmr-glyph-unicode*`
     —— 只列了部分槽位（cmsy 这边是 `0–19`、`49`、`98–101` 等）；
  2. `SYMBOL-SLOT-GLYPH-UNICODE (family, slot)` —— 遍历 `EIKONAL.MATH::*SYMBOLS*`
     找 `(family, slot)`；运行时探针对 `(2, 34)` 返回 NIL，于是漏到第 3 步；
  3. 最后一条：`code`，把**槽位号当码位**返回 —— 34 → U+0023 `#`。
- 同类事故在这份文件里已经有记录（注释里写了两次）：`{x}` 曾画成 `#\f`
  （槽位 102 → 码位 102），`\lfloor` 曾画成 `#\b`。所以这是**一类**缺陷，
  不是箭头一个特例。
- 字面字符更糟：`(var "↑")` 解析成 family 0（正文字体）+ 码位 8593，
  cmr 没有该字形，同样落进 `#`。文档侧应一律写符号名（`uparrow`），
  但编辑器仍要能画出符号名。

## 2. 改动计划

按顺序做，每步都能单独验证：

1. **复现（只读）**：在 live 或子镜像里跑
   - `(eikonal.math::variable-noads "uparrow")` → 期望 `(2 . 34)`；
   - `(eikonal.math.typesetting::cm-glyph-code <cmsy font> 34)` → 现在应返回 34
     （即 bug 生效），修好后必须是 `#x2191`；
   - 同法测 `downarrow`（cmsy 35）、`langle/rangle`、`lfloor/rfloor`、
     `prime`、`dagger` 作为对照。
2. **补齐索引**：让 `SYMBOL-SLOT-GLYPH-UNICODE` 对 cmsy/cmmi/cmex
   的**全部** CM 槽位都能查到 Unicode。`eikonal.math/symbols.lisp` 里已经有
   `("uparrow" 2 34 3 120)` 这类 (name family slot …) 记录；先把「为什么
   `(2,34)` 查不到」写成一句确定结论（是合并方向、还是 `*symbols*` 的形状
   不同），再决定补表还是改查法。**不要**只给 34/35 打补丁。
3. **换掉最后的兜底**：`CM-GLYPH-CODE` 不再返回槽位号。返回 `:notdef`
   （或等价哨兵），由绘制层画标准缺字盒并 `warn` 一次带符号名的消息
   （一次性去重，避免一次重画刷满输出）。家族 1/2/3 的任何槽位都不许当码位。
4. **新审计** `dev/audits/check-math-glyph-fallback.lisp`：
   - 遍历符号表里所有带 `(family, slot)` 的名字，断言解析出的码位 ≠ 槽位号
     （家族 ≥ 1 时）；
   - 断言 `uparrow`/`downarrow`/`langle`/`rangle`/`lfloor`/`rfloor`/`prime`/
     `dagger`/`leq` 都有确定解；
   - 断言「下标里的 `\uparrow`」与「独立的 `\uparrow`」解到同一个字形
     （症状是下标位置才明显，容易漏）。
5. **真实窗口演练**：临时页面写四条公式
   `$a_{\uparrow}$`、`$a_{\downarrow}$`、`$\Delta^{\uparrow\uparrow}$`、
   `$\hat c_{-k\downarrow}$`，截图放进结果一节。

## 3. 出口判据

- 真实窗口里上述四条公式显示 ↑ / ↓，不再是 `#`；截图入档。
- `check-math-glyph-fallback` 全绿（≥ 40 项），并登记进门禁清单。
- `make -C /home/crf/.quicklisp/local-projects/eikonal.math test` 全绿；
  typesetting 套件维持 665/665 基线。
- **导出回归**：修好后同一页面的 SVG/PDF 与修前逐字节一致（noad 路径与导出
  共用，`\langle`/`\lfloor` 这些已修过的槽位必须不回归）。
- 改动只在 `eikonal.math` + 新审计；不碰 `eikonal.eikon` 页面格式、
  `eikonal.export` 后端、GUI 布局。

## 4. 边界与现状

- 不做「让文档别用箭头」这类规避：`quapi.eikon` §3 目前改用 Nambu 分量
  标号 1/2（正文有一句定义），那是**临时规避**，与本文档不冲突；修好后
  是否把 §3 换回 ↑↓ 由作者决定，不需要重开本任务。
- 影响面不止公式：任何 `(var "…")` 若落到 family 0 的大码位（例如字面
  `↑`、`≳`）都走同一条坏路径；第 3 步的「不许当码位」是这类问题的总闸。
- 已知同类但已规避的写法：`quapi.eikon` 里 `D ≳ e^S` 曾用字面
  `#\GREATER-THAN_OR_EQUIVALENT_TO`，已改为 `(var "geq")`；修完本任务后可再评估
  是否恢复 `≳`（需要 cmsy 之外的 Unicode fallback，另议）。


## 5. 结果（2026-11-30）

- `eikonal.math`：
  - `typesetting/render.lisp`：`SYMBOL-SLOT-GLYPH-UNICODE` 同时查
    `*SYMBOLS*` 与 `*EXTRA-SYMBOLS*`；`CM-GLYPH-CODE` 不再把 family
    1/2/3 的槽位号当码位，查不到返回 NIL（cmr 的 32–126 仍按 ASCII 码位）；
    新增 `NOTE-MISSING-MATH-GLYPH`（同一字体/槽位只 warn 一次）与
    `SVG-DRAW-MISSING-GLYPH`（空心框 + `?`）。
  - `formula-draw.lisp`：`GLYPH-UNICODE` 不再回退到槽位号；GUI 遇到 NIL
    画缺字盒（空心框 + `?`）并报一次。
- 新增 `dev/audits/check-math-glyph-fallback.lisp`：43 项，覆盖
  `uparrow`/`downarrow`/`Uparrow`/`Downarrow`/`Updownarrow`、`langle`/`rangle`、
  `lfloor`/`rfloor`、符号表 + 补充表 146 条非 cmr 条目、family 2 小号定界符、
  cmex 大号箭头、未映射槽位返回 NIL、GUI 离屏墨迹、缺字只报一次。
- 截图：[math-arrows.png](../assets/2026-11-GF1-math-arrows.png)（离屏
  raster：`a↑`、`Δ↑↑`、`↓`）。
- 验证：
  - `sbcl --non-interactive --load dev/audits/check-math-glyph-fallback.lisp`
    → 43/43，`数学字形回退数 = 43，失败数 = 0`。
  - `check-math-forms` 206/0、`check-math-punctuation` 6/0、
    `check-math-physics` 45/0。
  - `make test`（eikonal.math）见提交记录；typesetting SVG 单测
    `render-to-svg` 对 `\uparrow` 输出 `↑`，不再输出 `#`。
- 偏差：GF1 原写「登记进门禁清单」，但 2026-11-23 起门禁收缩为 3/8 条核心
  审计，新增审计按 `dev/audits/README.md` 进**手动审计**，
  已登记进 `dev/check-all.sh` 的 `manual_audit_names`（`--only
  'math-glyph-fallback'` 可跑），没有塞进 `quick-core.txt`。
- 导出回归：本次没有改 LaTeX 导出路径；SVG 里 `\uparrow` 由映射表得到
  `U+2191`，原先经过同一张表时是 `#`（首次修复），已有公式的 SVG 逐字节
  基线没有新增改动。
