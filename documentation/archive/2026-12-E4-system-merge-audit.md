# 系统合并审计（E4）

> 状态：decision record；2026-12-04。结论：**1.0 不做 34→~12 的整体合并**。
> 本文是 E4 的「不做」依据，不是「已合并」的证明。

## 1. 事实

- 当前 **48 个系统**（`make systems` / `project-index.sexp`）。
- `eikonal.editor` 的 **10 个桶**是一条严格线性链：

```
surface → editing → windows → chat → files → commands
        → help → runtime → packages → finish
```

- 只有 `eikonal.smex` 从外部依赖其中一个桶（`eikonal.editor/commands`）；
  其余桶只被链上的下一个和最终 `eikonal.editor` 依赖。
- 其他系统不是「同一条链上的桶」：document/typesetting/chat/page/package
  等有各自的公开面、测试系统和可选依赖；`eikonal.chat.harness` 甚至按名字
  动态加载。

## 2. 候选与代价

| 候选 | 可省系统 | 代价 |
| --- | --- | --- |
| 合并 10 个 editor 桶为 1 | 9 | 失去按层重编译/重载；asd 组件表（约 500 行）要整体重排；smoke/测试按桶加载的地方要改 |
| 合并 `finish` 进最终 `eikonal.editor` | 1 | 较小，但只省 1 个，且最终 system 的 `:components` 与 `:depends-on` 顺序要重验 |
| 合并 document/typesetting 等 | 若干 | 公开面/测试/包依赖交叉；会破坏「纯层可单独加载」的现有边界 |
| 达到 ~12 | 36 | 需要把可选的 chat/page/package/typesetting 全并进核心，违背 H2 Q2.1 A（核心可用、包按需） |

## 3. 决定（E4 收口方式）

**不做 wholesale merge。** 理由：

1. 系统边界目前是**加载顺序**，不是冗余抽象；合并不减少代码，只减少 asd 文件；
2. 10 个 editor 桶支持按层重编译，是开发回路的一部分；
3. 48 → 12 必须合并可选/动态系统，与「六包按需」和 headless 纯层测试冲突；
4. H1 范围冻结：不做纯结构重排。

**保留的后续小步**：若将来要减 1 个系统，可把 `eikonal.editor/finish` 的
4 个文件折进最终 `eikonal.editor` 的 `:components`；本轮不做，因为收益/验证
成本不划算。

## 4. E4 的边界

- 没有合并任何系统；48 仍是 48。
- 没有重审 80 导出/700 行 import 表（那是 E2/E3 的 API 面，已收口）。
- 本记录只回答「为什么不按 34→~12 做」，并把可逆的小步留档。
