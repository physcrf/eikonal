# 任务

> 状态：current；最后核对：2026-12-18。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消留档）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [DE1 generic 文档元素集](DE1-document-elements.md) | design | 只按 generic：补齐题注、脚注、表头和文前元数据；附录用 heading 属性，不建容器；索引/术语表/定理为扩展；切片 DE1.1–DE1.4 |
| [DE2 导言纯函数、展示槽与文档构造](DE2-preamble-display-functions.md) | design | 各展示面用可注册纯函数槽，preamble 覆盖并支持文档局部 helper；受限 lambda 提供基本操作、format 与纯文档构造器；结构上下文用带修订的只读快照；切片 DE2.1–DE2.7，首批 DE2.1–DE2.3 |
| [DD1 绘图 DSL 数据源、映射与刷新](DD1-drawing-dsl-data-sources.md) | design | 绘图 DSL 显式声明数据源；模板/数据分离，内容哈希进缓存；数据经表达式/for-each 展开成普通形状；仅文件变化时重读并刷新图；切片 DD1.1–DD1.3 |
| [SE1 自修改与自扩展](SE1-self-modification-extension.md) | design | 聚焦自修改：live image 能力目录、扩展事务、可信验证、重启、可信边界/最小信任根与按能力隔离规划 |
| [MF1 数学字符分类缩放规则](MF1-math-character-scaling.md) | in-progress | 对照 main_v1.pdf：字母/数字线性 0.7/0.5，+ − ± ∓ 为 MnSymbol 光学设计 0.764/0.618 且 text 只有数字的 481/666；流公式 special 绑定根因已修；**作者 2026-12-18 决定：CM 默认，MnSymbol 全部字形（+ − ± ∓、=、关系符、括号等）作为可选模式，比例与形状/advance 都做**，待实现 |
| [MF2 main_v1.tex 公式的 LaTeX 默认字体基准](MF2-latex-default-math-baseline.md) | in-progress | MF2.1/MF2.4 已覆盖全部导入；MF2.5 display 142 条与 inline 2678 条均 0 失败；inline 已修 limits/Vert/`\mel`/brace/smallmatrix/`\neq`/`\iint`/`\exp`/char wrapper scripts；CM cmr/cmmi/cmsy/cmex/cmmib/cmbx 全轮廓已接；作者 2026-12-18 决定 CM 默认、数字标定保留、`\text` 跟随宿主、只做 10pt、inline 公式级、AMS/`\mathbb` 真轮廓；display IoU median 0.5729，inline 粗体后 SVG 已重导、compare 待续；剩余 MF2.2 AMS/`\text`、MF2.3 cases、MF2.5 验收 |
| [RD2 渲染效率：块记录与整页重录](RD2-rendering-efficiency.md) | in-progress | RD2.0 块记录单次绘制已落地；块记录 ink、重复 presentation、页复用/块记录跨页缓存待修 |
| [RD3 图片对象绘制与显示缓存](RD3-image-rendering-cache.md) | design | RD3.0 图片缩放错位已在工作树修好；954×660 全尺寸图片使强制整页历史重建约 546ms，显示尺寸 pattern 缓存、渲染后端图片快速路径、必要时 PDF 显示 DPI、与 RD2.3 页复用衔接待做 |

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在上表登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
- 任务效果确认后（或 `dropped`）：从本目录删除任务页、在本表移除，
  不建 `archive/`、不打包；历史查 git 提交历史。
