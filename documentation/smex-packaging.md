# smex 抽包与 M-x 回落

> 状态：design；最后核对：2026-10-27。
> 本文是 [package-split-plan.md](package-split-plan.md) 的 P2.4 子规划。

## 0. 一句话

M-x 的增强选择器（smex）从核心 UI 抽成普通包 `eikonal.smex`；核心保留一个可用的
minibuffer 回落。装 smex 才有 fuzzy、历史排序和加高浮层。

## 1. 现状

- `code/gui/clim-esa/smex.lisp` 直接定义在 `eikonal.editor.base` 包里；
- `extended-command.lisp` 直接调用 `smex-read-command`；
- `help.lisp` 调用 `smex-command-name`；
- 浮层用 CLIM 直接设 ink/text-style；
- 历史/计数落在 chat state 目录的 `smex.sexp`；
- `check-smex` 是核心审计。

## 2. 目标包

```lisp
(:name "smex"
 :version "0.1.0"
 :api-version 5
 :kind :runtime
 :summary "M-x 增强选择器"
 :systems ("eikonal.smex")
 :entry-system "eikonal.smex"
 :requires ()
 :provides (:modes () :file-types ())
 :commands (...))
```

- ASDF 依赖 `eikonal.api`、核心 `eikonal.rich-text`、`eikonal.clim`；
- 现有 fuzzy/最近使用/次数排序/历史落盘/浮层/按键列/选中高亮整体迁入；
- 浮层文字统一走 rich-text；
- 自己的 `smex.sexp` 状态文件，不依赖 chat 内部路径；
- 命令表绑定在包加载时加、卸载时摘。

## 3. 核心 M-x 回落

核心保留：

- `execute-extended-command` 命令与 M-x 键绑定；
- minibuffer 回落：按显示名/函数名查命令、TAB 前缀补全、RET 执行、C-g 取消；
- `smex-command-name`、命令表条目/按键/可见性查询等通用工具；
- 运行时 provider 钩子：smex 加载后接管选择器。

没有 smex 时：

- M-x 仍可用；没有 fuzzy、历史排序、加高浮层；
- 命令执行、参数读取、取消行为不变；
- 这是功能降级，不是报错或空白。

## 4. API v5

smex 现在直接使用 `eikonal.editor.base` 内部符号和 frame/overlay 细节。抽包时把
最小面加进 API v5：

- 命令表条目/按键/可见性查询；
- M-x 选择器 provider 注册/摘除；
- 浮层宿主/父 sheet/最小高度；
- 状态目录（或包自己管理）。

包不直接引用 `eikonal.editor.base::`。如果某个内部面暂时无法公开，先在 API 加
窄接口，不把整个 editor 暴露给包。

## 5. 帮助解耦

`help.lisp` 现在调用 `smex-command-name`。这个函数是通用命令名工具，移入核心
（`eikonal.editor.base` 或 API），help 不再依赖 smex 包。

## 6. 测试

- `check-smex` 迁到 smex 仓；
- 核心新增“无 smex = M-x 回落”审计；
- 两条路径都覆盖：查询、匹配、TAB、RET、C-g、参数读取；
- 加载/卸载 smex：provider 注册/摘除，M-x 行为切换正确；
- 浮层样式走 rich-text，无第二套 ink 分支；
- 状态文件读写/损坏恢复。

## 7. 风险

| 风险 | 缓解 |
| --- | --- |
| smex 深耦合 editor.base/浮层 | API v5 只放命令元数据/provider/浮层宿主 |
| 抽包后 API 面过大 | 窄接口 + 可选 fallback；不暴露整个 editor |
| M-x 两套行为不一致 | provider 注册/摘除；两条路径都跑审计 |
| 历史文件路径变化 | 迁移旧文件或明确新路径 |

预计 **1.5–2.5 轮**，属于 package-split-plan 的 P2.4。
