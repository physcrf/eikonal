# REL1 公开发布：eikonal/clim/harness、双 README 与 1.0.0 标记

> 状态：`completed`（待效果确认；三仓已提交/推送/打 v1.0.0、harness 1.0.0、pin 与干净三仓布局验证完成；作者自行公开仓库并做公网验证）（2026-12-22 立案）。
> 来源：作者 2026-12-22 决定公开 `eikonal`、`eikonal.clim`、`eikonal.harness`
> 三个仓库，随后补充 image 子系统也要公开；同日再定 `eikonal.markdown` 先并入
> `eikonal` core 仓（`code/markdown/`），不再单独公开；README 中英文各一份，默认
> 英文；版本号 1.0.0，仍要明确“破坏性开发中”；运行默认继续开启自开发回路；
> 其余按此前建议处理。
> 范围：公开仓库的 README、许可证/NOTICE、版本与发布元数据、公开前卫生检查；
> 不改功能，不把默认自开发回路改成更安全的 opt-in，不承诺稳定 API。
> 相关：[README](../../README.md)、[runbook](../runbook.md)、
> [NOTICE](../../NOTICE)、[LICENSE-BSD](../../LICENSE-BSD)、
> [Markdown 子系统 README](../../code/markdown/README.md)、
> [image subsystem](../../code/eikon/eikonal.image.asd)、
> [品牌与开屏](../assets/brand/README.md)、
> [eikonal.clim README](../../../eikonal.clim/README.md)、
> [eikonal.harness](../../../eikonal.harness/README.md)、
> [run.sh](../../run.sh)、[deps.sexp](../../dev/deps.sexp)。

## 0. 一句话

把当前“内部工作说明式”的 README 改成**公开发布入口**：英文 `README.md` + 中文
`README.zh-CN.md`，把公开仓库的 clone/运行方式、默认自开发回路的安全含义、v1.0.0 的
破坏性开发状态、许可证和真实截图一次讲清；同时清理公开前不能带着走的东西。

## 1. 已定决策（2026-12-22）

- **公开发布仓库**：`eikonal`、`eikonal.clim`、`eikonal.harness`；README 写它们的关系与 clone 地址
  （`https://github.com/physcrf/<repo>.git`）。
- **image**：当前 image 子系统已是 `eikonal` core 的一部分
  （`code/eikon/image/`，系统名 `eikonal.image`，见
  [eikonal.image.asd](../../code/eikon/eikonal.image.asd)），因此随 `eikonal`
  一起公开，不是独立仓库；如果作者指的是旧的独立 `eikonal.image` checkout，
  需先决定是否拆出，不能把旧仓库直接当作当前源码发布。
- **markdown**：`eikonal.markdown` 已并入 `eikonal` core 仓（`code/markdown/`），
  仍是独立 ASDF 系统与可选内容子系统，但不再是可安装包、也不再是需要单独 clone 的
  公开仓库；其余四个可选包（latex/pdf/ebib/loom）仍保持各自独立的同级 checkout。
- **README 语言**：`README.md` 使用英文，`README.zh-CN.md` 使用中文，两份顶部互相
  链接；中文版本不是机器翻译占位，内容与英文版一一对应。
- **运行默认值**：保留 `./run.sh` 默认开启自开发回路（`EIKONAL_DEV=1`，含
  REPL socket、live write、agent 运行时写闸）；不在本任务里把它改成 opt-in。
  README 必须正面说明这个默认值和风险，并给出 `--no-dev` 的退出方式。
- **版本**：对外发布标记为 **1.0.0**；README 和发布说明必须显著写明
  **unstable / breaking development**，不能让 1.0.0 被读成稳定保证。
- **开发署名**：英文 `README.md` 与中文 `README.zh-CN.md` 都要写到本项目使用
  **DeepSeek-V41-Flash** 开发（沿用仓内显示名；用户要求明确挂出）。
- **按此前建议执行的其余项**：补齐公网可运行的最小说明、截图、许可证节、贡献/
  安全说明；清理内部迁移历史、pin/探针术语、私有语料和不适公开的工作记录。

## 2. 当前事实与发布前必须处理的差异

- 当前 [README](../../README.md) 是内部视角：以中文写当前迁移状态、`normal-check`、
  三仓 pin、`dev/probes/`、`eikonal.knowledge`；还假设
  `../eikonal.clim` 与 `../eikonal.harness` 是已经在同级目录里的 checkout。
