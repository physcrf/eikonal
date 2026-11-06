# Q1-B7 第三方视角演练：只读文档写一个最小 eikonal 包

> 演练者：新来的第三方 agent（此前未接触 eikonal）。
> 日期：2026-11-04；环境：SBCL 2.6.0.debian，`eikonal.api` v13（`+API-SURFACE-VERSION+` 报 13）。
> 工作目录：`/home/crf/.quicklisp/local-projects/.b7-drill/`（不在任何仓库里）。
> 产物：`.b7-drill/eikonal.hello/`（清单 + ASD + 两个 .lisp）、`.b7-drill/check-hello.lisp`、
> `.b7-drill/check-install.lisp`、`.b7-drill/archive/hello-0.1.0/`。

## 0. 一句话结论

**能。** 只读 `extending.md` + 清单样例，约 30–40 分钟可以写出一个 `asdf:load-system`
可加载、模式/文件类型/命令都能注册的最小包；`package-install` + `package-load`
也能跑通。但「命令挂进自己的命令表」和「用文档里的自检查询验证命令」两处会卡住，
只能绕开（省略命令表 / 用内部符号），见 §4。

---

## 1. 实际读过什么

### 1.1 文档（5 篇，全部通读）

| 文件 | 用途 |
| --- | --- |
| `documentation/extending.md` | 主指引：四步加语言、清单、最小包、生命周期 |
| `documentation/api-stability.md` | 稳定/实验/内部三层，包只能引用 `:stable` |
| `documentation/package-index.md` | 九个包的清单字段与安装位置 |
| `documentation/package-system.md` | 清单键、归档、安装事务、运行时加载 |
| `documentation/mode-system.md` | `define-mode` 选项、每缓冲区状态、自省接口 |

### 1.2 清单样例（2 份，只读清单，没读同目录 .lisp）

- `../eikonal.markdown/eikonal-package.sexp`
- `../eikonal.image/eikonal-package.sexp`

### 1.3 核心源码：**0 个**

没有打开 `eikonal/code/` 下任何 `.lisp`。`dev/bootstrap.lisp` 由任务给出的命令行
**加载执行**过（不是读）；`eikonal/AGENTS.md` 是会话自动注入的，未主动读，内容只
涉及门禁，本次没有跑任何门禁。

两次「想读源码」的时刻，都按演练规则记成卡点、没有读，改用运行时自省（`documentation`、
`sb-introspect:function-lambda-list`、`symbol-value`/`fboundp`）或按文档猜：

1. `find-command-by-name` 调用报 `invalid number of arguments: 1`（§4 卡点 3）；
2. `eikonal.api:fundamental-table` 的 `symbol-value` 报 unbound（§4 卡点 1）。

---

## 2. 写包过程

### 2.1 目录

```text
.b7-drill/
  eikonal.hello/
    eikonal-package.sexp
    eikonal.hello.asd
    package.lisp
    hello.lisp
  archive/hello-0.1.0/          ; 给 package-install 用的目录归档
  check-hello.lisp              ; 自检（ASDF + 注册查询）
  check-install.lisp            ; 自检（package-install + package-load）
```

### 2.2 清单 `eikonal-package.sexp`

字段照 `package-index.md` 的表格与 `eikonal.markdown` 样例：

```lisp
(:name "hello"
 :version "0.1.0"
 :api-version 13
 :kind :runtime
 :summary "Minimal eikonal package for the B7 third-party drill"
 :description "B7 演练用最小包：注册 hello-mode、一个用户命令和一个 .hello 文件类型"
 :systems ("eikonal.hello")
 :entry-system "eikonal.hello"
 :requires ()
 :provides (:modes ("hello-mode")
            :file-types ("hello" "hlo"))
 :commands (hello-greet)
 :hooks (hello-mode-hook))
```

### 2.3 ASD（只依赖 `eikonal.api`）

```lisp
(defsystem "eikonal.hello"
  :description "B7 drill: minimal eikonal package depending only on eikonal.api"
  :version "0.1.0"
  :depends-on ("eikonal.api")
  :serial t
  :components ((:file "package")
               (:file "hello")))
```

### 2.4 注册代码

```lisp
(defpackage #:eikonal.hello
  (:use #:common-lisp #:eikonal.api)
  (:export #:hello-mode #:hello-greet #:hello-mode-hook #:hello-greeting))
```

