;;; 审计：UD1 统一 document —— `.md` 与 `.eikon` 是不是同一套模型（Stage 0 骨架）。
;;;
;;; UD1 Stage 2 的验收审计（§4.1 项 0.4 的骨架，2026-11-05 起全绿并接进门禁）。它回答：
;;;   1. 两种格式解析出来的东西是不是同一套 `eikonal.document` 协议（现在是）；
;;;   2. Markdown 有没有第二份内容存储（`blocks` + `source`）—— 目标态没有；
;;;   3. 表格/围栏/标题是不是 `:block` 节点 —— 目标态是；
;;;   4. 位置能不能走路径进块 —— 目标态能（Stage 1.3 已补 `document-node-at-path`，
;;;      现在这一组是绿的；块内位置本身要等 Stage 3/4 有块盒才用得上）；
;;;   5. 未编辑文档 parse→serialize 是否逐字节相同（G1）—— 尾换行/CRLF/BOM 曾经被
;;;      吃掉；2026-11-05 起未编辑文档直接返回源码，这一组转绿。
;;;
;;; Stage 2.4 之后默认 `:MARKDOWN` codec 就返回这棵树：第 2 组（无第二份内容）、
;;; 第 3 组（块节点）、第 5 组（G1 往返）都应该是绿的；1、4、6 组验证同一套协议、
;;; 路径位置与 fixture 清单。已接进 `check-all.sh --full`（会加载 markdown + eikon）。
;;;
;;;   sbcl --non-interactive --load check-document-unification.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defparameter *fixtures*
  '(("标题" . "# 标题")
    ("表格" . "| a | b |
| --- | --- |
| 1 | 2 |")
    ("围栏" . "```
(foo)
```")
    ("引用" . "> 引用一行")
    ("嵌套列表" . "- 一
  - 二"))
  "UD1 §4.1 项 0.5 的 fixture 清单（先内联；外部化后放 dev/fixtures/markdown/）。")

(defun parse-md (text)
  (eikonal.document:document-parse text :markdown))

(defun md-nodes (text)
  (let ((document (parse-md text)))
    (loop for index below (eikonal.document:document-node-count document)
          collect (eikonal.document:document-node-at document index))))

(defun block-node-of-kind-p (node kind)
  "NODE 是 :BLOCK 且块 kind 是 KIND。"
  (and node
       (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) kind)))

(defun any-block-p (text)
  (loop for node in (md-nodes text)
        thereis (eq (eikonal.document:node-kind node) :block)))

;;; ---------------------------------------------------------------------------
;;; 1. 同一套协议（现在应该绿）
;;; ---------------------------------------------------------------------------

(let* ((md (parse-md "# 标题"))
       (nodes (vector (eikonal.document:make-block
                       :table-cell
                       (list (eikonal.document:make-text-run "cell")))))
       (eikon (eikonal.eikon:make-eikon-document :nodes nodes)))
  (check "Markdown 解析结果是 eikonal.document:document"
         (typep md 'eikonal.document:document))
  (check ".eikon 树文档也是 eikonal.document:document"
         (typep eikon 'eikonal.document:document))
  (check "两者都回答 document-node-count"
         (and (eikonal.document:document-node-count md)
              (eikonal.document:document-node-count eikon)))
  (check "两者都回答 document-plain-text"
         (and (stringp (eikonal.document:document-plain-text md))
              (stringp (eikonal.document:document-plain-text eikon)))))

;; Markdown 往返：未编辑时逐字节相同（I3 / G1 的前半）。
(dolist (fixture *fixtures*)
  ;; 文件都以换行结尾：用真实形状比，才能暴露「序列化吃掉尾换行/CRLF/BOM」这类漂移。
  (let* ((text (concatenate 'string (cdr fixture) (string #\Newline)))
         (again (eikonal.document:document-serialize (parse-md text) :markdown)))
    (check (format nil "Markdown 往返逐字节相同（含尾换行）：~a" (car fixture))
           (string= text again)
           (format nil "~d → ~d 字节" (length text) (length again)))))

;;; ---------------------------------------------------------------------------
;;; 2. 无第二份内容存储（目标态：红）
;;; ---------------------------------------------------------------------------

(let ((accessor (find-symbol "MARKDOWN-DOCUMENT-BLOCKS" "EIKONAL.MARKDOWN")))
  (check "markdown-document 不再持有 blocks 第二份内容"
         (not (and accessor (fboundp accessor)))
         "还有 MARKDOWN-DOCUMENT-BLOCKS 访问器：blocks 仍是内容真相之一"))
(let ((accessor (find-symbol "MARKDOWN-DOCUMENT-SOURCE" "EIKONAL.MARKDOWN")))
  (check "markdown-document 不再整段保存 source"
         (not (and accessor (fboundp accessor)))
         "还有 MARKDOWN-DOCUMENT-SOURCE：源码是 codec 的 raw span，不是文档字段"))

;;; ---------------------------------------------------------------------------
;;; 3. 块是一等节点（目标态：红）
;;; ---------------------------------------------------------------------------

(dolist (case '(("表格" . "| a | b |
| --- | --- |
| 1 | 2 |")
                ("围栏" . "```
(foo)
```")
                ("引用" . "> 引用一行")
                ("标题" . "# 标题")))
  (let ((text (cdr case)))
    (check (format nil "~a 解析成 :block 节点" (car case))
           (any-block-p text)
           "现在还是摊平的 text-run/line-break")))

;; 块内还有子节点（表格 cell 也必须是块，不是补空格的字符串）。
(let* ((text "| a | b |
| --- | --- |
| 1 | 2 |")
       (table (find-if (lambda (node)
                         (block-node-of-kind-p node :table))
                       (md-nodes text))))
  (check "表格块有 children" (and table
                                  (plusp (length (eikonal.document:node-children table))))
         "没有 :table 块节点")
  (when table
    (let ((row (find-if (lambda (node)
                          (block-node-of-kind-p node :table-row))
                        (eikonal.document:node-children table))))
      (check "表格行是 :table-row 块" (not (null row)))
      (check "表格单元格是 :table-cell 块"
             (and row
                  (find-if (lambda (node)
                             (block-node-of-kind-p node :table-cell))
                           (eikonal.document:node-children row)))))))

;;; ---------------------------------------------------------------------------
;;; 4. 位置走路径进块（目标态：红）
;;; ---------------------------------------------------------------------------

(dolist (name '("DOCUMENT-POSITION-PATH" "DOCUMENT-POSITION-FROM-PATH"
                "DOCUMENT-NODE-AT-PATH"))
  (let ((symbol (find-symbol name "EIKONAL.DOCUMENT")))
    (check (format nil "路径位置 API 存在：~a" name)
           (and symbol (fboundp symbol))
           "还没有：position 只有 (index, offset)，进不了块")))

;; 合成三层块：位置必须能指到 cell 里的字符（Stage 1 的出口）。
(let* ((leaf (eikonal.document:make-text-run "x"))
       (cell (eikonal.document:make-block :table-cell (list leaf)))
       (row (eikonal.document:make-block :table-row (list cell)))
       (table (eikonal.document:make-block :table (list row)))
       (document (eikonal.eikon:make-eikon-document :nodes (vector table)))
       (path-function (find-symbol "DOCUMENT-POSITION-FROM-PATH"
                                   "EIKONAL.DOCUMENT")))
  (check "合成三层块能被 document 持有"
         (eql 1 (eikonal.document:document-node-count document)))
  (check "合成三层块的位置能用路径写出来"
         (and path-function (fboundp path-function)
              (ignore-errors
                (funcall path-function document (vector 0 0 0 0))))
         "没有 DOCUMENT-POSITION-FROM-PATH"))

;;; ---------------------------------------------------------------------------
;;; 5. .eikon 页面往返保留块结构（现在应该绿）
;;; ---------------------------------------------------------------------------

(let* ((leaf (eikonal.document:make-text-run "cell"))
       (cell (eikonal.document:make-block :table-cell (list leaf)))
       (document (eikonal.eikon:make-eikon-document :nodes (vector cell)))
       ;; `eikon-document-form` 给的是可运行的页面形式；eval 出来才是页面对象。
       (page (eval (eikonal.eikon::eikon-document-form document)))
       (again (eikonal.eikon:eikon-document-from-page page))
       (node (eikonal.document:document-node-at again 0)))
  (check ".eikon 页面往返保留 :table-cell 块"
         (block-node-of-kind-p node :table-cell))
  (check ".eikon 页面往返保留块内文本"
         (and node
              (equal (eikonal.document:document-plain-text again) "cell"))))

;;; ---------------------------------------------------------------------------
;;; 6. fixture 清单（Stage 0.5）：生成过就逐字节往返；没生成就跳过
;;; ---------------------------------------------------------------------------

(let* ((dev-dir (uiop:pathname-parent-directory-pathname
                 (uiop:pathname-directory-pathname *load-truename*)))
       (dir (merge-pathnames "fixtures/markdown/" dev-dir)))
  (if (not (uiop:directory-exists-p dir))
      (format t "~&@@@ 跳过 Markdown fixtures：~a 不存在（跑 dev/tools/make-markdown-fixtures.lisp）~%"
              dir)
      (let ((manifest-path (merge-pathnames "manifest.sexp" dir)))
        (check "fixture 清单存在" (not (null (probe-file manifest-path)))
               (format nil "~a" manifest-path))
        (when (probe-file manifest-path)
          (let ((manifest
                  (with-open-file (in manifest-path :external-format :utf-8)
                    (let ((*read-eval* nil) (*package* (find-package '#:cl-user)))
                      (read in)))))
            (check "fixture 清单版本是 1" (eql 1 (getf manifest :format)))
            (check "fixture 清单数量与文件一致"
                   (eql (getf manifest :count) (length (getf manifest :files))))
            (dolist (entry (getf manifest :files))
              (let* ((name (getf entry :name))
                     (path (merge-pathnames name dir)))
                (if (not (probe-file path))
                    (check (format nil "fixture 存在：~a" name) nil)
                    (let* ((text (uiop:read-file-string path :external-format :utf-8))
                           (again (eikonal.document:document-serialize
                                   (parse-md text) :markdown)))
                      (check (format nil "fixture 逐字节往返：~a" name)
                             (string= text again)
                             (format nil "~d 字节 → ~d 字节"
                                     (length text) (length again))))))))))))

(let ((ok (report-audit :label "统一 document 检查")))
  (format t "~&@@@ ===== UD1 统一 document：~d 项，失败 ~d =====~%"
          *checks* *failures*)
  (finish-output)
  (uiop:quit (if ok 0 1)))
