# CL2 eikonal.clim 渲染与输出记录性能

> 状态：**completed（待效果确认，2026-12-15；CL2.2/2.3/2.5 dropped，CL2.6
> 基准完成；墙钟 p50 7–8ms、采样 p50 7ms，<7ms 目标在 1ms 粒度下仍差边缘）**。
> 依据：CM4 之后对 400 行文本主编辑区、300 步光标滚动的
> `sb-sprof` 采样（1ms 间隔，只采样移动循环）。
> 本任务只动 eikonal.clim 的输出记录/渲染快路；光标语义、选区快路、重复键策略
> 仍归 [CM4](CM4-caret-movement-speed.md)。

## 1. 为什么

CM4 把 eikonal 层的长代码块、聊天卡片和主编辑区滚动快路做出来之后，主编辑区
滚动稳定态约 8–10ms/步（无采样探针口径；`sb-sprof` 采样下滚动 p50≈12ms，见
[CM4](CM4-caret-movement-speed.md) §5）；同一份 profile 里，
**输出记录的移动/重算**成了最大头：

| 成本 | 采样占比（约） |
| :--- | :--- |
| 输出记录 position / extent / band 更新链 | 35–40% |
| `COPY-IMAGE`（滚动搬像素） | 4.4% |
| 文字绘制（含 alpha blend） | 5–7% |
| SDL 帧拷贝、上屏 | 约 6% |
| AA/Bezier 路径 | 2–3% |

根因：

- 滚动时 `document-surface-translate-content` 既要移动内容 wrapper，也要逐个移动
  history 顶层的 presentation 兄弟记录；每移动一个记录都会触发父 history 的
  `recompute-extent-for-changed-child`，进而刷新 tree output record 的 band 索引。
- band 索引用区间到 list 的 hash table；`%band-remove` 用 `DELETE`/`EQ` 线性扫列表。
- presentation 目前不能进 wrapper：包进去后 CLIM 的
  `map-over-output-records-containing-position` 找不到它们（已有 surface accept 10/3
  的反例），所以只能留在 history 顶层逐个搬。
- `%copy-image` 是逐像素循环；整行、同数组的块搬运没有 `memmove`/`replace` 快路。
- 文字路径每个字形仍要多次查同步 glyph hash table；`line-metrics` 每 medium 只有
  64 条缓存。当前占比不大，但属于次一级的稳定优化项。
- 默认 `:sdl2` 端口最终是软件 surface 呈现；`:sdl2-hw` 尚未做同场景基准。

## 2. 目标与非目标

目标（离屏 L2，最终以 L3 活窗复核）：

- 主编辑区 400 行文本的光标滚动 p50 从 8–10ms 降到 **< 7ms**，输出记录调用链的
  采样占比至少减半；聊天长代码块保持不退化。
- 所有快路仍是像素等价：换完光标后 == 整块刷新；不留残影。
- presentation 命中、click/accept、滚动条和焦点路径不退化。
- 不新增永久门禁；每个切片的探针和数字写回 §5。

非目标：

- 不改光标移动语义，不做选区/重复键策略（见 CM4.3、CM4.4）。
- 不做光标平滑动画、不改 OS/SDL 自动重复率。
- 不重新启用整页复用（`*document-surface-reuse-recorded-page*` 的残影历史仍在）。
- 不重写 CLIM；不切到 OpenGL/另起渲染器。`:sdl2-hw` 只先做基准，不改默认值。

## 3. 切片