```lisp
(in-package #:eikonal.hello)

(eikonal.api:define-user-command (hello-greet :name "Hello greet"
                                              :safety :read
                                              :approval :never
                                              :agent-callable :no)
    ()
  (format nil "Hello, world!"))

(eikonal.api:define-mode hello-mode
    (:description "Hello"
     :lighter "HELLO"
     :comment-syntax "// ")
  nil)

(eikonal.api:define-file-type ("hello" "hlo") hello-mode)
```

注意：**没有 `:command-table`，也没有 `:keys`**。原因见卡点 1（`eikonal.api` 里
没有 `define-command-table`，`fundamental-table` 在 api-only 镜像里未绑定）。

### 2.5 自检脚本

`check-hello.lisp` 自己 `asdf:load-asd` + `asdf:load-system`，再只用 `eikonal.api`
的导出查询逐个断言：

```lisp
(asdf:load-asd (merge-pathnames "eikonal.hello/eikonal.hello.asd" here))
(asdf:load-system "eikonal.hello")

(eikonal.api:find-mode 'eikonal.hello:hello-mode)
(eikonal.api:mode-lighter eikonal.hello:hello-mode)          ; => "HELLO"
(eikonal.api:find-mode-for-pathname #P"/tmp/b7-demo.hello")
(eikonal.api:find-mode-for-pathname #P"/tmp/b7-demo.hlo")
(eikonal.api:user-command-p 'eikonal.hello:hello-greet)      ; => T（:internal，见卡点 3）
(eikonal.hello:hello-greet)                                  ; => "Hello, world!"
(eikonal.api:find-hook 'eikonal.hello:hello-mode-hook)
```

另有 8 个 `api-stable-p` 断言（`define-mode` / `define-user-command` /
`define-file-type` / `find-mode` / `find-mode-for-pathname` / `find-hook` /
`mode-lighter` 全为 `T`），以及清单 plist 字段断言。

---

## 3. 跑过的命令与结果

### 3.1 ASDF 加载 + 注册自检

```sh
cd /home/crf/.quicklisp/local-projects/eikonal
sbcl --non-interactive \
  --eval '(load "dev/bootstrap.lisp")' \
  --load /home/crf/.quicklisp/local-projects/.b7-drill/check-hello.lisp
```

```text
B7 info | loading /home/crf/.quicklisp/local-projects/.b7-drill/eikonal.hello/eikonal.hello.asd
B7 ok   | asdf:load-system eikonal.hello | #<ASDF/SYSTEM:SYSTEM "eikonal.hello">
B7 ok   | find-mode 'hello-mode | #<EIKONAL.HELLO:HELLO-MODE hello-mode>
B7 ok   | mode-lighter hello-mode | "HELLO"
B7 ok   | find-mode-for-pathname demo.hello | #<EIKONAL.HELLO:HELLO-MODE hello-mode>
B7 ok   | find-mode-for-pathname demo.hlo | #<EIKONAL.HELLO:HELLO-MODE hello-mode>
B7 ok   | user-command-p 'hello-greet | T
B7 ok   | call hello-greet | "Hello, world!"
B7 ok   | find-hook 'hello-mode-hook | #S(EIKONAL.BASE:HOOK ...)
B7 ok   | api-stable-p DEFINE-MODE | T
B7 ok   | api-stable-p DEFINE-USER-COMMAND | T
B7 ok   | api-stable-p DEFINE-FILE-TYPE | T
B7 ok   | api-stable-p FIND-MODE | T
B7 ok   | api-stable-p FIND-MODE-FOR-PATHNAME | T
B7 ok   | api-stable-p FIND-HOOK | T
B7 ok   | api-stable-p MODE-LIGHTER | T
B7 ok   | user-command-p stability is :internal (documented blocker) | :INTERNAL
B7 ok   | manifest plist | ("hello" "0.1.0" 13 ("eikonal.hello")
                            (:MODES ("hello-mode") :FILE-TYPES ("hello" "hlo")))
B7-SUMMARY checks=17 failures=0
EXIT=0
```

### 3.2 包管理器安装 + 激活（额外验证“可安装”）

把包目录复制成归档布局 `.b7-drill/archive/hello-0.1.0/`，把 `*package-directory*`
绑到 `.b7-drill/packages/`（不动 `~/.eikonal.d`）：

```sh
cd /home/crf/.quicklisp/local-projects/eikonal
EIKONAL_PACKAGE_ARCHIVE_PATH=/home/crf/.quicklisp/local-projects/.b7-drill/archive \
sbcl --non-interactive \
  --eval '(load "dev/bootstrap.lisp")' \
  --load /home/crf/.quicklisp/local-projects/.b7-drill/check-install.lisp
```