- [run.sh](../../run.sh) 默认：
  `EIKONAL_RUN=1`、`EIKONAL_CHAT=1`、`EIKONAL_CHAT_PROFILE=standard`、
  `EIKONAL_DEV=1`、包/内容子系统开启；默认模式会启用自开发回路。
  公开 README 不能把“开箱即用的普通编辑器”与这个默认模式混在一起。
- 仓库远程当前是 SSH 形式；公开 README 的 clone 使用 HTTPS。
  `eikonal`、`eikonal.clim`、`eikonal.harness` 是独立 git；`eikonal.clim` 是必需
  GUI/CLIM fork，`eikonal.harness` 是聊天后端（带聊天启动时需要它）；image 与
  Markdown 都是 `eikonal` 内的 core 子系统（Markdown 源码在 `code/markdown/`）。
- 版本现状：`eikonal` 与 `eikonal.clim` 的主系统 ASDF 版本为 `1.0.0`；
  `eikonal.harness` 目前多为 `0.1.0`。`eikonal` 仓库已有一个旧的 `v1.0.0` tag
  （不在当前 HEAD）；公开登记 1.0.0 前必须决定如何处理标签冲突。
- `NOTICE` 仍写着已移除的 `esclados/` 和旧同级路径 `../eikonal.math/typesetting/`；
  `eikonal` 自身是 BSD，`eikonal.clim` 的 ASDF 是 LGPL-2.1+（仓库有 `Copyright`
  文件），`eikonal.harness` 是 MIT；`eikonal` 内 text-editing/print-items 是
  LGPL-3.0，排版部分有一处 MIT 声明。公开 README 的 License 节必须与实际文件一致。
- `eikonal.markdown` 已并入 `eikonal` core 仓，不再是单独的公开仓库/可安装包；
  其余四个可选包（latex/pdf/ebib/loom）和 `eikonal.knowledge` 仍不在本次决定里。
  公开 README 不能把未公开包写成默认依赖；image 与 Markdown 随 `eikonal` core 公开，
  不需要单独 clone。
- `documentation/tasks/`、`documentation/tasks/bugs/` 和许多源码注释是内部工作
  记忆，含个人工作流、用户反馈和路径；公开前要决定是否随公开树一起发布。

## 3. README 结构（中英文同构）

建议顺序：

1. **品牌头部**：使用 [brand assets](../assets/brand/README.md) 的 logo（可按 GitHub
   light/dark 切换），副标题 `resolved into view`；随后是一句功能性英文定位：
   “An Emacs-like, document-first editor written in Common Lisp.”
2. **状态横幅**：`v1.0.0 — unstable / breaking development`；明确 API、文件格式、
   依赖组合和界面行为可能随时破坏性变化；不要写“稳定版/生产可用”。
3. **What is eikonal**：document 是 Lisp 节点序列，GUI 是它的 projection；
   `.eikon` / Markdown、富文本、数学、图片、表格、链接、可选聊天/agent。
   保持 2–3 段，不展开内部迁移史。
4. **截图**：至少一张真实编辑器 UI（不是只有 splash）；可另附一张 splash 或 logo。
5. **Requirements**：64 位 SBCL、Quicklisp、SDL3 >= 3.4.2、当前 Linux 首测环境；
   详细系统库/字体信息链接到 [runbook](../runbook.md)。
6. **Quick start（公开仓库完整 clone）**：
   ```sh
   mkdir -p ~/quicklisp/local-projects
   cd ~/quicklisp/local-projects
   git clone https://github.com/physcrf/eikonal.git
   git clone https://github.com/physcrf/eikonal.clim.git
   git clone https://github.com/physcrf/eikonal.harness.git
   cd eikonal
   ./run.sh
   ```
   紧接着说明默认 `./run.sh` 会启动自开发回路；如果只想要普通编辑：
   `./run.sh --no-dev`；不加载聊天后端：
   `EIKONAL_CHAT=0 ./run.sh --no-dev`。要明确这些仓库需在同一父目录
   （默认 `~/quicklisp/local-projects`）；image 与 Markdown 已在 `eikonal` core 内，
   无需额外 clone。
7. **Run modes / configuration**：只保留用户需要的几条（开窗、`--no-dev`、关闭
   chat、HiDPI）；`EIKONAL_DYNAMIC_SPACE_MB`、`normal-check`、probes 等移到
   runbook。状态目录 `~/.eikonal.d/` 和 `config.lisp` 的凭据风险要说一句。
8. **Security / experimental features**：默认自开发回路会启用 REPL socket、
   runtime live write 和 agent 工具；这是作者开发工作台，不应该对不可信文档/
   不信任的环境默认暴露。README 必须显式写这条，并链接更详细的说明。
