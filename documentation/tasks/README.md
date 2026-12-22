# 任务

> 状态：current；最后核对：2026-12-22。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [REL1 公开发布：eikonal/clim/harness、双 README 与 1.0.0 标记](REL1-public-release.md) | completed | 2026-12-22 英文/中文 README、截图、NOTICE、run.sh 卫生、harness 1.0.0、三仓提交/推送/v1.0.0 tag、pin、干净三仓布局验证；作者自行公开仓库并做公网验证（待效果确认） |
| [MC1 多层级选择框（钻取式）](MC1-multilevel-chooser.md) | completed | 2026-12-22 MC1.1 实现：层级栈、`:children` 钻取进入/返回、面包屑、尺寸重算；纯层 6/6、离屏 frame 34/34；待效果确认 |
| [RD6 无框架滚动优化：应用侧 GC 与重画](RD6-scroll-app-optimizations.md) | completed | 2026-12-22 RD6.1–6.4 完成：延迟 history 平移、状态栏宽度缓存、输入/滚动合并复测；consed 降约 64%，GC 步 5–6→2，p95 2–8ms；单次 44–60ms GC 停顿留下待另立调查 |
| [CL3 CLIM 组件界面现代化](CL3-modern-widget-visuals.md) | completed | 2026-12-22 三个切片落地：light/dark/contrast 令牌、公开 theme 口、核心控件/输入/范围/tabs/对话框表面化、eikonal 桥接与离屏/raster 视觉回归；待效果确认 |
| [CL2 CLIM 现代组件缺口（Web 控件对照）](CL2-modern-components.md) | completed | 2026-12-22 CL2.1–CL2.4 已实现（待效果确认）：模型 102+69+52+35+20+22，pane/探针 12/12、9/9、16/16、14/14、13/13、12/12、5/5；tabs 增强/picker 后续可选 |
| [CL1 CLIM 机制回流：字体后端与公开 API](CL1-clim-mechanism-return.md) | completed | 2026-12-22 三个切片落地：math 裁剪/绘制公开 API、fontconfig index 查询与 face 注册回 CLIM、重画/输出历史窄公开口；CLIM 测试 2258/2258；待效果确认 |
| [MD1 统一详情组件与协议（上列表、下详情）](MD1-detail-pane.md) | completed | 2026-12-21 完成 MD1.1 dired 迁移 → MD1.2 list-chats 详情（待效果确认）；共享详情宿主/协议、卡片壳与高度策略已落地；思考步骤列表仍未承诺 |
| [RD5 显示热路径收尾：跨页重建与呈现脏区](RD5-scroll-repaint-tail.md) | completed | 2026-12-21 RD5.1 实测把周期尖峰归因到 GC（不是跨页重建），RD5.2 改切为状态栏图标位图缓存；RD5.3/5.4 条件未触发（待效果确认） |

2026-12-21：此前全部已完成任务（DE1、DE2、DD1、SE1、SE2、MF1、MF2、RD2、RD3、RD4、LQ1）已按规则清理：
任务页从本目录删除、从索引移除；历史见 git 提交历史。
`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录。

当前无未完成任务；CL2、REL1、RD6、CL1、CL3、MC1、RD5 与 MD1 已实现并待
效果确认；确认后按规则从本目录删除并移除索引。

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在索引登记。
- 远期、暂不执行的方向记在 [roadmap.md](../roadmap.md)，不要建任务页；确定开工时
  再从路线图转为任务并登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
- 任务效果确认后（或 `dropped`）：从本目录删除任务页、从索引移除，
  不建 `archive/`、不打包；历史查 git 提交历史。