```text
B7-INSTALL info | directory=/home/crf/.quicklisp/local-projects/.b7-drill/packages/
B7-INSTALL ok   | package-install hello | #S(PACKAGE-DESC :NAME "hello" :VERSION "0.1.0"
                     :SYSTEMS ("eikonal.hello") :API-VERSION 13 ... :STATUS :DECLARED ...)
B7-INSTALL ok   | package-installed-p hello | T
B7-INSTALL ok   | installed dir exists | #P".../archive/hello-0.1.0/"   ; 见卡点 5
B7-INSTALL ok   | package-load hello | #S(PACKAGE-DESC :NAME "hello"
                     :DIRECTORY #P".../packages/hello-0.1.0/" :STATUS :LOADED :LOADED-P T ...)
B7-INSTALL ok   | mode after package-load | #<EIKONAL.HELLO:HELLO-MODE hello-mode>
B7-INSTALL-SUMMARY checks=5 failures=0
EXIT=0
```

安装目录里得到 `hello-0.1.0/`、`selected.sexp`、`package-lock.sexp`，全部在
`.b7-drill/packages/` 下；`~/.eikonal.d/` 无写入。

### 3.3 中途踩到、后来绕开的错误

```text
;; 想用 1 个参数查命令（文档没写签名）
(EIKONAL.EDITOR.BASE:FIND-COMMAND-BY-NAME "Hello greet")
=> invalid number of arguments: 1
;; 运行时自省得到 (NAME COMMAND-TABLE)，需要命令表；而 api-only 镜像里
;; fundamental-table 未绑定 —— 改用 user-command-p（:internal）。
```

---

## 4. 卡点表（5 个）

### 卡点 1：命令表在 `eikonal.api` 里造不出来

| 项 | 内容 |
| --- | --- |
| 想做什么 | 照 `extending.md` §1 第一步给模式定义自己的命令表，再 `:command-table 'my-mode-table` |
| 文档怎么说 | §1 第一步：`(eikonal.clim:define-command-table my-mode-table :inherit-from (eikonal.editor.base:fundamental-table))`；§2 又说「新包优先只依赖 `eikonal.api`」「九个包不引用 `eikonal.base` / `eikonal.editor.base`」，`api-stability.md` §3 还把 `.lisp` 里 `eikonal.editor.base:` 单冒号引用计为 0 |
| 实际卡在哪 | `eikonal.api` 不导出 `define-command-table`（`find-symbol` 为 ABSENT），只导出 `fundamental-table` / `global-table` 两个指称；而 api-only 镜像里这两个变量**未绑定**（`symbol-value` → unbound-variable），拿不到表对象。照文档写就必须引用 CLIM / `editor.base`，直接违反依赖边界 |
| 建议 | ① 在 `eikonal.api` 增加 `define-command-table`（或在 `define-mode` 里允许自动建表）；② 否则在 `extending.md` 明确写「最小包先省略 `:command-table`/`:keys`，命令挂表要等编辑器运行时」；③ 顺手把 §1 示例里的 `eikonal.editor.base:fundamental-table` 单冒号写法改掉，否则抄示例就过不了 `check-package-api-boundary` |

### 卡点 2：文档推荐的扩展入口被归进 `:internal`

| 项 | 内容 |
| --- | --- |
| 想做什么 | 用文档点名的入口写包：`define-minor-mode` / `define-global-minor-mode`，或按任务提示试 `register-document-format` |
| 文档怎么说 | `extending.md` §1 第二步：「`define-minor-mode` 参数相同；`define-global-minor-mode` 对所有缓冲区生效」；`mode-system.md` §2 同 |
| 实际卡在哪 | `api-stability.md` 规则 4 要求包与 `extending.md` 只引用 `:stable`，但实测 `(api-stability 'define-minor-mode)` → `:INTERNAL`、`define-global-minor-mode` → `:INTERNAL`、`register-document-format` → `:INTERNAL`。照文档用就踩规则；按规则不用就少一半扩展能力 |
| 建议 | 要么把这些入口升到 `:stable`（`define-minor-mode` 是包作者的日常），要么在 `extending.md` 每个入口旁标注稳定性，并把这些符号从「推荐写法」里拿掉。`register-document-format` 要么升稳定，要么在文档里改指向 `register-document-object-kind`（实测 `:STABLE`） |

