;;; document 写路径旁路审计（LM1-C）：每条保留的旁路都有断言。
;;;
;;;   sbcl --non-interactive --load check-document-bypass.lisp
;;;
;;; `check-document-write-paths` 是静态扫描（raw 写白名单）；这里补运行时行为：
;;;   1. **跨文档写**（命令事务开在 A、命令改 B）是永久边界：改正文、不记撤销；
;;;   2. 没有事务的写由 adapter 自己开事务，仍留一条撤销条目（直接编辑的兜底）；
;;;   3. 软换行仍是 Cluffer 行粒度（一源码行 = 一个节点），这是永久边界；
;;;   4. 公式 K1d：核心命令层不挂 `document-object-edit`；K1c-2b 第 2 步按
;;;      formula-nodes.md §3.9–3.11 收口（子式盒/命中已落地，断行另立）；
;;;   5. 派生旁路显式关撤销（chat transcript），文档裁决与审计同步。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *root* (truename (merge-pathnames "../.." *load-truename*)))

(defun file-contains-p (path needle)
  (with-open-file (stream path :external-format :utf-8)
    (loop for line = (read-line stream nil nil)
          while line
          thereis (search needle line))))

(defun undo-count (buffer)
  (if (typep buffer 'eikonal.document:document)
      (length (eikonal.document::%simple-undo-stack buffer))
      (length (eikonal.base::buffer-document-undo-stack buffer))))

;;; 1. 跨文档写：命令边界只包当前缓冲区。另一个文档的事务开着时，
;;;    `document-insert` 走「派生写」分支——改正文、不记撤销。改掉它需要多文档
;;;    事务，不在本轮范围；这里把它钉住，静默改变会红。
(let ((a (eikonal.base:make-text-buffer-from-string ""))
      (b (eikonal.base:make-text-buffer-from-string "")))
  (check "跨文档写在 document 事务里被拒绝"
         (handler-case
             (progn
               (eikonal.document:with-document-transaction (a)
                 (eikonal.document:document-insert
                  b (eikonal.document:document-end-position b)
                  (list (eikonal.document:make-text-run "x"))))
               nil)
           (eikonal.document:document-transaction-error () t))
         "")
  (check "被拒绝的跨文档写没有改 b"
         (and (string= (eikonal.base:buffer-text b) "")
              (zerop (eikonal.document:document-revision b)))
         (format nil "~s / revision ~a"
                 (eikonal.base:buffer-text b)
                 (eikonal.document:document-revision b)))
  (check "跨文档写不影响事务所属文档的 revision"
         (zerop (eikonal.document:document-revision a))))

;;; 2. 直接编辑（不在命令里）的兜底：adapter 自己开一个事务。
(let ((b (eikonal.base:make-text-buffer-from-string "")))
  (eikonal.document:document-insert
   b (eikonal.document:document-end-position b)
   (list (eikonal.document:make-text-run "y")))
  (check "没有事务的写自己开事务并留下一条撤销条目"
         (= 1 (undo-count b))
         (format nil "撤销条目 ~a" (undo-count b))))

;;; 3. 软换行：document 仍是 Cluffer 行粒度（一源码行 = 一个节点）。
;;;    document-contract.md §6 把它写成永久边界；依赖行粒度的命令（C-a/C-e/↑/↓/
;;;    isearch）不许把它当 document 不变量。
(let ((document (eikonal.document:make-text-document
                 (make-string 400 :initial-element #\a))))
  (check "软换行边界：400 字符的一行仍是一个节点"
         (= 1 (eikonal.document:document-node-count document))
         (format nil "~d" (eikonal.document:document-node-count document))))

;;; 4. 公式 K1d：核心命令层不再挂 object-edit 闭包（document/adapter 之外）。
(let* ((files (directory (merge-pathnames "code/gui/**/*.lisp" *root*)))
       (offenders
         (remove-if-not
          (lambda (path)
            (with-open-file (stream path :external-format :utf-8)
              (loop for line = (read-line stream nil nil)
                    while line
                    thereis (search "note-document-object-edit" line))))
          files)))
  (check "核心命令层不挂 document-object-edit（K1d）"
         (null offenders)
         (format nil "~{~a~^, ~}" (mapcar #'file-namestring offenders))))

;;; 5. 派生旁路显式关撤销：chat transcript 重建。
(check "chat transcript 重建显式关撤销"
       (file-contains-p (merge-pathnames
                         "code/gui/clim-esa/chat/chat-commands.lisp" *root*)
                        "with-undo-suppressed"))

;;; 6. 文档裁决必须和审计同步（防止文档又写成「待定」）。
(let ((contract (merge-pathnames "documentation/document-contract.md" *root*))
      (formula (merge-pathnames "documentation/formula-nodes.md" *root*)))
  (check "document-contract 把软换行写成永久边界"
         (file-contains-p contract "永久边界"))
  (check "document-contract 指向本审计"
         (file-contains-p contract "check-document-bypass"))
  (check "formula-nodes 写明 K1d 已落地"
         (file-contains-p formula "K1d"))
  (check "formula-nodes 写明 K1c-2b 第 2 步的结论"
         (and (file-contains-p formula "K1c-2b 第 2 步")
              (or (file-contains-p formula "已落地")
                  (file-contains-p formula "收口")))))

(unless (report-audit :label "document 旁路检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ DOCUMENT-BYPASS-OK~%")
(finish-output)
