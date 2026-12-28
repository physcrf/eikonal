;;;; eikonal.math — TeX 数学排版：公式对象与行内公式视图。
;;;;
;;;; 公式是一个 buffer item，自己知道尺寸、也会画自己。TeX 排版引擎作为
;;;; TYPESETTING/ 随本仓发布（包 EIKONAL.MATH.TYPESETTING），不再依赖核心的
;;;; EIKONAL.TYPESETTING 实现 TeX 盒；系统本身还直接接 CLIM、eikonal.eikon 的
;;;; 文档集成与 presentation/focus；依赖以 :depends-on 为准，不要靠传递依赖。
;;;;
;;;; SYMBOLS.LISP / SYMBOLS-UNICODE.LISP / CM-METRICS.LISP 是生成文件，原样随
;;;; 仓库发布，不在构建期重新生成。
(defsystem "eikonal.math"
  :version "1.0.0"
  :license "BSD"
  :description "TeX 数学排版：公式对象与行内公式视图"
  :depends-on ("eikonal.api"
               "eikonal.editor.api"
               ;; Content-specific `.eikon` integration: formula commands live
               ;; here and are compiled as part of math, not eikonal.eikon.
               "eikonal.eikon"
               ;; presentation.lisp uses eikonal.document:inline-object /
               ;; make-document-range directly; it used to arrive only through
               ;; eikonal.presentation's transitive dependency.
               "eikonal.document"
               ;; CLIM-free 的节点 presentation 协议：公式子式 kind/handle 校验。
               "eikonal.presentation"
               ;; FM2 S4c CE3：公式子环境的焦点 scope 适配器（位置派生）。
               "eikonal.focus"
               ;; formula.lisp 直接实现 eikonal.typesetting 的 typeset-display-object-p /
               ;; typeset-numbered-equation-p 协议；不能再靠 editor.api 传递。
               "eikonal.typesetting"
               "eikonal.clim")
  :serial t
  :in-order-to ((test-op (test-op "eikonal.math/typesetting-tests")))
  :components ((:module "typesetting"
                :serial t
                :components ((:file "package")
                             (:file "scaled")
                             (:file "params")
                             (:file "math-style")
                             (:file "math-font")
                             (:file "mock-font")
                             (:file "env")
                             (:file "node")
                             (:file "pack")
                             (:file "delim")
                             (:file "math-spacing")
                             (:file "skew-kerns")
                             (:file "mlist")
                             (:file "glyph-paths")
                             (:file "ams-glyph-paths")
                             (:file "mnsymbol-data")
                             (:file "cm-font-glyph-names")
                             (:file "render")
                             (:file "math-tree")
                             (:file "math-mode")))
               (:file "packages")
               (:file "symbols")
               ;; 手写补充表：*FENCES* 里有的箭头等算符（生成表只收 TeXmacs 也认的名字）。
               (:file "symbols-extra")
               ;; 码点 <-> 符号名 的双向索引：页面里的字符原子（#\ε、#\∞）要靠它
               ;; 取 CM 字形与 spacing class，变量名也要靠它归一成字符。
               (:file "symbol-index")
               (:file "symbols-unicode")
               (:file "ams-unicode-targets")
               (:file "unicode")
               (:file "cm-metrics")
               (:file "metrics")
               (:file "mnsymbol-slot-map")
               (:file "mnsymbol-mode")
               (:file "noads")
               ;; MC1a：公式语义节点 + 构造器 + 旧 list 视图（先于 FORMULA）。
               (:file "nodes")
               ;; 字母字体变体（黑板体/花体/哥特体/粗体）：命令展开成变体变量名。
               (:file "math-alphabets")
               (:file "formula")
               ;; L5 第一片：公式顶层断点单元的纯函数契约。
               (:file "l5-break")
               ;; 盒 → CLIM 绘制（字形、轮廓、rule、DRAW-TEX-BOX）。
               (:file "formula-draw")
               (:file "math-objects")
               ;; MC1a：节点 -> noad 的 CLOS 分派（复用 math-objects 的 helper）。
               (:file "node-typeset")
               ;; P7：节点 -> LaTeX 导出、LaTeX -> 节点导入（纯字符串，不依赖 CLIM/latex 包）。
               (:file "latex-export")
               ;; 基本数学命令库（名字 -> MATH-COMMAND）已拆成独立系统与包：
               ;; BASE/EIKONAL.MATH.BASE.ASD（包 EIKONAL.MATH.BASE）。它只投影
               ;; 上面几张表，不参与核心的加载顺序；核心不依赖它。
               (:file "latex-import")
               (:file "mathml-export")
               (:file "mathml-import")
               ;; 纯路径模型：焦点/选区/提交/命中共用，先于结构编辑加载。
               (:file "structure-path")
               (:file "structure")
               ;; document 侧辅助：identity/路径定位、内部坐标、选区 range、换节点提交。
               (:file "formula-nodes")
               ;; P7：文档级自动编号与引用解析。
               (:file "formula-numbering")
               ;; P7：公式 <-> 外部 LaTeX/MathML 的复制/粘贴命令。
               (:file "latex-commands")
               ;; P4 第一步：插入空公式、Tab 空槽、退出（见 tests/check-formula-input.lisp）。
               (:file "input-mode")
               ;; IO1：显式 internal 坐标的公式 slice 与 copy 适配。
               (:file "formula-slice")
               ;; MI1：部分结构、自动配对、选区 wrap、M-f/M-s 与 Esc（见
               ;; tests/check-formula-partial-input.lisp）。
               (:file "typed-input")
               ;; MI2：逐键增量结构编辑引擎（不再每键重解析整条键入串）。
               (:file "typed-run")
               (:file "input-engine")
               ;; 公式编辑上下文的命令表：焦点在公式里时优先于模式表。
               (:file "editor-table")
               ;; FM2 S4c CE3：formula-navigable（:token/:subexpression）+ 位置派生
               ;; scope provider；移动是可逆包装，不重写输入引擎。
               (:file "focus-navigable")
               ;; CP3：公式 source box → presentation（整个公式/子式/算子）。
               (:file "presentation")
               ;; `.eikon` command/open/edit integration (depends on core eikon).
               (:file "eikon-formula-commands")
               ;; P1.6：实现辅助的显式 internal 命名空间（最后加载）。
               (:file "internal-package")))

(defsystem "eikonal.math/typesetting-tests"
  :description "TeX 引擎测试：不变量 / TeX 正确性 / 快照 / SVG 回归 / 复杂公式 / bug 回归"
  :depends-on ("eikonal.math" "fiveam" "cl-quickcheck")
  :components ((:module "tests/typesetting"
                :pathname "tests/typesetting/"
                :serial t
                :components ((:file "packages")
                             (:file "fixtures")
                             (:file "invariants")
                             (:file "tex-correctness")
                             (:file "formulas")
                             (:file "formulas-extended")
                             (:file "greek-letters")
                             (:file "greek-formulas")
                             (:file "snapshots")
                             (:file "svg-regression")
                             (:file "bug-regressions"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.math.typesetting.tests
                                      :run-typesetting-tests)
               (error "typesetting test suite failed"))))