### 卡点 3：自检查询要么不存在、要么是内部符号、要么签名没写

| 项 | 内容 |
| --- | --- |
| 想做什么 | 只用 `eikonal.api` 的导出查询证明「命令真的注册上了」「列出所有模式」 |
| 文档怎么说 | `mode-system.md` §6：「`find-mode` / `all-registered-modes` / `mode-definition-order` 供审计与 `C-h m`」；`api-stability.md` 只给 `api-stability` / `api-symbols` 两个查询 |
| 实际卡在哪 | ① `all-registered-modes`、`mode-definition-order`、`mode-summary` 在 `EIKONAL.API` 里 **ABSENT**（它们是内部包的符号）；② 能查命令的 `user-command-p` 是 `:INTERNAL`，`command-line-entries-of-table` 也是 `:INTERNAL`；③ 稳定面的 `find-command-by-name` 文档只写「按 NAME 找命令」，实际签名是 `(NAME COMMAND-TABLE)`，1 个参数直接 `invalid number of arguments`，且命令表在 api-only 镜像里拿不到（卡点 1）。结果：**没有一条稳定面路径能证明命令注册** |
| 建议 | ① 把 `all-registered-modes` 之类收进稳定面，或在文档里标明「这是内部符号，包不要用」；② 给命令注册一个稳定的布尔查询（把 `user-command-p` 升稳定最省事）；③ 在 `api-stability.md`/`extending.md` 附一张「自检常用查询 + 签名」小表 |

### 卡点 4：`define-user-command` 省略 `:command-table` 的语义没写

| 项 | 内容 |
| --- | --- |
| 想做什么 | 在不依赖 CLIM 的前提下定义一个 M-x 可见的用户命令 |
| 文档怎么说 | `extending.md` §1 只给带 `:command-table my-table` 的示例；`command-layer.md` 被链接但没读（不在允许清单里），`extending.md` 正文没提省略时的默认归属 |
| 实际卡在哪 | 省略 `:command-table` 能加载、函数 `hello-greet` 有定义、`user-command-p` → `T`；但 `(find-command-by-name "Hello greet" fundamental-table)` → `NIL`（表本身不可用），**无法确认它进了哪张表、M-x 是否真能看见**。文档也没说省略时是进全局表、还是只登记命令名 |
| 建议 | 在 `define-user-command` 的 docstring 与 `extending.md` 写明：省略 `:command-table` 时命令只登记名字/函数，不进任何表；以及「要在 M-x 出现必须挂表」。再给一个 headless 可复制的验证片段 |

### 卡点 5：`package-install` 返回的描述符不是已装状态

| 项 | 内容 |
| --- | --- |
| 想做什么 | 装完包后拿返回的描述符判断装到哪、是否已装 |
| 文档怎么说 | `package-system.md` §7：「安装事务…登记 ASDF 与扩展清单」；`package-install` docstring：「安装 PACKAGE，返回描述符」 |
| 实际卡在哪 | 返回的 desc 里 `:DIRECTORY` 仍指归档源 `archive/hello-0.1.0/`、`:INSTALLED-P NIL`、`:STATUS :DECLARED`；但同一时刻 `package-installed-p` → `T`，`packages/hello-0.1.0/` 已存在，`package-load` 返回的才是 `:DIRECTORY packages/hello-0.1.0/`、`:LOADED-P T`。调用方若信返回值会以为没装上 |
| 建议 | `package-install` 返回刷新后的已装描述符；或文档明确「返回值是归档侧描述符，装没装用 `package-installed-p` 查」 |

---

## 5. 其它小摩擦（不计入卡点）

1. **清单键两套写法**：`extending.md` 用 `:provides (:modes ... :file-types ...)`，
   `package-system.md` §4 的表格写的是顶层 `:modes` / `:file-types`；`:commands` /
   `:hooks` 只在样例清单里出现，没进表格。我按 `:provides` 写，`package-desc` 能正确
   归一化（`desc` 里同时有 `:PROVIDES` 与展开后的 `:MODES`/`:FILE-TYPES`），但文档
   没说明两者等价。
2. **清单样例的位置**：任务说「同目录下 `eikonal.markdown/`」，实际在
   `local-projects/` 根下（与 `eikonal/` 同级），不在 `documentation/` 里。
