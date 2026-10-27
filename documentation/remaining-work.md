# 剩余工作总表（拆包后重规划）

> 最后更新：2026-10-27
> 触发变更：rich-text / markdown / math / image 从内置目录移出，link 独立成包。
> 本文件是**任务队列**；能力与缺口的事实源仍是 [status.md](status.md)，拆包细节见
> [package-split-plan.md](package-split-plan.md)。

## 0. 先核对现实

按 2026-10-27 工作区实际状态：

- 五个新仓库已建：`../eikonal.rich-text/`、`../eikonal.markdown/`、
  `../eikonal.math/`、`../eikonal.image/`、`../eikonal.link/`；
- **五个仓库目前都是空仓（只有 `.git`）**，还没有源码、清单、测试或提交；
- `eikonal/code/builtin-packages/` 里的四个包源码**还在原处**；
- link 仍散在核心（`document`、inline-object、chat、API、`.eik`）；
- 核心最近一次门禁基线是 79 个审计，但当前工作树有未提交改动，不能直接当干净基线。

所以“移出去”目前是**目标形态 + 空仓库骨架**，不是已完成迁移。重规划以
[package-split-plan.md](package-split-plan.md) 的 `P0–P7` 为准，原目标 1/3/4 嵌入其中。

## 1. 新的关键路径

```text
P0 结算工作树/基线
  │
  ├─→ P5.3 目标 4 收尾（每窗 undo，栈顶保护语义）
  │
  └─→ P1 拆包基础设施
        │
        ├─→ P2 rich-text → image → math → markdown
        │        │
        │        ├─→ P2.4 后：P5.2 目标 3（Markdown 表格边界，在 eikonal.markdown）
        │        └─→ P2.2 后：P5.4 image P0/P1
        │
        └─→ P2.5 link 数据层/API v5
                 │
                 ├─→ P3 包系统与默认包集
                 │
                 └─→ P5.1 目标 1（聊天 surface 收口）→ P4 link 行为
```

两条硬依赖：

1. **目标 1B（聊天只剩 surface）必须先于 link P1**，否则链接命中要维护旧 transcript
   和新 surface 两套。
2. **P2.5 的 API v5 必须先于 P3/P4**，否则 link 符号和包清单会反复改。

## 2. 阶段总表

| 阶段 | 内容 | 主要归属 | 估计 | 退出条件 |
| --- | --- | --- | --- | --- |
| P0 | 结算当前工作树、跑门禁、打 `pre-package-split` | `eikonal` | 0.5–1 轮 | 工作树干净；三条门禁全绿；基线标签存在 |
| P1 | 五仓骨架、工作区发现、`make packages`、归档脚本 | 五个新仓 + `eikonal/dev` | 1 轮 | `make packages` 可跑；归档索引能生成 |
| P2 | 四包迁移：rich-text → image → math → markdown | 四个新仓 | 3–5 轮 | 每包独立测试/安装/加载/卸载；内置副本删除 |
| P2.5 | link 数据层、API v5、聊天/.eik 兼容 | `eikonal.link` + 核心 | 1–1.5 轮 | 核心不加载 link；有/无 link 两条路径都可测 |
| P3 | 包系统与推荐包集 | `eikonal` | 1–2 轮 | 无 `builtin-packages/` 依赖；安装/自动加载/卸载全通 |
| P4 | link 行为 P0–P4 | `eikonal.link` + 核心钩子 | 3–4 轮 | 点击/跟随/外部打开/编辑/主题按计划验收 |
| P5 | 遗留作业：目标 1、3、4 + image | 核心 / markdown / image | 5–7 轮 | 三项旧目标完成；旧聊天过渡层删除 |
| P6 | 与 latex / ebib / pdf 联动 | 各自仓库 | 1–2 轮 | 跨包 `.eik` 往返；依赖生命周期正确 |
| P7 | 收尾与发布 | 全部 | 1 轮 | 五仓测试/标签；核心门禁 + `make packages` 全绿 |

**粗估总计：17–25 轮**（不含“严格任意乱序 undo”的可选加项 3–5 轮）。

## 3. 原目标 1/3/4 的新归属

### 3.1 目标 1：主聊天面板进 surface

归属：`eikonal` 核心，阶段 **P5.1**（1A 在 P0 先结算）。

已完成：

- surface 桥、自动切 surface（未提交）、`chat-surface-table`、Tab 折叠、`C-c C-f` 跟底；
- 方向/翻页/复制/退出等只读 surface 键。

剩余：

- **1A 收尾**：重跑聊天审计；补真实 frame 自动切换用例；提交时只挑自动切 surface 的
  hunk；确认手动切回后不被刷新强行切走。
- **1B 命令迁移**：
  - 消息级选区/复制、点击/拖动；
  - 折叠摘要行光标、`C-x t` 全部折叠；
  - `C-s`/`C-r` 聊天搜索；
  - 焦点返回输入框、输入框回 surface；
  - surface 点击链接/图片/工具卡；
  - 流式跟底、状态行同步。
- **1C 删除旧层**：
  - 清点 `chat-transcript-buffer-pane` / scroller / buffer / 旧命令表；
  - 抽出仍复用的纯逻辑（会话投影、折叠状态、消息查找）；
  - 删除旧窗格和“切回旧窗格”分支；
  - `check-chat-transcript-pane` 改 surface 版或退役。