| 切片 | 状态 | 目标 | 落点/证据 |
| :--- | :--- | :--- | :--- |
| CL2.0 基线与测量 | completed（未提交） | 固化移动循环的离屏计时/采样口径；标注 profile 的采样占比不是墙钟 | [check-caret-editor-text-scroll.lisp](../../dev/probes/check-caret-editor-text-scroll.lisp)、[profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)、CM4.6 三条探针；§5 基线 |
| CL2.1 批量平移 output record | completed（未提交） | 一次移动 history 根，子记录共享同一次 movement 周期；只重建一次 extent/band，hit-test 坐标保持 | [document-record.lisp](../../code/gui/clim-esa/document-record.lisp)；主编辑区 p50 10→8ms，profile p50 12→7ms |
| CL2.1b 批量移动跳过无用 bounding box | completed（未提交） | 父记录 `in-moving-p` 时不读无用旧 bounds；语义仍是移动结束统一重建 | [output-record.lisp](../../../eikonal.clim/toolkits/clim/extended-output/output-record.lisp)；profile position EMF 23.8→22.9%；§5 |
| CL2.2 嵌套 presentation 命中 | dropped | CL2.1 已把 history 根一次批量平移；嵌套仍要递归移动叶子，保留顶层 presentation 以保命中路径 | 参考 [pointer-tracking.lisp](../../../eikonal.clim/toolkits/clim/extended-input/pointer-tracking.lisp)；§5 决策 |
| CL2.3 band 索引 | dropped | CL2.1 后 `DELETE` 已退出 flat top，band 每移动只重建一次，无剩余热路径 | [output-record.lisp](../../../eikonal.clim/toolkits/clim/extended-output/output-record.lisp)；§5 决策 |
| CL2.4 `COPY-IMAGE` 快路 | completed（未提交） | 整行同数组搬运走 memmove/replace；重叠时保持方向 | [image.lisp](../../../eikonal.clim/extensions/render/image.lisp)、[image.lisp 测试](../../../eikonal.clim/tests/drawing/image.lisp) |
| CL2.5 字形缓存 | dropped | 采样占比已低于 0.2%/函数；line-metrics 容量试到 512 无墙钟收益，保留 64 | [clim-native-ttf.lisp](../../../eikonal.clim/extensions/fonts/clim-native-ttf.lisp)；§5 决策 |
| CL2.6 呈现路径基准 | completed（未提交） | 同场景比 `:sdl2`/`:sdl2-hw`，并检查 staging/dirty region 是否还有白搬 | [staging.lisp](../../../eikonal.clim/backends/sdl2/staging.lisp)、[medium-sw.lisp](../../../eikonal.clim/backends/sdl2/medium-sw.lisp)；§5 基准 |

依赖：CL2.0 与 CM4.6 共用探针，等 CM4.6 探针落定后先写 §5 基线；CL2.1+ 在 CM4
滚动快路收口（至少 CM4.2）后再开。

候补：通用圆角矩形/椭圆的 clip-aware 几何裁剪（先把完整 path 建出来再裁）；这一项
在聊天卡片上已由 eikonal 层绕过，留到编辑器/预览 block-frame 的场景实测后再开。

### CL2.1 批量平移

推荐先做。先确认 history 顶层到底有哪几类兄弟（wrapper、presentation、其它）以及在
什么条件下移动；再决定是给 CLIM 加一个“成组平移兄弟记录”的公开接口，还是让
`standard-tree-output-record` 在批量移动期间抑制中间 extent/band 更新。验收既要看
profile，也要跑 hit-test/accept：不能只省时间，把 presentation 坐标或 band 索引弄丢。

### CL2.2 嵌套 presentation

这是可能把成本降一个量级的路线：如果 presentations 能安全地装进内容 wrapper，
`translate-content` 每次只需移动一个 wrapper。先补一个纯 CLIM/离屏探针，证明
嵌套记录在滚动后仍能按正确坐标命中；再跑 eikonal 的 surface accept/click 探针。
在证明前不要改动当前“presentation 留顶层”的行为。

### CL2.3 band 索引

若 CL2.1 后 `%band-remove` 仍显著，再处理数据结构：减少每次子记录移动都要做的
`DELETE`；可以做成 O(1) 删除、惰性重建，或只在最终 extent 稳定后索引一次。每次改动
都要看命中路径和树输出记录的既有测试。

## 4. 约束与风险

- **跨仓**：CL2 是 eikonal.clim 的任务，必要时要改 eikonal 的调用点；改动
  eikonal.clim 后按仓库规则更新 pin、冷启动复验，并跑
  `eikonal.clim/test`、`eikonal.clim.sdl2/test`、`eikonal.clim.raster-image/test`
  与 eikonal `make test`。不要把 `:eikonal.clim` 的未提交改动和主仓混在一个验证里。
- **像素/命中双判据**：profile 降了但像素或 presentation 命中坏了不算完成；保留
  “换完光标后 == 整块刷新”的检查，并补 surface accept。
- **历史坑**：整页复用曾反复出残影；本任务不碰它。batch translate 若改变输出记录
  位置，所有 hit-test/presentation 坐标必须保持同一真相。
- **采样口径**：`sb-sprof` 的百分比是调用栈采样，不是可线性相减的墙钟；改动前后要
  用同一探针、同一路径、同样的移动次数，并同时记录 p50/p95。
- **无永久门禁**：探针按 [no-gates.md](../no-gates.md) 手动跑；不要把 profile 或
  新探针接进 CI。
- **先低风险后架构**：CL2.4（copy-image）可以独立并先行；CL2.1/CL2.2 涉及输出记录
  语义，先写探针和失败样例，再改实现。

## 5. 结果

### CL2.0 基线与测量（2026-12-15，未提交）

新增两条可复跑脚本：

- [check-caret-editor-text-scroll.lisp](../../dev/probes/check-caret-editor-text-scroll.lisp)：
  400 行纯文本主编辑区、无 background-painter，6/0；断言滚动步不走
  `WINDOW-CLEAR`、非滚动步不整块重录、换完光标后像素 == 整块刷新。
