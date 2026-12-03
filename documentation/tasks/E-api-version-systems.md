# E · API / 版本 / 系统 / 包边界（P1）

> 状态：**design**（2026-12-03；未开工）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§E。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

六个包生产代码 0 处 `eikonal.api:`，实际绑 344 个
`editor.api` + 212 个 `document` + CLIM；`editor.api` 自称「不是第二个稳定 API」；
0.8.0 已发布、1.0.0 未发布、API 15、surface v32、六包要求 13；核心 34 个系统，
`eikonal.editor/*` 十个加载桶。

## 2. 目标

一个版本号、一个 API 面、一个系统图。

## 3. 任务

- [ ] E1 单一 manifest：版本、API 面、系统图、包清单、文档计数从一个源生成。
- [ ] E2 `eikonal.api` vs `editor.api` 二选一：要么包真用 `eikonal.api`，要么把
      `editor.api` 扶正；删掉「不是第二个稳定 API」的自我矛盾。
- [ ] E3 版本收口：0.8.0 / 1.0.0 / API 15 / surface v32 / 六包 13 选一个事实源；
      补 release notes。
- [ ] E4 核心系统合并：`eikonal.editor/*` 十个桶合成一个或少数几个；34 → ~12；
      重审 80 导出与 700 行 import 表。
- [ ] E5 包依赖：`eikonal.api` 只在 asd 挂着、生产代码不用，删依赖或强制使用；
      7 处 `::` 债清掉或明确退休。
- [ ] E6 已知红：`check-eikon-include`、ebib `test-ui` 的 `audit-support` 必挂；
      修掉或删掉，不要长期红。
- [ ] E7 死代码/仓库：image 已并入 eikon、link/smex 已入核；继续清无消费者模块。

## 4. 完成判据

一个版本号、一个 API 面、一个系统图；`grep` 不到「第二个稳定 API」
这种自我矛盾。