9. **Documentation**：链接 `documentation/README.md`、`runbook.md` 等；说明设计
   文档目前以中文为主，英文 README 给英文读者一个入口。不要把内部 task 队列作为
   用户文档正文。
10. **Development**：`make test`、`make test-fast`、`make smoke` 等最短贡献路径；
    pin/多仓核对、探针、`normal-check` 放到开发文档。说明从干净 checkout 如何
    验证。
11. **License / third-party / credits**：eikonal 的 BSD；`NOTICE`；`eikonal.clim`、
     `eikonal.harness` 各自许可；image 作为 core 子系统随 `eikonal` 许可，Markdown
     的 BSD 许可证随 `code/markdown/LICENSE` 保留；McCLIM/ESA/SBCL/SDL3/Quicklisp
     等上游致谢；单独写一行 **DeepSeek-V41-Flash** 的开发署名。
12. **Contributing / support**：欢迎 issue/PR 但个人项目不保证响应/合并；如仍在
    破坏性开发，说明 breaking change 不另行保证兼容。
13. **Language switch**：两版顶部互相链接 `English` / `简体中文`。

## 4. 发布前检查与切片（默认顺序）

### REL1.1 公开仓库元数据

- 确认三个 GitHub 仓库（`eikonal`、`eikonal.clim`、`eikonal.harness`）的可见性/
  默认分支/许可证；远程 clone URL 用 HTTPS；确认 core 内 Markdown 的入口文档和
  许可证可公开。
- 决定并处理 `eikonal` 现有 `v1.0.0` 旧 tag 与本次 1.0.0 的关系（重建标签/移动
  标签/另行标记）；确认 `eikonal.harness` 的 0.1.0 与公开组合版本如何书写。
- 确认 Markdown 在公开 README 中表述为 core 内置功能，不需要单独 clone；其余四个
  可选包（latex/pdf/ebib/loom）与 `eikonal.knowledge` 不列为默认依赖，也不承诺
  其可得性。
- 确认 image 子系统在 README 中表述为 `eikonal` 内置功能，而不是一个要 clone 的仓库。

### REL1.2 英文 README + 中文 README

- 重写 `README.md`（英文）与新增 `README.zh-CN.md`（中文），按 §3 同构；英文版是
  默认入口。
- 使用现有 brand assets 做头部 logo；补真实编辑器截图（建议放 `documentation/assets/`
  或 `docs/images/`，README 用相对路径）。
- Quick start 必须按决定使用默认 `./run.sh`（自开发回路开启）并明确安全含义；
  同时给出 `--no-dev` / 无 chat 的最小路径。
- 验收：一个陌生用户只照 README 能从空目录 clone 三个公开仓库、安装依赖、启动；两版内容
  对齐；所有相对链接有效；不把内部 task/probe/pin/私有语料写成公开使用步骤。

### REL1.3 许可证、NOTICE 与元数据清理

- 更新 `NOTICE` 的过时路径/组件；确认 LICENSE-BSD、`eikonal.clim` 的
  Copyright/LGPL-2.1+ 与 `eikonal.harness` 的 MIT 在 README/仓库中互相指向。
- 检查 `run.sh` 注释和文档中的个人路径/`~/Nutstore`/本机状态目录等是否适合公开；
  检查仓库树是否含真实 API key、会话 fixtures、私有截图或敏感路径。
- 不在公开树中保留不应公开的 `dev/fixtures`、`.scratch` 内容；保留策略写清。

### REL1.4 内部工作记忆与公开树边界

- 决定 `documentation/tasks/`、`documentation/tasks/bugs/`、`roadmap.md` 是否随
  公开仓库发布；若保留，README 不把它们当用户文档入口；若不保留，移出公开分支/
  单独工作区，并记录迁移方式。
- 建议至少确认：内部用户反馈、个人环境路径、未公开包/语料的引用不出现在公开 README；
  文档中的内部缩写/任务号不作为初次阅读的入口。

### REL1.5 v1.0.0 标记与发布验证

- 在三个公开仓库的发布点设置/确认版本与标签；README 顶部写清
  `v1.0.0 — unstable, breaking development`。若保留旧 `v1.0.0` tag，先解决冲突。
- 在干净环境（临时 HOME/Quicklisp 根目录）按 README 执行：
  1. clone 三个公开仓库到规定的兄弟布局；
  2. 按 runbook 装 SBCL/Quicklisp/SDL3；
  3. 按默认 `./run.sh` 启动，确认自开发回路行为与 README 描述一致；
  4. 执行 `./run.sh --no-dev` 与 `EIKONAL_CHAT=0 ./run.sh --no-dev`；
  5. 打开截图/文档/许可证链接，确认两版 README 语言切换和所有链接有效。