- [profile-editor-caret-long.lisp](../../dev/probes/profile-editor-caret-long.lisp)：
  同一 400 行文本 300 步滚动，`sb-sprof` 1ms 采样，写
  `.scratch/profile-editor-caret-long.{flat,graph}.txt`。
- CM4.6 的三条探针继续作为代码块/选区/主编辑区场景的共用计时口径。

当前离屏基线（2026-12-15）：

- 无采样 `check-caret-editor-text-scroll`：38 个滚动步，p50 **10ms**、p95 43ms、
  均值 14.5ms、最大 126ms（首步约 126ms；p50/p95 由墙钟日志，仅作场景基线）。
- `profile-editor-caret-long`：278 个滚动步，p50 **12ms**、p95 23ms、最大 143ms
  （采样开销下的口径；与原采样结论同一量级）。
- 3787 个 1ms 样本的 flat 报告 top self：`DELETE` 11.1%（cum 13.9%）、
  DLISP3 lambda 5.4%、`COPY-IMAGE` 3.8%、`EQ` 3.2%；
  `(SETF OUTPUT-RECORD-POSITION-STAR)` 的 EMF 累计约 15.9%。
  **这些百分比是调用栈样本占比，不是可线性相减的墙钟**；CL2.1/CL2.3 仍要看改动后
  同探针的 p50/p95。
- CM4.6 共用基线：`check-caret-code-scroll` 29 步 p50 约 9ms，
  `check-caret-code-scroll-selection` 29 步 p50 约 9ms，
  `check-caret-editor-scroll`（markdown 代码块）21 步 p50 约 16ms；三条均像素差 NIL。

复跑命令：

```sh
cd /home/crf/.quicklisp/local-projects/eikonal
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/probes/check-caret-editor-text-scroll.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/probes/profile-editor-caret-long.lisp
```

遗留：CL2.2、CL2.3、CL2.5、CL2.6；eikonal.clim 的未提交改动（CM4.4/后续 CL2）
与 pin/冷启动复验待提交后按仓库规则处理。

### CL2.4 copy-image 行快路（2026-12-15，未提交）

改了：

- [eikonal.clim/extensions/render/image.lisp](../../../eikonal.clim/extensions/render/image.lisp)：
  `+sbcl` 下新增 `%copy-image-rows-same-array`，用
  `sb-ext:array-storage-vector` + `replace` 按行搬运；同数组重叠时向下拷贝
  先底行、向上先顶行，同行重叠交给 SBCL `replace` 的方向语义。`copy-image`
  对同数组早退到该路径；其它实现/不同数组保留原逐像素循环。
- [eikonal.clim/tests/drawing/image.lisp](../../../eikonal.clim/tests/drawing/image.lisp)
  与 [eikonal.clim.asd](../../../eikonal.clim/eikonal.clim.asd)：补 13 条
  copy-image 同数组/不同数组重叠方向测试。

实测：

- 临时对照探针 `.scratch/check-copy-image-rows.lisp`：14/0，覆盖同数组左右/上下
  重叠、同行平移、不同数组搬运。
- `eikonal.clim/test` 2236/0；`eikonal.clim.sdl2/test` 139/0；
  `eikonal.clim.raster-image/test` 81/0；eikonal `make test` 核心检查 388/0。
- `check-caret-editor-text-scroll`：p50 10ms、p95 43→22ms、均值 14.5→11.3ms。
- `profile-editor-caret-long`：p50 12→11ms、p95 23→21ms、均值 13.1→12.1ms；
  3787 个样本里 `COPY-IMAGE` self 3.8%（cum 20.3%）→ 0.0%（cum 0.5%）。
  该占比是调用栈样本，不是墙钟；p50 仍未达 <7ms，继续靠 CL2.1/CL2.3。

### CL2.1 history 批量平移（2026-12-15，未提交）

改了：

- [document-record.lisp](../../code/gui/clim-esa/document-record.lisp)：
  `document-surface-translate-content` 不再先移 wrapper 再逐个移 history
  顶层 presentation；直接平移 `history` 根一次。`compound-output-record` 的
  position setter 会在 `in-moving-p` 内递归移动全部子记录，父 history 只在最后
  重建一次 extent/band 索引。

实测（同一 400 行纯文本主编辑区）：

- 无采样 `check-caret-editor-text-scroll`：p50 10 → **8ms**（3 次复跑均为 8ms；
  首步仍有一次约 120ms 冷启动 outlier，p95 受其影响）。
