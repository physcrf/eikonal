;;; BK1 P2：`:include` 块、生成块声明、按块保存、缺文件/循环、骨架。
;;;
;;;   sbcl --non-interactive --load check-eikon-include.lisp
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-include/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun page-with-fields (fields &rest forms)
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires ()")
    (loop for (key value) on fields by #'cddr
          do (format out " ~s ~s" key
                     (if (eq key :style)
                         (intern (string-upcase
                                  (if (symbolp value) (symbol-name value) value))
                                 :keyword)
                         value)))
    (format out ")~%")
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun page (&rest forms)
  (apply #'page-with-fields '() forms))

(defun include-form (path &key title)
  (format nil "(block :include '() :attributes (list :path ~s~@[ :title ~s~]))"
          path title))

(defun heading-form (text level)
  (format nil "(block :heading (list ~s) :attributes (list :heading-level ~d))"
          text level))

(defun nodes (document)
  (coerce (eikonal.document:document-nodes document) 'list))

(defun include-blocks (document)
  (remove-if-not #'eikonal.eikon:eikon-include-block-p (nodes document)))

(defun node-text (node)
  (eikonal.document:node-plain-text node))

(defun doc-text (document)
  (with-output-to-string (out)
    (dolist (node (nodes document))
      (write-string (eikonal.document:node-plain-text node) out))))

;;; ---------------------------------------------------------------------------
;;; 1. 内联 + 外置混合：加载、round-trip、保存只写声明
;;; ---------------------------------------------------------------------------

(defparameter *chapter-one*
  (write-file (merge-pathnames "ch1.eikon" *dir*)
              (page-with-fields '(:style "generic" :title "Chapter One")
                                (heading-form "Chapter One" 1)
                                "\"one body\"")))
(defparameter *chapter-two*
  (write-file (merge-pathnames "ch2.eikon" *dir*)
              (page (heading-form "Chapter Two" 1)
                    "\"two body\"")))
(defparameter *book-path*
  (write-file (merge-pathnames "book.eikon" *dir*)
              (page (heading-form "Book" 1)
                    "\"inline intro\""
                    (include-form "ch1.eikon" :title "One")
                    (include-form "ch2.eikon"))))

(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (blocks (include-blocks document)))
  (check "混合书打开加载了两章" (= 2 (length blocks)))
  (check "两章状态是 :loaded"
         (every (lambda (block)
                  (eq (eikonal.eikon:eikon-include-status block) :loaded))
                blocks))
  (check "内联正文还在" (search "inline intro" (doc-text document)))
  (check "子章正文进来" (search "one body" (doc-text document)))
  (check "第二章正文进来" (search "two body" (doc-text document)))
  (check "自动加载不算改动"
         (not (eikonal.base:tree-document-modified-p document)))
  ;; 保存父页：include 只写声明，正文不摊进父页。
  (let ((text (progn (eikonal.eikon:eikon-document-save document *book-path*)
                     (read-file *book-path*))))
    (check "父页写 include 声明" (search "block :include" text))
    (check "父页不写子章正文" (not (search "one body" text)))
    (check "运行时状态不进文件" (not (search "include-status" text)))
    (check "子章路径仍在" (search "ch1.eikon" text)))
  ;; 重开：声明还在，正文重新加载。
  (let ((reopened (eikonal.eikon:eikon-document-load *book-path*)))
    (check "重开后仍有两章"
           (= 2 (length (include-blocks reopened))))
    (check "重开后正文不变"
           (and (search "one body" (doc-text reopened))
                (search "two body" (doc-text reopened))))))

;;; ---------------------------------------------------------------------------
;;; 2. 只写脏章
;;; ---------------------------------------------------------------------------

(sleep 1.1)
(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (blocks (include-blocks document))
       (first-block (first blocks))
       (first-path (namestring (eikonal.eikon:eikon-include-resolved-path
                                document first-block)))
       (second-path (namestring (eikonal.eikon:eikon-include-resolved-path
                                 document (second blocks))))
       (first-time (file-write-date first-path))
       (second-time (file-write-date second-path))
       (index (position first-block (nodes document) :test #'eq)))
  ;; 未修改：保存父页不碰任何子章。
  (eikonal.eikon:eikon-document-save document *book-path*)
  (check "未修改时不写子章（mtime 不变）"
         (and (eql first-time (file-write-date first-path))
              (eql second-time (file-write-date second-path))))
  ;; 在第一块的第一个 text-run 里插一段字，走 session-edit（块内编辑 → 顶层脏）。
  (let* ((session (eikonal.editor.api:make-document-session
                   document :backend :tree
                   :mode (eikonal.editor.api:find-mode
                          'eikonal.eikon:eikon-mode)))
         (position (eikonal.document:make-document-position-path
                    (vector index 1) 0)))
    (eikonal.editor.api:session-edit
     session :insert-text
     :range (eikonal.document:make-document-range position position)
     :nodes (list "EDIT "))
    (check "块内编辑把该章标脏"
           (member index (eikonal.base:tree-document-dirty-roots document)))
    (eikonal.eikon:eikon-document-save document *book-path*)
    (check "脏章写回子文件" (search "EDIT" (read-file first-path)))
    (check "第六章（第二章）没被重写"
           (eql second-time (file-write-date second-path)))
    (check "子章 style/title 进新导言（PF1.4）"
           (and (search ":style :generic" (read-file first-path))
                (search ":title \"Chapter One\"" (read-file first-path))))))

;;; ---------------------------------------------------------------------------
;;; 3. 缺文件与循环：块级占位 + 原因，不阻断整本书
;;; ---------------------------------------------------------------------------

(defparameter *missing-path*
  (write-file (merge-pathnames "missing-book.eikon" *dir*)
              (page (heading-form "Still Editable" 1)
                    (include-form "no-such-chapter.eikon"))))

(let* ((document (eikonal.eikon:eikon-document-load *missing-path*))
       (block (first (include-blocks document))))
  (check "缺文件是 :missing 块级占位"
         (eq (eikonal.eikon:eikon-include-status block) :missing))
  (check "缺文件带原因"
         (search "no-such-chapter.eikon" (eikonal.eikon:eikon-include-error block)))
  (check "缺 include 不影响别的内容"
         (search "Still Editable" (doc-text document)))
  (check "缺 include 的父页仍可编辑（不算改动）"
         (not (eikonal.base:tree-document-modified-p document)))
  (eikonal.eikon:eikon-document-save document *missing-path*)
  (check "缺 include 保存仍写声明"
         (search "no-such-chapter.eikon" (read-file *missing-path*))))

(defparameter *cycle-a*
  (write-file (merge-pathnames "cycle-a.eikon" *dir*)
              (page (include-form "cycle-b.eikon"))))
(write-file (merge-pathnames "cycle-b.eikon" *dir*)
            (page (include-form "cycle-a.eikon")))

(let* ((document (eikonal.eikon:eikon-document-load *cycle-a*))
       (top-block (first (include-blocks document)))
       (nested (first (remove-if-not
                       #'eikonal.eikon:eikon-include-block-p
                       (coerce (eikonal.document:node-children top-block) 'list)))))
  (check "循环没有被无限加载（a→b 加载成功）"
         (eq (eikonal.eikon:eikon-include-status top-block) :loaded))
  (check "b 里 include a 成 :cycle 占位"
         (and nested (eq (eikonal.eikon:eikon-include-status nested) :cycle)))
  (check "循环占位有原因"
         (and nested (search "循环" (eikonal.eikon:eikon-include-error nested)))))

;;; ---------------------------------------------------------------------------
;;; 4. 懒加载开关与生成块
;;; ---------------------------------------------------------------------------

(let ((eikonal.eikon:*eikon-auto-load-includes* nil))
  (let* ((document (eikonal.eikon:eikon-document-load *book-path*))
         (blocks (include-blocks document)))
    (check "关掉自动加载后是 :unloaded"
           (every (lambda (block)
                    (eq (eikonal.eikon:eikon-include-status block) :unloaded))
                  blocks))
    (check "未加载块有可见占位"
           (search "未加载"
                   (eikonal.document:node-plain-text (first blocks))))
    (check "显式 load-includes 加载两章"
           (= 2 (eikonal.eikon:eikon-load-includes document)))
    (check "加载后状态变 :loaded"
           (every (lambda (block)
                    (eq (eikonal.eikon:eikon-include-status block) :loaded))
                  (include-blocks document)))))

(defparameter *generated-path*
  (write-file (merge-pathnames "generated.eikon" *dir*)
              (page (heading-form "Title" 1)
                    "(block :toc (list \"stale\") :attributes (list :depth 2))")))

(let* ((document (eikonal.eikon:eikon-document-load *generated-path*))
       (toc (find :toc (nodes document)
                  :key (lambda (node)
                         (and (typep node 'eikonal.document:block)
                              (eikonal.document:node-block-kind node)))))
       (text (progn (eikonal.eikon:eikon-document-save document *generated-path*)
                    (read-file *generated-path*))))
  (check "生成块被认出" (and toc (eikonal.eikon:eikon-generated-block-p toc)))
  (check "生成块只存声明（children 不落盘）"
         (not (search "stale" text)))
  (check "生成块属性保留" (search ":depth 2" text)))

;;; ---------------------------------------------------------------------------
;;; 4a. provider-registered generated block
;;; ---------------------------------------------------------------------------

(let* ((kind :test-generated)
       (path (write-file (merge-pathnames "generated-extension.eikon" *dir*)
                         (page "(block :test-generated '() :attributes '())")))
       (document nil))
  (eikonal.eikon:register-eikon-generated-block
   kind
   (lambda (document block)
     (declare (ignore document block))
     (list (eikonal.document:make-block
            :paragraph
            (list (eikonal.document:make-text-run "generated-extension"))))))
  (setf document (eikonal.eikon:eikon-document-load path))
  (let* ((block (first (nodes document)))
         (saved (progn (eikonal.eikon:eikon-document-save document path)
                       (read-file path))))
    (check "注册的生成块生成器被调用"
           (search "generated-extension" (node-text block)))
    (check "注册的生成块保存只写声明"
           (not (search "generated-extension" saved))))
  (eikonal.eikon:unregister-eikon-generated-block kind)
  (check "注销后生成块不再被认出"
         (not (eikonal.eikon:eikon-generated-block-p
               (first (nodes document))))))

;;; ---------------------------------------------------------------------------
;;; 5. 标题骨架
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (skeleton (eikonal.eikon:eikon-heading-skeleton document)))
  (check "骨架含内联标题"
         (find :heading skeleton :key (lambda (entry) (getf entry :kind))))
  (check "骨架含 include 条目"
         (find :include skeleton :key (lambda (entry) (getf entry :kind))))
  (check "骨架含已加载子章的标题"
         (find "Chapter One" skeleton
               :key (lambda (entry) (getf entry :text))
               :test #'equal)))

;;; ---------------------------------------------------------------------------
;;; 6. 加载预算（BK1 P5 第一片）：超预算的章不解析，变 :budget 占位
;;; ---------------------------------------------------------------------------

(defparameter *budget-dir* (merge-pathnames "budget/" *dir*))
(ensure-directories-exist *budget-dir*)
(dotimes (chapter 3)
  (write-file (merge-pathnames (format nil "ch~d.eikon" (1+ chapter)) *budget-dir*)
              (page (heading-form (format nil "Budget Chapter ~d" (1+ chapter)) 1)
                    (format nil "~s" (make-string 60000 :initial-element #\b)))))
(defparameter *budget-path*
  (write-file (merge-pathnames "budget-book.eikon" *dir*)
              (page (include-form "budget/ch1.eikon")
                    (include-form "budget/ch2.eikon")
                    (include-form "budget/ch3.eikon"))))

(let* ((eikonal.eikon::*eikon-include-load-budget* 100000)
       (document (eikonal.eikon:eikon-document-load *budget-path*))
       (blocks (include-blocks document))
       (statuses (mapcar #'eikonal.eikon:eikon-include-status blocks)))
  (check "预算只加载第一段，其余 :budget"
         (equal statuses '(:loaded :budget :budget))
         (format nil "~s" statuses))
  (check "预算占位保留原因"
         (search "超出加载预算"
                 (eikonal.document:node-plain-text (second blocks))))
  (let ((eikonal.eikon::*eikon-include-load-budget* nil)
        (eikonal.eikon::*eikon-include-loaded-bytes* 0))
    (eikonal.eikon:eikon-load-includes document))
  (check "无预算显式加载补齐全部章"
         (every (lambda (block)
                  (eq (eikonal.eikon:eikon-include-status block) :loaded))
                (include-blocks document))))

;;; ---------------------------------------------------------------------------
;;; 7. 卸载边界（BK1 P5 第一片）：有未保存改动拒绝，保存后可退回声明
;;; ---------------------------------------------------------------------------

(defparameter *unload-dir* (merge-pathnames "unload/" *dir*))
(ensure-directories-exist *unload-dir*)
(dotimes (chapter 2)
  (write-file (merge-pathnames (format nil "u~d.eikon" (1+ chapter)) *unload-dir*)
              (page (heading-form (format nil "Unload Chapter ~d" (1+ chapter)) 1)
                    (format nil "~s" (format nil "body ~d" (1+ chapter))))))
(defparameter *unload-path*
  (write-file (merge-pathnames "unload-book.eikon" *dir*)
              (page (include-form "unload/u1.eikon")
                    (include-form "unload/u2.eikon"))))

(let* ((document (eikonal.eikon:eikon-document-load *unload-path*))
       (block (first (include-blocks document))))
  (check "卸载前章已加载"
         (eq (eikonal.eikon:eikon-include-status block) :loaded))
  (let ((index (position block (nodes document) :test #'eq)))
    ;; D3/LR2.5：DOCUMENT-INSERT 的编辑原语只接受根路径（嵌套路径由 surface
    ;; 的路径 caret 处理，document 层明确拒绝）。这里在 include 块之前的根边界
    ;; 插入一段文本，目的只是制造「未保存改动」。
    (eikonal.document:document-insert
     document
     (eikonal.editor.api:make-document-position-path (vector index) 0)
     (list (eikonal.editor.api:make-text-run " edited")))
    (handler-case
        (progn
          (eikonal.document:document-insert
           document
           (eikonal.editor.api:make-document-position-path (vector index 0) 0)
           (list (eikonal.editor.api:make-text-run " nested")))
          (check "嵌套路径编辑被明确拒绝（document 层只支持根路径）" nil))
      (eikonal.document:document-boundary-error ()
        (check "嵌套路径编辑被明确拒绝（document 层只支持根路径）" t))))
  (check "编辑后文档有未保存改动"
         (eikonal.base:tree-document-modified-p document))
  (handler-case
      (progn (eikonal.eikon:eikon-unload-include document block)
             (check "有未保存改动时卸载被拒绝" nil))
    (error (condition)
      (check "有未保存改动时卸载被拒绝"
             (search "未保存" (princ-to-string condition))
             (princ-to-string condition))))
  (check "拒绝后章仍是 loaded"
         (eq (eikonal.eikon:eikon-include-status
              (first (include-blocks document)))
             :loaded))
  ;; 重新打开一份干净的父页（丢弃刚才的测试编辑），验证「无改动时可卸载」。
  (let* ((fresh (eikonal.eikon:eikon-document-load *unload-path*))
         (fresh-block (first (include-blocks fresh))))
    (eikonal.eikon:eikon-unload-include fresh fresh-block)
    (check "无改动时卸载退回 :unloaded"
           (eq (eikonal.eikon:eikon-include-status
                (first (include-blocks fresh)))
               :unloaded)))
  (check "父页仍保留 include 声明"
         (search "u1.eikon" (read-file *unload-path*)))
  (let ((reloaded (eikonal.eikon:eikon-document-load *unload-path*)))
    (check "重开后章重新加载"
           (eq (eikonal.eikon:eikon-include-status
                (first (include-blocks reloaded)))
               :loaded))))

;;; ---------------------------------------------------------------------------
;;; 8. 全部卸载
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.eikon:eikon-document-load *unload-path*))
       (count (eikonal.eikon:eikon-unload-all-includes document)))
  (check "全部卸载返回已卸载章数" (= 2 count) (format nil "~d" count))
  (check "全部卸载后没有 loaded 章"
         (every (lambda (block)
                  (eq (eikonal.eikon:eikon-include-status block) :unloaded))
                (include-blocks document)))
  (let ((reloaded (eikonal.eikon:eikon-document-load *unload-path*)))
    (check "重开后所有章恢复 loaded"
           (every (lambda (block)
                    (eq (eikonal.eikon:eikon-include-status block) :loaded))
                  (include-blocks reloaded)))))

(unless (report-audit :label "include 检查")
  (uiop:quit 1))