- **1D 回归**：真实窗口截图、长会话首帧/追加、全量审计。

估计：**2–3 轮**。

### 3.2 目标 3：Markdown 表格边界

归属：`eikonal.markdown`，阶段 **P2.4 之后 P5.2**（0.5–1 轮）。

主路径已完成（`6420bcd`），剩余：

- `\|` 转义、单元格内写 `|` 的策略；
- 分隔行不可编辑或明确提示；
- 空单元格/空白单元格；
- 上/下跨行移动；
- 列宽/对齐不因替换重排；
- minibuffer 取消不产生空撤销条目；
- `check-markdown-structure` 扩到 40+ 项。

### 3.3 目标 4：每窗独立 undo

归属：`eikonal` 核心，阶段 **P0/P5.3**（0.5 轮收尾）。

已完成语义：

- 每个 session 自己的 undo/redo 栈；
- 只在本 session 最新事务仍是全局栈顶时撤销；
- 别的窗格之后编辑过时返回 NIL，不误撤别人。

剩余：

- 补真实分窗离屏回归；
- 文档明确写“每窗独立栈 + 栈顶保护”，不宣称任意乱序；
- 若要 strict 任意乱序撤销，单独立项（OT/rebase，3–5 轮，风险高）。

## 4. P0 当前工作树（先做）

当前 `git status` 里至少混着：

- `code/gui/clim-esa/chat/chat.lisp`：自动切 surface 小段 + composer 圆角重构大段；
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`：自动切 surface 钩子；
- `documentation/status.md`、`mode-system.md`、`README.md`、`rich-text.md` 等文档改动；
- 未跟踪的 `documentation/image.md`、`link-system.md`、`package-split-plan.md`。

P0 动作：

- [ ] 把“自动切 surface”和“composer 圆角”拆成两个 commit；composer 若没有对应审计，
      单独分支/stash，不混进拆包基线。
- [ ] 文档改动单独提交；未跟踪的规划文档纳入/确认归属。
- [ ] 重跑 `make check` / `make audit` / `make workspace`，修到全绿。
- [ ] 打基线标签 `pre-package-split`，记录四个内置包目录和 link 核心文件的 HEAD。
- [ ] 目标 4 补分窗回归、文档收尾。

**P0 不完成，不做任何 `git mv`。**

## 5. P1 验收骨架

- [ ] 五个仓库：README、LICENSE、`.gitignore`、`Makefile`、`eikonal-package.sexp`、
      `.asd`、`tests/run-tests.lisp`。
- [ ] `eikonal/dev/package-workspace.lisp`：发现同级 checkout；绑定包目录/归档。
- [ ] `make packages`：逐仓测试，仓库缺席明确 skip。
- [ ] `dev/build-package-archive.sh`：`dist/<name>-<version>/` → 汇总归档 +
      `archive-contents.sexp`；临时目录 install/load/unload 冒烟。
- [ ] `extending.md` / `README.md` 写清两条开发路径：
      `EIKONAL_PACKAGE_PATH` 与 `EIKONAL_PACKAGE_ARCHIVE_PATH`。

## 6. 门禁与验收

每次迁移提交：

```sh
cd ../eikonal.<name> && make test
cd ../eikonal && make check && make audit
```

包生命周期：

```sh
EIKONAL_PACKAGE_PATH=$PWD/../eikonal.markdown \
  sbcl --non-interactive --load dev/audits/check-package-workspace.lisp
```

最终：

- [ ] 核心 `make check` / `make audit` 不依赖五个包；
- [ ] `make packages` 全绿；
- [ ] 五仓各自测试/标签；
- [ ] `eikonal/code/builtin-packages/` 删除；
- [ ] `.eik` 旧/新链接形式、缺包错误、text-run `:link` 属性都有审计；
- [ ] 真实窗口：Markdown 表格、公式、图片、链接、聊天 surface、包安装/卸载。

## 7. 风险与边界

- **不要先搬代码**：P0 未结算时 `git mv` 会把行为改动和路径改动混在一个 diff 里。
- **API v5 是 breaking change**：link 符号从 `eikonal.api` 移除；CHANGELOG/MIGRATION
  必须标注，旧包声明 v4 仍可加载。
- **无 link 包不是静默降级**：含链接对象的 `.eik` 报 `eik-link-package-required`；
  text-run `:link` 属性不受影响。
- **包专属审计迁走**：核心只保留集成审计，包缺席时显式 skip，不能失败。
- **默认体验**：靠推荐包集 + selected 自动加载，不再靠 builtin 特权。
- **不要碰无关改动**：composer 圆角、并行 documentation 修改要与本任务分开提交。

## 8. 下一轮建议

1. 做 **P0**：拆 commit、跑三条门禁、打基线、目标 4 收尾。
2. 做 **P1**：五仓骨架 + `make packages` + 归档脚本。
3. 从 **rich-text** 开始 P2，每迁一个包都跑新仓测试 + 核心门禁。

之后按关键路径推进；目标 1 的 1B/1C 要在 link P1 之前完成，目标 3 在 markdown 仓里做。
