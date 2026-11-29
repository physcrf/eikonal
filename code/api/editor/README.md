# eikonal.editor.api（PB1 过渡面）

九个同级包从 `eikonal.api` 切到这里的 GUI/命令/窗口/eval 面。它**不是**第二个稳定
API：没有 tier 表，只靠“有没有消费者”和 `tools/editor-api-consumers.py` 的棘轮
控制增长。

当前（2026-11-29）：

- 343 exports，343 imports
- 257 个导出在工作区里有消费者
- **86 个 dead**（没有 `:import-from`、alias 或限定引用）
- `MAKE-EDITOR-FRAME` 用 `eikonal.editor.base:eikonal` 类名；这个 import 不是死符号

```sh
make editor-api-consumers          # dead export 只减不增
make editor-api-consumers-update   # 确认删除后下调基线
make editor-api-consumers-report   # 按 eval/platform/theme/mode/core 分组
make package-boundary              # exports / :use / nicknames / imports
```

## dead 分组（2026-11-29，86 个）

`make editor-api-consumers-report` 按前缀分组；当前口径：

| 组 | 个数 | 结论 |
| :--- | ---: | :--- |
| `:eval` | 21 | 保留：eval 协议 / 结果字段是扩展面 |
| `:platform` | 27 | 保留：平台工具面，供包/插件查询 |
| `:theme` | 17 | 保留：主题、face、custom 是公开扩展面 |
| `:mode` | 8 | 保留：`define-*` / `mode-*` |
| `:core` | 7 | 逐个核对；`buffer-*` / `load-document` 等可能是真公开 |
| `:command` | 3 | 保留：键绑定 / 命令查询钩子 |
| `:image` | 2 | 保留：平台图像状态 |
| `:other` | 1 | `+document-file-type+`，文件格式常量，保留 |

所以“dead”不等于“该删”：这里的 dead 是**工作区内暂时没有消费者**，不是
内部实现细节。只有分类成内部/重复的才收。

收面的原则：

- 能直接依赖家包的实现协议（typesetting 盒、page 模型）不在这里 re-export；
- `:export` 和 `:import-from` 一一对应，facade 不 import 没有出口的符号；
- 86 个 dead 里有插件面（`define-*` / `theme-*` / `platform-*` / `eval-*`），
  删之前先分类，不要按“零引用”一刀切；
- 清 fasl 后再跑包测试：过期的 `eikonal.<pkg>` fasl 会伪装成 class/slot 回归。