- `profile-editor-caret-long`：278 步 p50 **12 → 7ms**、p95 23 → 18ms、均值
  13.1 → 9.6ms；`DELETE` 已退出 flat top，输出记录 position 链仍约 23.8% cum。
  profile 占比是样本，不是墙钟。
- 命中/快路回归：`check-surface-accept` 10/0、`check-object-hit-test` 11/0、
  `check-caret-point` 17/0、`check-repaint-idempotence` 6/0、
  `check-selection-single-truth` 40/0、`check-scroll-display-erases` 4/0、
  `check-caret-scroll-stream-ghost` 3/0；CM4.6 四条 scroll 探针均 6/0。
- eikonal `make test` 核心检查 388/0。

既有红未变（用本切片前的 translation 复跑同样失败）：
`check-block-click-translator` 4/1、`check-sdl-click-translator` 6/1；
另有 CM4 §4 记录的 `check-block-record-pane` 8/2、`check-records-replay` 5/1。

遗留：CL2.2、CL2.3、CL2.5、CL2.6。

### CL2.1b 批量移动跳过无用 bounding box（2026-12-15，未提交）

改了 [eikonal.clim/toolkits/clim/extended-output/output-record.lisp](../../../eikonal.clim/toolkits/clim/extended-output/output-record.lisp)：
`(setf output-record-position)` 的 `:around` 方法在记录没有父记录、或父记录正
`in-moving-p` 时直接 `call-next-method`，不再为每个递归子记录读取只用于父 extent
通知的旧 bounding box；只有真正需要 `recompute-extent-for-changed-child` 时才捕获
旧 bounds。移动结束时的 extent/band 重建次数不变，子记录坐标仍逐个平移。

实测（同一 400 行文本）：

- `profile-editor-caret-long`：278 步 p50 **7ms**、p95 19ms、mean 9.6ms；
  output-record position EMF cum 23.8→**22.9%**（采样占比，不是墙钟）。
- `check-caret-editor-text-scroll`：复跑 p50 7/8/8/8ms，后续再复跑 7/7/8ms；
  墙钟口径为 **7–8ms**，`<7ms` 目标没有稳定达到（计时四舍五入到 1ms）。
- 回归：eikonal `make test` 388/0；`check-surface-accept` 10/0、
  `check-object-hit-test` 11/0、`check-repaint-idempotence` 6/0；
  文本滚动探针 6/0。
- eikonal.clim 验证：`eikonal.clim/test` 2236/0、`eikonal.clim.raster-image/test`
  81/0；`eikonal.clim.sdl2/test` 用 `SDL_VIDEODRIVER=offscreen` 139/0。真实 X11
  下窗口放置用例（`soft: the sheet is translated to the window`，expected `(0 138)`
  got `(0 73)`）受当前 WM/窗口位置影响失败，离屏复跑通过；与本改动的输出记录
  position 链无关。

### CL2.2/2.3/2.5/2.6 收口决策（2026-12-15）

- **CL2.2 dropped**：CL2.1 已让 history 根一次批量平移；position setter 仍递归移动
  子记录，把 presentation 塞进 wrapper 不会减少叶子移动，却会改变命中路径。保留
  顶层 presentation，不再为这个性能项冒险。
- **CL2.3 dropped**：CL2.1 后 `DELETE` 已退出 flat top，band 索引在根移动结束时只
  重建一次；没有剩余热路径需要改数据结构。
- **CL2.5 dropped**：CL2.1 后字形/line-metrics 相关函数每个 self 都低于 0.2%；把
  `*line-metrics-cache-size*` 临时调到 512，同一探针墙钟 p50 仍为 8ms（默认也 8ms），
  没有可测收益，保留 64。
- **CL2.6 completed**：同场景 `:sdl2-hw` 与 `:sdl2` 的 p50 均为 8ms（反复运行有
  7ms 的波动，不构成稳定优势）；非目标明确不改默认值。静态核对
  `staging.lisp`/`mirror.lisp`：`capture-mirror-frame` 在 dirty 为 `+nowhere+` 且
  frame 未失效时跳过 staging；fresh 用 `+everywhere+`；否则只搬 dirty region，且
  dirty 只在 staging 成功后才清空。没发现额外的整帧拷贝/白搬。
- 总体目标：无采样墙钟 p50 从 10ms 降到 7–8ms，采样口径 p50 从 12ms 降到
  7ms；`<7ms` 的墙钟目标没有严格达到，最坏仍差约 1ms。进一步降需要入口层渲染/
  输出记录架构优化，不在本任务已开切片里。

遗留：CL2 任务切片全部收口（2.2/2.3/2.5 dropped）；墙钟 p50 7–8ms 的 1ms 目标差待
效果确认。eikonal.clim 的未提交改动（CM4.4/CL2）与 pin/冷启动复验仍待提交后按仓库
规则处理。