- 在本地跑 `make test`（或至少 README 写到的检查）并记录结果；公开后再确认
  GitHub README 的图片、相对链接和 clone URL 可用。

## 5. 不变量与边界

- 不修改 `run.sh` 默认自开发回路（作者已定）；README 只做清楚披露。
- 不承诺稳定 API/文件格式；1.0.0 是发布标记，不是兼容性承诺。
- 中英文 README 都保留 **DeepSeek-V41-Flash** 开发署名。
- 公开 `eikonal`、`eikonal.clim`、`eikonal.harness`；image 与 Markdown 随
  `eikonal` core 公开；其余四个可选包与 `eikonal.knowledge` 不在本任务自动
  公开范围内。
- README 不抄内部任务号、commit pin、探针细节和未公开路径；详细设计继续留在
  `documentation/`。
- 许可证/第三方归属必须以实际文件为准，不能用“项目是 BSD”一笔带过。

## 6. 已确认与仍待

2026-12-22 作者确认：

- 删除 `eikonal` 旧本地 `v1.0.0` tag（远端没有该 tag）；新发布点在三个仓库打
  `v1.0.0`。
- `eikonal.harness` 全部系统版本升到 `1.0.0`，三仓同版本。
- `documentation/tasks/`、`tasks/bugs/`、`roadmap.md` 全部保留在公开树；README
  不把它们当用户文档链接入口。
- README 完全不提未随本次公开的 latex/pdf/ebib/loom 四个可选包。
- 当前工作区全部提交（含 chat 并发改动）。
- 截图沿用真实编辑器聊天面板；不另做英文 splash（brand assets 已有英文标语）。

作者另行处理：

- 作者确认稍后自行在 GitHub 端把三个仓库改为 public；agent 不执行可见性变更，
  也不执行公网 clone/run 验证。
- 个人路径清理边界：public README/NOTICE/run.sh 已清理；`dev/`、`dev/tools/`、
  `code/chat/persona.lisp` 以及任务记录中的本机路径按“全部保留/全部提交”保留，
  不再单独清理。

## 7. 记录

- 2026-12-22：立案为 `design`；作者已定公开 `eikonal`、`eikonal.clim`、
  `eikonal.harness`，image 子系统随 `eikonal` core 公开；同日决定
  `eikonal.markdown` 并入 core 的 `code/markdown/`（保留 ASDF 系统与历史，不再是
  可安装包/独立公开仓库），公开范围回到三个仓库；默认英文 README + 中文版、版本
  1.0.0、仍开启默认自开发回路、强调破坏性开发中。只写规划，未改 README/仓库
  可见性/远程/许可证文件。作者同日要求 README 写明开发使用
  **DeepSeek-V41-Flash**；中英文 README 都保留该署名。
- 2026-12-22：REL1.2 与 REL1.3 的文档/许可证部分落地。`README.md` 重写为英文
  公开发布入口，新增同构的 `README.zh-CN.md`：品牌 logo（GitHub light/dark）、
  v1.0.0 不稳定横幅、三仓 Quick start（默认 `./run.sh` 自开发回路与 `--no-dev`/
  无 chat 路径）、运行模式、安全披露、文档/开发/许可证/贡献、DeepSeek-V41-Flash
  署名；补真实编辑器聊天面板截图
  `documentation/assets/screenshots/editor-chat.png`（由既有截图裁掉底部状态栏的
  本机路径）。`NOTICE` 改为当前目录与许可证（移除 `esclados/`、
  `../eikonal.math/typesetting/` 等过时/本机路径），列出 `text-editing/`、
  `utilities/print-items/`、`code/eikon/`、`code/markdown/`、`code/math/`、
  `code/math/typesetting/` 及两个同级仓库的许可证归属。`run.sh` 中
  `~/Nutstore`、`/home/crf`、用户报障历史等公开前注释已清理；API key 常见
  模式扫描未命中。验证：两版 README 相对链接检查 0 缺失、`make doc-refs`
  0 失败、`make test` 388 项通过、`bash -n run.sh` 通过。仍待处理：
  REL1.1 三个公开仓库元数据/旧 `v1.0.0` tag/harness 版本、REL1.4
  `documentation/tasks/` 等内部工作记忆的公开树边界、REL1.5 标签与干净环境
  发布验证；`dev/`、`dev/tools/`、`code/chat/persona.lisp` 等仍有若干个人路径
  引用，是否公开前清理需按作者边界决定。
