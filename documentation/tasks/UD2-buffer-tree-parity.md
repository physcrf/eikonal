# UD2 · buffer 与 tree 的存储对偶

> 状态：**design**（2026-11-22 开，未开工）。UD1 的直接后继；前置工作
> 「行内对象协议收口」已于 2026-11-22 完成（见 CHANGELOG 同日条目）。
> 开窗口前先读 [../tasks/README.md](README.md) §0 与 §1.1 的规则。

## 1. 问题

两个后端都实现了 document 协议，但节点组织是两套：

| | `text-buffer` | `tree-document` |
| --- | --- | --- |
| 谁在用 | `.txt`、`*scratch*`、帮助/补全/聊天输入框 | `.md`、`.eikon` |
| 存储 | 每行一个 item 向量（字符或对象）+ 行索引 | 节点向量，块（`block`）承载段落/标题/列表 |
| 换行 | 独立的 `line-break` 节点（页面里写 `:line`） | 段落/块边界，行内换行是 `line-break` |
| 行内对象 | `inline-object` item | `inline-object` 节点 |
| 页面写法 | `(document "a" :line (formula …))` | `(document (block :paragraph …) …)` |

同一份 `.eikon` 页面，从文件打开落在 tree，新建（scratch / `C-M-N`）却落在 text-buffer；
两者靠页面 codec、document surface 投影、编辑命令三处各自对齐。两边都「能跑」，
但没有任何一处写明**它们应该投影出同一份形状**。

代价（已经付过的）：

- **行内对象协议**（2026-11-22 已收口）：插入/删除/换行曾经两条前端各写一套判断，
  漏一处就是「第二个字符变成正文」「换行插到公式前面」两个 bug。
  收口后规则是一条，但两条前端的**对象来源**仍然不同（`inline-object-at-position` vs
  `item-at-point`）。
- **scratch 的页面形状**：顶层 `:line` + 顶层 `inline-object`，与 tree 的块结构不是
  同一种写法；保存/重开要经过 blockify，往返只在简单内容上验过（用户 2026-11-22 贴的
  `(document :line (formula …) :line :line)` 就是这种形状）。
- **命令层的后端分支**：`(typep document 'tree-document)` 散在命令/投影/存盘里，
  每加一个编辑动作都要记「这个后端放不放得下块」。

## 2. 目标（出口判据）

1. **同形状**：同一份 `.eikon` 页面，两种后端读进来投影出的 document 形状一致
   （节点种类、顺序、文本），或者只有一种后端合法、codec 明确拒绝另一种。
2. **命令不分后端**：编辑命令只面向 document 协议；`grep -c "tree-document"` 在
   `code/gui` 的命中只剩投影/存盘边界（基线写进结果）。
3. **往返稳定**：scratch → 保存 `.eikon` → 重开 → 再保存，字节级稳定；覆盖行首/行尾
   空行、行内对象、块、只读 header。
4. **一套审计**：§5 的两条新审计进门禁，且现有 `check-main-surface` /
   `check-document-model` / eikon 三套保持绿。

## 3. 不做的

- **不合并两个类**：`text-buffer` 的增量行索引是性能资产（大文件、逐行分析都靠它）。
- **不动 `document-position`**：UD1 已定（块内位置是 `path + offset`）。
- **不引入第二份内容真相**：任何「形状」都以 document 节点为准，页面只是序列化。

## 4. 分阶段

- **S1 只读基线**：写 `document-shape` 探针（节点种类 + 文本 + 对象种类序列），把两种
  后端在同一页面上的差异列成审计基线。**这一步只记录，不修。**
- **S2 codec 收口**：页面 codec 明确「顶层 `inline-object` + `line-break`」与「`block`」
  的映射；blockify / deblockify 收成一个函数（现在散在 `eikon-document-from-page`、
  投影、存盘三处）。先把「行」的唯一定义写进 `document-model.md`。
- **S3 命令层**：逐个把 `(typep … 'tree-document)` 的分支移进 `document-*` 通用函数；
  每移一个跑一次对应审计，不合并提交。
- **S4 scratch 对齐**：scratch 的保存/重开走与 `.eikon` 同一条 blockify；round-trip
  审计进门禁。
- **S5 文档**：`document-model.md` / `architecture.md` §3.1 写清「两种存储、一种形状」
  的不变量，并把 `:line` / 块 / 行内对象的关系画成一张表。

## 5. 验收

| 审计 | 覆盖 |
| --- | --- |
| `check-document-shape`（新） | 同一页面 × 两种后端的形状对照表；差异必须为空或白名单 |
| `check-eikon-roundtrip`（新） | scratch 内容 → `.eikon` → 重开 → 再存，字节稳定 |
| `check-main-surface` / `check-document-model` / eikon 三套 | 现状不回归 |

外加一条**软指标**：`code/gui` 里 `tree-document` 的命中数下降，数字写进任务结果。

## 6. 风险

- **「行」有两个概念**：`text-buffer` 的行索引 vs `:line` 节点。S2 必须先定死一个，
  否则会做出第三份行定义（UD1 的行粒度是永久边界，见 `document-model.md`）。
- **页面兼容**：v1/v2 的 `.eikon` 与退役的 `.eik` 不能读坏；codec 改动必须带旧页面
  回归（`check-eikon-format` 20 项）。
- **并发**：`document-position` / 投影相关文件沿用「同一时间一个窗口」的约束
  （[README](README.md) §1.1）。
- **范围蔓延**：S3 很容易变成「顺手重写命令层」；一次只移一类分支，门禁绿即停。

## 7. 结果

（未开工。开工后在这里写：改了哪些文件、跑过哪些命令与数字、遗留与阻塞。）
