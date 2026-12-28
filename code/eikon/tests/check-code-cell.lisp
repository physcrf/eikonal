;;; NB1.1: executable code cells -- model, page normalization/roundtrip,
;;; nested editing, copy/paste identity and Markdown boundary.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.markdown")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))
(load (merge-pathnames "page-test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-code-cell/"
                                     (uiop:temporary-directory)))
; swallow-ok: test setup cleanup of its own temp dir
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defparameter *flag* nil)

(defun make-code-cell-document (source &key (id "c-1") timeout)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.code-cell:make-code-cell-block
                 source :language "lisp" :session "default"
                 :id id :timeout timeout))))

(defun make-session (document &optional (mode 'eikonal.eikon:eikon-mode))
  (eikonal.base:make-document-session
   document :backend :tree
   :mode (eikonal.base:find-mode mode)))

(defun code-source-text-runs (document)
  (remove-if-not
   (lambda (node) (eq (eikonal.document:node-kind node) :text))
   (eikonal.document:node-children
    (eikonal.code-cell:code-cell-source-node
     (eikonal.document:document-node-at document 0)))))

(defun code-source-runs-code-p (document)
  (every (lambda (node)
           (let ((attributes (eikonal.document:node-attributes node)))
             (and (eq t (getf attributes :code))
                  (eq t (getf attributes :code-block)))))
         (code-source-text-runs document)))

;;; 1. Constructor and source metadata.

(let ((cell (eikonal.code-cell:make-code-cell-block
             "a\nb" :language "lisp" :session "main"
             :id "c-1" :timeout 7)))
  (check "代码格构造器生成 :code-cell"
         (eikonal.code-cell:code-cell-node-p cell))
  (check "源码是第一个 :code 子块"
         (eikonal.code-cell:code-block-node-p
          (first (eikonal.document:node-children cell))))
  (check "源码文本/属性保留"
         (and (equal "a\nb" (eikonal.code-cell:code-cell-source-text cell))
              (equal "main" (eikonal.code-cell:code-cell-session cell))
              (equal 7 (eikonal.code-cell:code-cell-timeout cell))))
  (let ((source (eikonal.code-cell:code-cell-source-node cell)))
    (check "源码 run 带代码属性"
           (let ((attrs (eikonal.document:node-attributes
                         (first (eikonal.document:node-children source)))))
             (and (eq t (getf attrs :code))
                  (eq t (getf attrs :code-block)))))))

;;; 2. .eikon page normalization, missing id and roundtrip.

(let* ((text (format nil
 "(preamble :version 1 :requires ())~%
(document
  (block :code-cell
    (list
      (block :code (list \"(+ 1 2)\") :attributes (:language \"lisp\"))
      (block :code-output (list \"3\") :attributes (:stream :result)))
    :attributes (:session \"main\" :timeout 5)))"))
       (page (load-text text))
       (element (first (eikonal.page:document-elements page)))
       (attributes (getf (rest element) :attributes))
       (written (write-document-text page))
       (reloaded (eikonal.eikon:eikon-document-load
                  (let ((path (merge-pathnames "roundtrip.eikon" *dir*)))
                    (with-open-file (out path :direction :output
                                              :if-exists :supersede
                                              :if-does-not-exist :create
                                              :external-format :utf-8)
                      (write-string written out))
                    path)))
       (cell (eikonal.document:document-node-at reloaded 0)))
  (check "缺 id 的代码格在页面读取时补全"
         (equal "code-cell-1" (getf attributes :id)))
  (check "页面读取不是占位"
         (not (typep element 'eikonal.document:placeholder-object)))
  (let* ((source-element (first (getf (rest element) :children)))
         (source-child (first (getf (rest source-element) :children))))
    (check "页面字符串源码变成带 :code 属性的 text-run"
           (and (typep source-child 'eikonal.document:text-run)
                (eq t (getf (eikonal.document:node-attributes source-child)
                            :code))
                (eq t (getf (eikonal.document:node-attributes source-child)
                            :code-block)))))
  (check "写盘保留 :code-cell/:code-output 与属性"
         (and (search ":code-cell" written)
              (search ":code-output" written)
              (search ":id \"code-cell-1\"" written)
              (search ":timeout 5" written)))
  (check "纯代码格页面不新增 provider requires"
         (search ":requires ()" written))
  (check "读回保留源码、输出和 stream"
         (and (equal "(+ 1 2)" (eikonal.code-cell:code-cell-source-text cell))
              (let ((outputs (eikonal.code-cell:code-cell-output-nodes cell)))
                (and (= 1 (length outputs))
                     (equal "3" (eikonal.document:node-plain-text
                                 (first outputs)))
                     (eq :result
                         (getf (eikonal.document:node-attributes
                                (first outputs)) :stream)))))))

;;; 3. Invalid page structures become placeholders/read-only, never repaired.

(dolist (case (list
               (list "非法第一个子块"
                     "(preamble :version 1 :requires ())~%(document (block :code-cell (list \"oops\") :attributes (:id \"c-1\")))")
               (list "重复 id"
                     "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"x\"))) :attributes (:id \"a\")) (block :code-cell (list (block :code (list \"y\"))) :attributes (:id \"a\")))")
               (list "非顶层代码格"
                     "(preamble :version 1 :requires ())~%(document (block :quote (list (block :code-cell (list (block :code (list \"x\"))) :attributes (:id \"c-1\")))))")
               (list "非法输出 stream"
                     "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"x\")) (block :code-output (list \"o\") :attributes (:stream :bogus))) :attributes (:id \"c-1\")))")))
  (let* ((text (format nil "~a~%" (format nil (second case))))
         (page (load-text text))
         (elements (eikonal.page:document-elements page)))
    (check (format nil "~a：页面只读" (first case))
           (eikonal.page:document-read-only-p page))
    (check (format nil "~a：顶层是源码占位" (first case))
           (and (= 1 (length elements))
                (typep (first elements)
                       'eikonal.document:placeholder-object)))))

;;; 4. Loading a page never runs its code.

(let ((page (load-text
             (format nil "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"(progn (setf cl-user::*flag* t) (error \\\"should not run\\\"))\"))) :attributes (:id \"c-1\")))~%")))
      )
  (check "载入含 (error …) 的代码格不执行"
         (null *flag*))
  (check "载入不产生输出"
         (null (eikonal.code-cell:code-cell-output-nodes
                (eikonal.document:document-node-at
                 (eikonal.eikon:eikon-document-from-page page)
                 0)))))

;;; 4b. Ordinary .eikon code blocks get the same code run attributes.

(let* ((page (load-text
              (format nil
                      "(preamble :version 1 :requires ())~%(document (block :code (list \"plain\") :attributes (:language \"lisp\")))~%")))
       (document (eikonal.eikon:eikon-document-from-page page))
       (block (eikonal.document:document-node-at document 0)))
  (check "普通 .eikon :code 块也带 :code/:code-block 属性"
         (every (lambda (node)
                  (and (eq (eikonal.document:node-kind node) :text)
                       (eq t (getf (eikonal.document:node-attributes node)
                                   :code))
                       (eq t (getf (eikonal.document:node-attributes node)
                                   :code-block))))
                (eikonal.document:node-children block))))

;;; 5. Node-level shape and id checks, including failed edits rolling back.

(check "重复 id 的节点构造被拒绝"
       (handler-case
           (progn
             (eikonal.document:make-simple-document
              :nodes (list (eikonal.code-cell:make-code-cell-block
                            "1" :language "lisp" :session "default" :id "dup")
                           (eikonal.code-cell:make-code-cell-block
                            "2" :language "lisp" :session "default" :id "dup")))
             nil)
         (error () t)))

(check "首子块不是 :code 的节点构造被拒绝"
       (handler-case
           (progn
             (eikonal.document:make-simple-document
              :nodes (list (eikonal.document:make-block
                            :code-cell
                            (list (eikonal.document:make-text-run "bad"))
                            :attributes '(:id "c-1" :session "default"))))
             nil)
         (error () t)))

(check "非法输出 stream 的节点构造被拒绝"
       (handler-case
           (progn
             (eikonal.document:make-simple-document
              :nodes
              (list
               (eikonal.document:make-block
                :code-cell
                (list
                 (eikonal.document:make-block
                  :code (list (eikonal.document:make-text-run "x"))
                  :attributes '(:language "lisp"))
                 (eikonal.document:make-block
                  :code-output (list (eikonal.document:make-text-run "o"))
                  :attributes '(:stream :bogus)))
                :attributes '(:id "c-1" :session "default"))))
             nil)
         (error () t)))

(let* ((document (make-code-cell-document ""))
       (session (make-session document))
       (before (eikonal.document:document-shape document)))
  (check "代码格子块边界写文字被拒绝"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position-path #(0 0) 0)
                        (eikonal.document:make-document-position-path #(0 0) 0))
                :nodes (list (eikonal.document:make-text-run "x")))
               nil)
           (error () t)))
  (check "被拒绝的编辑不留下半截结构"
         (equal before (eikonal.document:document-shape document))))

;;; 5b. Source runs retain code attributes across insertion paths.

(let* ((document (make-code-cell-document ""))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position-path #(0 0 0) 0)
           (eikonal.document:make-document-position-path #(0 0 0) 0))
   :nodes "x")
  (check "空代码格首次键入保留代码属性"
         (code-source-runs-code-p document)))

(let* ((document (make-code-cell-document "a"))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position-path #(0 0 0) 1)
           (eikonal.document:make-document-position-path #(0 0 0) 1))
   :nodes (list (eikonal.document:make-line-break)))
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position-path #(0 0 2) 0)
           (eikonal.document:make-document-position-path #(0 0 2) 0))
   :nodes "b")
  (let ((code-p (code-source-runs-code-p document))
        (text (eikonal.code-cell:code-cell-source-text
               (eikonal.document:document-node-at document 0))))
    (check "Enter 后新行键入保留代码属性"
           (and code-p (equal (format nil "a~%b") text))
           (format nil "code-p=~s text=~s" code-p text))))

(let* ((document (make-code-cell-document "a"))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position-path #(0 0 0) 0)
           (eikonal.document:make-document-position-path #(0 0 0) 0))
   :nodes (format nil "x~%y"))
  (check "带换行粘贴保留新 run 的代码属性"
         (code-source-runs-code-p document)))

;;; 6. Nested code-block editing (Enter/join lines), not just single-line typing.

(let* ((document (make-code-cell-document "a
b"))
       (session (make-session document)))
  (check "嵌套源码块跨行删除合并行"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :delete-text
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position-path #(0 0 0) 1)
                        (eikonal.document:make-document-position-path #(0 0 2) 0))
                :nodes nil)
               (equal "ab"
                      (eikonal.code-cell:code-cell-source-text
                       (eikonal.document:document-node-at document 0))))
           (error () nil)))
  (check "跨行合并后源码仍带代码属性"
         (code-source-runs-code-p document))
  (check "嵌套源码块 Enter 插入换行"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position-path #(0 0 0) 1)
                        (eikonal.document:make-document-position-path #(0 0 0) 1))
                :nodes (list (eikonal.document:make-line-break)))
               (find :line-break
                     (eikonal.document:node-children
                      (eikonal.code-cell:code-cell-source-node
                       (eikonal.document:document-node-at document 0)))
                     :key #'eikonal.document:node-kind))
           (error () nil))))

;;; 7. Word-boundary kind follows the nested source.

(let ((document (make-code-cell-document "abc")))
  (check "代码格源码按 :code 算词边界"
         (eq :code
             (eikonal.editor.base::document-word-boundary-kind-at
              document
              (eikonal.document:make-document-position-path #(0 0 0) 1)))))

;;; 8. Paste re-id, duplicate rejection and Markdown capability rejection.

(let* ((document (eikonal.document:make-simple-document :nodes nil))
       (session (make-session document))
       (cell (eikonal.code-cell:make-code-cell-block
              "(+ 1 2)" :language "lisp" :session "default" :id "c-1"))
       (position (eikonal.document:make-document-position 0 0)))
  (eikonal.base:session-edit
   session :insert-nodes
   :range (eikonal.document:make-document-range position position)
   :nodes (list cell))
  (check "粘贴代码格得到新 id"
         (not (equal "c-1"
                     (eikonal.code-cell:code-cell-id
                      (eikonal.document:document-node-at document 0)))))
  (check "重复 id 的整块插入被拒绝"
         (handler-case
             (let* ((existing (eikonal.document:document-node-at document 0))
                    (duplicate (eikonal.code-cell:make-code-cell-block
                                "dup" :language "lisp" :session "default"
                                :id (eikonal.code-cell:code-cell-id existing))))
               (eikonal.base:session-edit
                session :insert-block
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position 1 0)
                        (eikonal.document:make-document-position 1 0))
                :nodes (list duplicate))
               nil)
           (error () t)))
  (check "重复插入失败后节点数不变"
         (= 1 (eikonal.document:document-node-count document))))

(let* ((document (eikonal.document:make-simple-document :nodes nil))
       (session (make-session document 'eikonal.markdown::markdown-mode))
       (cell (eikonal.code-cell:make-code-cell-block
              "x" :language "lisp" :session "default" :id "c-1"))
       (position (eikonal.document:make-document-position 0 0)))
  (check "Markdown 模式拒绝粘贴代码格"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :insert-nodes
                :range (eikonal.document:make-document-range position position)
                :nodes (list cell))
               nil)
           (error () t))))

(let ((markdown-doc (eikonal.markdown:make-markdown-tree-document "hello")))
  (eikonal.document:document-insert
   markdown-doc (eikonal.document:make-document-position 0 0)
   (list (eikonal.code-cell:make-code-cell-block
          "x" :language "lisp" :session "default" :id "c-1")))
  (check "含代码格的文档写 Markdown 明确失败"
         (handler-case
             (progn
               (eikonal.document:document-serialize markdown-doc :markdown)
               nil)
           (error () t))))

(let* ((markdown-doc (eikonal.markdown:make-markdown-tree-document
                      (format nil "```lisp~%(+ 1 2)~%```~%")))
       (node (eikonal.document:document-node-at markdown-doc 0)))
  (check "Markdown 围栏仍是普通 :code 块"
         (and (eq :block (eikonal.document:node-kind node))
              (eq :code (eikonal.document:node-block-kind node)))))

; swallow-ok: test teardown cleanup of its own temp dir
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(report-audit :label "检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
