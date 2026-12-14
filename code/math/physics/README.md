# eikonal.math.physics

物理学的常用数学命令，仿 LaTeX 的 [`physics`](https://ctan.org/pkg/physics) 包。

和 [`eikonal.math.base`](../base/README.md) 分开放：TeX 本来就有的命令（符号/函数/
大算符/定界符/结构命令）是那一层的**命令目录**；本系统只放 physics 新增的命令
（`qty`/`abs`/`dv`/`bra`/`comm`…），不往基本目录里加条目。

命令都是普通函数，**只用 [`eikonal.math.base`](../base/README.md) 的基本命令**
（`SEQ`/`VAR`/`FRAC`/`SUP`/`DELIM`/`MID`/`OPERATOR`/`SPACING`/`RELATION`）构造
基本节点，因此排版、LaTeX 导出、MathML 导出、页面存盘都不需要为本系统写新方法。

状态：第一片（2026-11-27）—— 命令、页面构造器、审计（`eikonal.math/tests/check-math-physics.lisp`，44 项）
已落地；键入层（`C-c C-\` 补全、模板调色板）尚未接，见「缺口」。

## 系统

| 系统 | 说明 |
| --- | --- |
| `eikonal.math.physics` | 命令 + 页面构造器（`.eikon` 里可直接写 `(eikonal.math.physics:dv (var "f") (var "x"))`） |

依赖 `eikonal.math.base`（基本数学命令：构造器 + 命令目录）与 `eikonal.page`
（页面构造器登记）；不再直接依赖 `eikonal.math`。

## 命令

| 命令 | 结果 | LaTeX |
| --- | --- | --- |
| `(qty x)` | 自适应圆括号 | `\left(x\right)` |
| `(qty x :open "[" :close "]")` | 换定界符（`lbrace`/`rbrace`、`langle`/`rangle`…） | `\left[x\right]` |
| `(abs x)` / `(norm x)` | 绝对值 / 范数 | `\left|x\right|` / `\left\|x\right\|` |
| `(dd)` / `(dd x)` | 微分 d / d x | `\mathrm{d}` / `\mathrm{d}x` |
| `(dv f x)` / `(dv f x :n 2)` | d^n f / dx^n | `\frac{\mathrm{d}f}{\mathrm{d}x}` |
| `(pdv f x [:n n])` | ∂^n f / ∂x^n | `\frac{\partial f}{\partial x}` |
| `(ket a)` / `(bra a)` | \|a⟩ / ⟨a\| | `\left|a\right\rangle` |
| `(braket a b)` | ⟨a\|b⟩（只给一个参数是 ⟨a\|a⟩） | `\left\langle a\middle|b\right\rangle` |
| `(ev A psi)` | ⟨psi\|A\|psi⟩ | `\left\langle \psi\middle|A\middle|\psi\right\rangle` |
| `(mel a A b)` | ⟨a\|A\|b⟩ | 同上换成 b |
| `(Tr A)` / `(Tr A :style :lower)` | Tr[A] / tr[A] | `\operatorname{Tr}\left[A\right]` |
| `(comm A B)` / `(comm A B :form :anticommutator)` / `(acomm A B)` | [A,B] / {A,B} | `\left[A,B\right]` |
| `(order x)` | O(x) | `O\left(x\right)` |
| `(ne a b)` | a ≠ b | `a\neq b` |
| `(grad f)` / `(divergence E)` / `(curl E)` / `(laplacian f)` | ∇f / ∇·E / ∇×E / ∇²f | `\nabla\,f` … |

`eikonal.math.physics:*physics-commands*` 是同一张表（名字、参数表、说明），
`physics-command-names` / `physics-command-p` 给补全与文档用。

## 设计：命令展开成基本节点

命令返回的是**基本节点**，所以：

* **页面存盘写的是展开式**。`(dv (var "f") (var "x"))` 存成
  `(make-math-formula (frac (seq (upright "d") …) …) …)`，读回页面**不需要**本系统；
  页面头部也不必声明 `eikonal.math.physics`。代价是页面里看不出原来写的是 `\dv`。
* **LaTeX 导出就是基本节点的导出**（`\frac{\mathrm{d}f}{\mathrm{d}x}`），与 physics
  包排出来的结果一致，不依赖 LaTeX 端装 physics。
* **排版不新增方法**：`DELIM` 的 `\middle|`、`SUP`、`FRAC` 都是现成的。

保留命令名需要新的节点类（带 `make-load-form` 与 `node-head-name`），那是另一片。

## 与 physics 包的差异

* `\div` 是 LaTeX 的除号，散度叫 `divergence`（physics 包把 `\div` 重定义成 ∇·）。
* `\neq` 在 Computer Modern 里没有单字形（plain.tex 是 `\not=`），本仓的符号表也没有
  槽位，所以 `(var "neq")` 画不出来；`(ne a b)` 用 `RELATION :neq`，导出 `a \neq b`，
  **屏幕上的字形待补**（要么给排版加 `\not` 叠印，要么给符号表补槽位）。

## 缺口（下一步）

* **键入层**：命令名还没有进 `C-c C-\` 补全与模板调色板（`structure.lisp` 的
  `formula-typed-template` 是固定 `cond`，需要一个扩展钩子）。
* **命令名存盘**：见上，需要 `math-command` 节点类。
* 矩阵族（`mqty`/`pmqty`/`smqty`）、`\eval`、`\order` 的上标形式、`\vb`/`\va`/`\vu`
  等向量粗体（要先决定粗体字形从哪来）。

## 构建与测试

```lisp
(asdf:load-asd #p"…/eikonal.math/physics/eikonal.math.physics.asd")
(asdf:load-system "eikonal.math.physics")
```

```sh
cd ../eikonal.math/tests && sbcl --non-interactive --load check-math-physics.lisp
```
