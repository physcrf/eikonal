# 任务

> 状态：current；最后核对：2026-12-15。任务文件是工作记忆，不是发布文档；
> 历史计划、归档与变更记录不在本目录维护。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消留档）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [DF1 document / focus 模型成熟度收口](DF1-document-focus-consolidation.md) | completed（待效果确认） | DF1.1–DF1.5 全部收口；C22/C24 已记录，导出面冻结 441 |
| [MC3 math 光标：GUI 方向键与退出路径](MC3-math-cursor-gui-path.md) | completed（待效果确认） | MC3.0–MC3.4 已落；GUI 箭头回到公式移动总函数；真实 X11 窗口实际 SDL 方向键路径 5/0 |
| [CM4 光标移动速度与流畅感](CM4-caret-movement-speed.md) | completed（待效果确认） | CM4.0–CM4.6 已落：可见带绘制、滚动快路、重复键合并、通用 block-frame、永久探针与冷启动活窗 L3 验证；未提交 |
| [CL2 eikonal.clim 渲染与输出记录性能](CL2-clim-performance.md) | completed（待效果确认） | CL2.0/2.1/2.1b/2.4/2.6 已落；CL2.2/2.3/2.5 dropped；墙钟 p50 7–8ms、采样 7ms，<7ms 目标未稳定达到 |
| [GM2 选择框统一与身份选择器](GM2-chooser-consistency.md) | in-progress | GM2.0 已收口（暗色卡片开/关不再白块）；统一 chooser card：身份（Lisp master）/主题/包/restart；menu-choose 标签收口 |

## 依赖与顺序

- DF1.1–DF1.5、MC3、CM4、CL2 已全部收口（待效果确认）；DF1.2a 公式部分可用
  `check-formula-key-path` 作 GUI 证据。
- CL2.0 与 CM4.6 共用探针，等 CM4.6 探针落定后先写 CL2 基线；CL2.1+ 在 CM4 滚动快路收口（至少 CM4.2）后再开。
- CM4 已收口；CL2 切片已收口，CL2.2/2.3/2.5 按最新 profile 与实测判为 dropped。
- GM2 是新一轮 UI 现代化规划，状态 in-progress；GM2.0 已收口，建议按 GM2.1 → GM2.2 开窗，GM2.3/GM2.4 可随后并行。见 [GM2 任务页](GM2-chooser-consistency.md)。

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在上表登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
