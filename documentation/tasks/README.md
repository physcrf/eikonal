# 任务

> 状态：current；最后核对：2026-12-16。任务文件是工作记忆，不是发布文档；
> 历史计划、归档与变更记录不在本目录维护。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消留档）。

> 2026-12-16 起默认后端是 SDL3；旧任务页中“默认 :sdl2”之类的描述是切换前的历史。
> 2026-12-16 工作树中的改动已提交并推送；旧任务页里的“未提交”是当时状态。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [SD1 自开发闭环：模型级证据、成本与 harness 收口](SD1-self-development-loop.md) | completed（待效果确认） | SD1.1–SD1.10 已落盘：62 条 A/B 基线（61/62 vs 62/62）、EM1 14 fixture（14/14）、预算/停止规则与续跑计量、重启配方、token 标定、SSRF/脱敏、并发恢复、图片缩放、文档/API 收口；遗留见 §5 |
| [SDL3 eikonal.clim 后端迁移到 SDL3](SDL3-sdl3-migration.md) | completed（待效果确认） | SDL3.0–SDL3.7 已落，默认已切 sdl3；绑定 44/44、后端 179/179（offscreen/X11/Wayland）；eikonal.clim/test 2236/2236、make test/smoke 通过；已提交推送 |
| [SDL3 原生 HiDPI（2x）渲染](HIDPI-sdl3-native.md) | completed（待效果确认） | 图像按像素密度分配、原生字形与 scale/pixel-size 事件已落；强制 2x 测试 179/179；无真实 2x 显示器 |
| [DF1 document / focus 模型成熟度收口](DF1-document-focus-consolidation.md) | completed（待效果确认） | DF1.1–DF1.5 全部收口；C22/C24 已记录，导出面冻结 441 |
| [MC3 math 光标：GUI 方向键与退出路径](MC3-math-cursor-gui-path.md) | completed（待效果确认） | MC3.0–MC3.4 已落；GUI 箭头回到公式移动总函数；真实 X11 窗口实际 SDL 方向键路径 5/0 |
| [CM4 光标移动速度与流畅感](CM4-caret-movement-speed.md) | completed（待效果确认） | CM4.0–CM4.6 已落：可见带绘制、滚动快路、重复键合并、通用 block-frame、永久探针与冷启动活窗 L3 验证；已提交 |
| [CL2 eikonal.clim 渲染与输出记录性能](CL2-clim-performance.md) | completed（待效果确认） | CL2.0/2.1/2.1b/2.4/2.6 已落；CL2.2/2.3/2.5 dropped；墙钟 p50 7–8ms、采样 7ms，<7ms 目标未稳定达到 |
| [GM2 选择框统一与身份选择器](GM2-chooser-consistency.md) | completed（待效果确认） | GM2.0–GM2.5 已落：共用 chooser card、身份卡、主题/包/restart、menu-choose label/shadow；GM2.6 评估后 dropped |
| [NY1 Nyxt 借鉴：prompt/source 与扩展模型](NY1-nyxt-borrowings.md) | completed（待效果确认） | NY1.0–NY1.5 已落：prompt/session + chooser 适配、open anything、M-x 参数、typed hooks/once、mode 依赖/级联；NY1.6/1.7 评估后 dropped |

## 依赖与顺序

- SD1 已收口（待效果确认）：P0–P2 全部落盘；A/B 基线、EM1 14 fixture、预算/停止规则与续跑计量、重启配方、token 标定、SSRF/脱敏、并发恢复、图片缩放、文档/API 收口与 §5 的遗留见 [SD1 任务页](SD1-self-development-loop.md)。
- SDL3 已收口（待效果确认，2026-12-16）：按作者确认已切换默认为 sdl3；`eikonal.clim.sdl3.ffi/test` 44/44、`eikonal.clim.sdl3/test` 179/179（offscreen/X11/Wayland，含强制 2x HiDPI），`eikonal.clim/test` 2236/2236，eikonal `make test`/`make smoke` 通过；sdl2 回退回归 139/139、85/85；应用侧 pin 已更新并已提交推送；见 [SDL3 任务页](SDL3-sdl3-migration.md)。原生 HiDPI 的后续记录见 [HIDPI 任务页](HIDPI-sdl3-native.md)。
- DF1.1–DF1.5、MC3、CM4、CL2 已全部收口（待效果确认）；DF1.2a 公式部分可用
  `check-formula-key-path` 作 GUI 证据。
- CL2.0 与 CM4.6 共用探针，等 CM4.6 探针落定后先写 CL2 基线；CL2.1+ 在 CM4 滚动快路收口（至少 CM4.2）后再开。
- CM4 已收口；CL2 切片已收口，CL2.2/2.3/2.5 按最新 profile 与实测判为 dropped。
- GM2 已收口（待效果确认）：GM2.0–GM2.5 落盘，GM2.6 dropped；后续如展开其他 UI 现代化项，另立任务。见 [GM2 任务页](GM2-chooser-consistency.md)。
- NY1 已收口（待效果确认）：NY1.0–NY1.5 落盘；NY1.6 auto-mode、NY1.7 smex/completion
  接入评估后 dropped。prompt/source API 暂留在 `eikonal.editor.base`，未进共享面；M-x 之外的
  键绑定缺参仍走 CLIM accept。见 [NY1 任务页](NY1-nyxt-borrowings.md)。

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在上表登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
