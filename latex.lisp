;;;; eikonal.export/latex — LaTeX 后端（语义投影，不跑 TeX）。
;;;;
;;;; EX1.4：语义投影的实现目前仍在 `eikonal.eikon`（XR1 的编号/引用/图题/bib 都
;;;; 依赖它自己的索引）；本系统只做**后端适配**，让 `eikonal.export:export-document
;;;; :format :latex` 与 GUI 命令走同一条语义。这是 EX1 §8 风险 3 允许的回退形态：
;;;; 「export 提供薄封装、实现留在 eikonal.eikon」。
;;;;
;;;; 真正的搬运要求把 cross-reference / index / figure 一并搬走，放到 LaTeX 后端
;;;; 单独一轮做；本文件保持没有第二份投影。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.export.latex
  (:use #:common-lisp)
  (:local-nicknames
   (#:exp #:eikonal.export))
  (:export
   #:latex-backend
   #:latex-backend-p
   #:eikon-export-latex-function))

(in-package #:eikonal.export.latex)

(defun latex-backend-p (object)
  (typep object 'latex-backend))

(defclass latex-backend (exp:export-backend)
  ()
  (:default-initargs :name :latex)
  (:documentation
   "LaTeX：整文档一个 `<basename>.tex`（书类还会给每个 \include 章一个文件）。"))

(defun eikon-export-latex-function ()
  "已加载的语义投影函数，或 NIL。

用符号查找而不是直接引用：基础系统不依赖 eikonal.eikon；后端系统加载时它一定在。"
  (let ((symbol (find-symbol "EIKON-EXPORT-LATEX" "EIKONAL.EIKON")))
    (and symbol (fboundp symbol) (symbol-function symbol))))

(defmethod exp:backend-page ((backend latex-backend) page pathname
                             &key &allow-other-keys)
  (declare (ignore backend page pathname))
  (error 'exp:export-latex-error
         :message "LaTeX 是整文档格式，没有「单页」导出；请用 EXPORT-DOCUMENT。"))

(defmethod exp:backend-document ((backend latex-backend) pages directory
                                 &key document basename engine citations
                                   &allow-other-keys)
  (declare (ignore backend pages))
  (let ((function (eikon-export-latex-function)))
    (unless function
      (error 'exp:export-latex-error
             :message "语义投影没有加载：先 (asdf:load-system \"eikonal.eikon\")，再导出 LaTeX。"))
    (unless document
      (error 'exp:export-latex-error
             :message "LaTeX 导出需要 :DOCUMENT（页面模型只带不含对象的投影）。"))
    ;; 只有调用方给了 ENGINE/CITATIONS 才覆盖语义投影的默认值；否则保持
    ;; EIKON-EXPORT-LATEX 自己的 *EIKON-LATEX-ENGINE* / :HYPERLINK。
    (apply function document directory
           :basename (or basename "book")
           (append (when engine (list :engine engine))
                   (when citations (list :citations citations))))))

(exp:register-export-backend (make-instance 'latex-backend))
