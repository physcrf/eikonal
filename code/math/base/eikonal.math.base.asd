;;;; eikonal.math.base -- 基本数学命令库（TeX 本来的命令）。
;;;;
;;;; 领域包（notation/calculus/quantum/units/…）只从本系统取「写公式的基本命令」
;;;; 与命令目录；本系统不定义学科词汇。
;;;;
;;;; 只做投影：符号表、复合符号、函数/大算符/定界符表与 LaTeX 名字表都由
;;;; eikonal.math 生成或手写维护，这里把它们收成「名字 -> MATH-COMMAND」一条记录，
;;;; 供补全、模板、文档与导出共用；不碰 node/formula，不新增排版方法。
(defsystem "eikonal.math.base"
  :version "1.0.0"
  :license "BSD"
  :description "基本数学命令库：名字 -> MATH-COMMAND（种类/字形/LaTeX/说明），供补全、模板与导出"
  :depends-on ("eikonal.math")
  :serial t
  :components ((:file "packages")
               (:file "commands")))