3. **构建产物落在 `eikonal/` 下**：`dev/bootstrap.lisp` 的 ASDF 输出翻译把演练包的
   fasl 写进 `eikonal/_eikonal-fasl/user-cache/.../.b7-drill/...`。不是源码修改，但
   演练后会清理掉这个子树；如果要求「eikonal/ 一个字节都不多」，需要在 drill 里
   显式改 `asdf:*output-translations*`。
4. `mode-system.md` §6 说 `describe-mode` / `mode-summary-string` 给帮助与 M-x 用，
   但 `mode-summary`、`mode-summary-string` 都不在 `EIKONAL.API`；包作者拿不到。

---

## 6. 耗时估计

| 阶段 | 实际（agent 墙钟） | 人类估计 |
| --- | --- | --- |
| 读 5 篇文档 + 2 份清单 | ~2 分钟 | 15–20 分钟 |
| 写清单/ASD/注册代码 | ~2 分钟 | 10 分钟 |
| 调通 ASDF 加载 | ~1 分钟（一次成功） | 5–10 分钟 |
| 写自检 + 改查询（踩卡点 3） | ~2 分钟 | 10–15 分钟 |
| 装包验证 + 报告 | ~2 分钟 | 10 分钟 |
| **合计** | **~7 分钟** | **~45–60 分钟** |

人类第一次上手（不熟 eikonal、但熟 CL/ASDF）大约 **40–60 分钟**；卡点 1/3 会吃掉
一半时间。

---

## 7. 结论

**按文档能否在 1 小时内写出可加载的包：能（是）。**

理由：`extending.md` 的「模式 + 文件类型 + 清单 + ASD」四件事写得足够照抄，
`package-index.md` 的字段表与两份样例清单能直接拼出合法 `eikonal-package.sexp`；
我的包一次 `asdf:load-system` 成功，17 项注册自检全绿，`package-install` +
`package-load` 也通过。真正会卡住的是两件事：**自定义命令表**（api 不提供）与
**用文档里的查询验证命令**（查询不在稳定面/不存在/签名没写）。这两点不影响
「最小可加载包」，但会让「带按键绑定的完整语言包」在只依赖 `eikonal.api` 的前提下
写不出来，也会让第三方在自检上多绕 10–15 分钟。

---

## 附录：复现

```sh
# 1) ASDF 加载 + 注册自检
cd /home/crf/.quicklisp/local-projects/eikonal
sbcl --non-interactive --eval '(load "dev/bootstrap.lisp")' \
     --load /home/crf/.quicklisp/local-projects/.b7-drill/check-hello.lisp

# 2) 包管理器安装 + 激活
EIKONAL_PACKAGE_ARCHIVE_PATH=/home/crf/.quicklisp/local-projects/.b7-drill/archive \
sbcl --non-interactive --eval '(load "dev/bootstrap.lisp")' \
     --load /home/crf/.quicklisp/local-projects/.b7-drill/check-install.lisp
```

演练只读文档，未修改 `eikonal/` 中任何既有文件；本报告是唯一新增文件。

## 回填（作者按，2026-11-04）

- 卡点 1（`extending.md` 示例引用 `eikonal.clim`/`eikonal.editor.base`）与卡点 3 的
  签名缺失：**已修（2026-11-05）** —— §1 改成 `eikonal.api:global-table` 表指称写法，
  并加了「只用稳定面的自检查询」小表（含 `find-command-by-name` 两参数签名）；
  `check-api-surface` 加了「§1 代码块不许出现 clim/editor.base」与「自检表在不在」
  两条断言。
  **另一半不成立**：`GLOBAL-TABLE` 是 `eikonal.api` 稳定面导出的（用表符号作指称），
  `check-api-surface` 的「只用稳定面的最小客户端」现在真的用
  `define-mode` / `define-file-type` / `define-user-command` + `find-mode` /
  `find-mode-for-pathname` / `find-command-by-name` 跑通了。
- 卡点 2（`define-minor-mode` / `register-document-format` 是 `:INTERNAL`）：要么把
  它们提到 `:EXPERIMENTAL`，要么把文档改成「包暂不可用」。属于 API 面决策，另立。
- 卡点 4（省略 `:command-table` 的归属）：可在 `command-layer.md` 补一句；未做。
- 卡点 5（`package-install` 返回旧描述符、`:INSTALLED-P NIL`）：**实现 bug**，已记进
  Q1 §7.3 第 9 条，另立任务修（影响第三方自检，不影响安装本身）。
- 演练本身达到验收：卡点 5 ≤ 5、核心源码文件数 0、最小包可加载。