- 2026-12-22：REL1.1/1.4 作者决策确认（删旧本地 `v1.0.0`、新发布打 `v1.0.0`；
  harness 全部系统 1.0.0；tasks/bugs/roadmap 全部保留但 README 不链接；README
  不提及 latex/pdf/ebib/loom；当前工作区全部提交）。`eikonal.harness` 的 61 个
  `.asd`、`boot/delivery/src/entry.lisp`、`tools/generate-umbrellas.py` 与
  attribution 注释升到 `1.0.0`；harness delivery 测试 67 项通过。三仓提交：
  `eikonal` `05858826`（v1.0.0 文档与任务工作快照）、`eikonal.clim` `0f6c254`、
  `eikonal.harness` `d0dfbbf`；`dev/deps.sexp` 已改为这三个 commit 与三仓
  `1.0.0`。旧本地 `v1.0.0` tag 指向 `13b816e6`，远端无该 tag；新 tag、推送、
  仓库可见性与干净环境验证仍待执行。
- 2026-12-22：发布前验证：`eikonal.harness` delivery 测试 67/67；`eikonal`
  `make test` 388/0、`make smoke` 通过；`eikonal.clim` 全量 2636/2636；
  `make doc-refs` 0 失败。`check-api-surface` 需要四个同级可选包，当前
  `eikonal.ebib` 只在 `eikonal.knowledge/eikonal.ebib` 下；临时补
  `local-projects/eikonal.ebib` 软链后通过（环境修复，不进仓库）。本次发布动作：
  删除旧本地 `v1.0.0` tag，三仓在最终提交打新 `v1.0.0` 并推送。仓库目前仍未
  公开；待 GitHub 端改为 public 后按 README 执行干净环境 clone/run 验证。
- 2026-12-22：干净三仓布局验证发现 `check-api-surface` 硬性要求四个可选同级
  包，公开树只有 `eikonal`/`eikonal.clim`/`eikonal.harness` 时会失败。已改为
  按存在的可选包扫描、只要求 core markdown；在只 clone 三个 `v1.0.0` tag 的
  本地布局（无可选包）中 `make test` 388/0。该修复进入本次发布 tag；旧本地
  tag 删除、新 `v1.0.0` tag 与推送已完成，仓库可见性/公开 clone 验证仍待
  GitHub 端改为 public。
- 2026-12-22：作者确认不要求 agent 执行仓库可见性变更与公网 clone/run 验证，
  将稍后自行公开三个仓库。REL1 本地发布收口为 `completed`（待效果确认）；
  `v1.0.0` tag 为 `eikonal` `6164da67`、`eikonal.clim` `0f6c254`、
  `eikonal.harness` `d0dfbbf`（master 后续仅任务记录提交）。公网 README/链接
  验证由作者公开后执行。
- 2026-12-22：README 聊天截图替换。旧 `editor-chat.png` 显示旧版表格（表头与
  右对齐数字不一致）和较大空白；用当前 `eikonal-chat-dsh` chat presentation +
  `eikonal.markdown` 重新生成，加载 Markdown 后表格/代码卡按当前实现绘制，裁掉
  顶部角色条与底部状态栏本机路径，替换
  `documentation/assets/screenshots/editor-chat.png`（1120×818）；中英文 README
  alt 文案同步改为“聊天面板中的 Markdown 表格与代码卡片”。验证：
  `make doc-refs`、`make test`、`make smoke` 通过；`eikonal` `v1.0.0` tag 更新
  到本次截图修复提交（原 `6164da67`）。
- 2026-12-22：README 截图再次替换为“编辑面板 + 数学公式 + 聊天面板”的两栏
  视图。当前 `eikonal-chat-dsh` chat presentation 下，左侧聊天显示“这些公式排得
  怎么样？”/“已经排好了，见右侧编辑面板。”，右侧 `.eikon` 文档标题 `eikonal`、
  标题“数学公式：”，展示 Euler 恒等式、`\mathbb{R}\lesssim 1`、`n(n+1)/2`、
  `\xi=V\Psi` 四条 display 公式；文档光标移到末尾，避免高亮首字。裁掉底部
  状态栏的 `.eikon` 路径，输出 1120×850，替换
  `documentation/assets/screenshots/editor-chat.png`；中英文 README alt 改为
  “编辑器的数学公式文档与聊天面板”。验证：`make doc-refs`、`make test`、
  `make smoke` 通过；`eikonal` `v1.0.0` tag 更新到本次截图修复提交。
