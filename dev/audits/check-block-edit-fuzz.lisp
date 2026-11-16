;;; 审计：树文档编辑的随机化回归（UD1 Stage 4.5）。
;;;
;;; 对若干 Markdown 文档做随机编辑（行内插入/删除/替换、拆行），然后：
;;;   1. 序列化再重解析，纯文本必须和编辑后的文档一致（保存不丢/不窜内容）；
;;;   2. 撤销后序列化必须**逐字节**回原文（节点重写不残留）；
;;;   3. 重做后序列化必须回到编辑后的字节。
;;;
;;;   sbcl --non-interactive --load check-block-edit-fuzz.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *seed* 20261105
  "审计自己的随机种子。用 DEFPARAMETER 而不是 DEFVAR：分组审计共享一个镜像，
CHECK-DOCUMENT-PROPERTIES 也会定义 *SEED*；DEFVAR 在它之后不会重置，随机序列
就跟着前一个审计走（2026-11-16 全量门禁在 document-core 组里因此红过一次）。")

(defun next-random (limit)
  (setf *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648))
  (mod (floor *seed* 65536) limit))

(defparameter *documents*
  (list (format nil "# Title~%~%plain paragraph with **bold** text~%")
        (format nil "> quoted line~%~%~%- item one~%- item two~%")
        (format nil "```lisp~%(alpha)~%(beta)~%```~%~%after code~%")
        (format nil "| a | bb |~%|---|---|~%| c | d |~%~%tail~%")
        (format nil "para one~%para two~%```~%(x)~%```~%last~%")
        ;; CRLF：重写/追加都不能把换行风格改掉。
        (format nil "a~C~Cb~C~C~C~Cc~C~C" #\Return #\Newline #\Return #\Newline
                #\Return #\Newline #\Return #\Newline)))

(defun parse-tree (text)
  (eikonal.document:document-parse text :markdown))

(defun serialize (document)
  (eikonal.document:document-serialize document :markdown))

(defun make-session (document)
  (eikonal.base:make-document-session
   document :mode (eikonal.api:find-mode "markdown-mode") :backend :tree))

(defun collect-runs (document)
  "所有文字 run 的路径（含顶层与块内），给随机编辑挑位置。"
  (let ((paths '()))
    (labels ((walk (node path)
               (if (eq (eikonal.document:node-kind node) :text)
                   (when (plusp (length (eikonal.document:node-text node)))
                     (push path paths))
                   (loop for child in (eikonal.document:node-children node)
                         for index from 0
                         do (walk child (concatenate 'vector path (vector index)))))))
      (loop for node in (eikonal.document:document-nodes document)
            for index from 0
            do (walk node (vector index))))
    paths))

(defun my-range (path start end)
  (eikonal.document:make-document-range
   (eikonal.document:make-document-position-path path start)
   (eikonal.document:make-document-position-path path end)))

(defun run-length (document path)
  (length (eikonal.document:node-text
           (eikonal.document:document-node-at-path document path))))

(defun table-block-indices (document)
  (let ((indices '()))
    (loop for node in (eikonal.document:document-nodes document)
          for index from 0
          when (and (eq (eikonal.document:node-kind node) :block)
                    (eq (eikonal.document:node-block-kind node) :table))
            do (push index indices))
    (nreverse indices)))

(defun table-rows-of (document table-index)
  (let ((table (nth table-index (eikonal.document:document-nodes document))))
    (remove-if-not (lambda (child)
                     (and (eq (eikonal.document:node-kind child) :block)
                          (eq (eikonal.document:node-block-kind child) :table-row)))
                   (eikonal.document:node-children table))))

(defun table-row-cells-of (row)
  (remove-if-not (lambda (child)
                   (and (eq (eikonal.document:node-kind child) :block)
                        (eq (eikonal.document:node-block-kind child) :table-cell)))
                 (eikonal.document:node-children row)))

(defun random-table-edit (session document)
  "随机的表格结构编辑（插删行/列、对齐）；成功时回答 T。"
  (let ((tables (table-block-indices document)))
    (when tables
      (let* ((table-index (nth (next-random (length tables)) tables))
             (rows (table-rows-of document table-index))
             (row-count (length rows))
             (column-count (if rows (length (table-row-cells-of (first rows))) 0))
             (operation (next-random 5)))
        (when (and (plusp row-count) (plusp column-count))
          (eikonal.document:with-document-transaction (document)
            ;; 结构命令也要记在这个 session 名下，SESSION-UNDO 才撤得动。
            (let ((transaction (eikonal.document:current-document-transaction document)))
              (when (and transaction
                         (null (eikonal.document:document-transaction-owner transaction)))
                (setf (eikonal.document:document-transaction-owner transaction)
                      session)))
            (ecase operation
              (0 (eikonal.markdown:markdown-tree-insert-table-row
                  document table-index (next-random (1+ row-count))
                  (loop repeat column-count collect "z")))
              (1 (when (> row-count 1)
                   (eikonal.markdown:markdown-tree-delete-table-row
                    document table-index
                    (1+ (next-random (1- row-count))))))
              (2 (eikonal.markdown:markdown-tree-insert-table-column
                  document table-index (next-random (1+ column-count))
                  (loop repeat row-count collect "c")))
              (3 (when (> column-count 1)
                   (eikonal.markdown:markdown-tree-delete-table-column
                    document table-index (next-random column-count))))
              (4 (eikonal.markdown:markdown-tree-set-table-align
                  document table-index (next-random column-count)
                  (nth (next-random 3) '(:left :center :right)))))
            t))))))

(defun random-edit (session document paths)
  "一次随机编辑；回答是否真的改了。"
  (let* ((path (nth (next-random (length paths)) paths))
         (length (run-length document path))
         (operation (next-random 6))
         (start (next-random (1+ length)))
         (block (and (> (length path) 1)
                     (eikonal.document:document-node-at document (aref path 0)))))
    (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
          (eikonal.document:make-document-position-path path start))
    (cond
      ((= operation 0)
       (eikonal.base:session-edit
        session :insert-text :range (my-range path start start) :nodes "Q")
       t)
      ((= operation 1)
       (when (< start length)
         (eikonal.base:session-edit
          session :delete-text :range (my-range path start (1+ start)))
         t))
      ((= operation 2)
       (when (< start length)
         (eikonal.base:session-edit
          session :replace-text :range (my-range path start (1+ start)) :nodes "R")
         t))
      ;; 拆行只在段落行（顶层）与代码块里做：标题/引用/列表的拆行语义还没接。
      ;; 跨行删除：从两个顶层 run 各挑一个位置删中间内容（软换行/整块删除）。
      ((= operation 4)
       (let ((other (nth (next-random (length paths)) paths)))
         (when (and (= (length path) 1) (= (length other) 1) (not (equalp path other)))
           (let* ((other-length (run-length document other))
                  (other-start (next-random (1+ other-length)))
                  (a (min start length))
                  (b (min other-start other-length))
                  (p1 (eikonal.document:make-document-position-path path a))
                  (p2 (eikonal.document:make-document-position-path other b)))
             (unless (eikonal.document:position< p1 p2)
               (rotatef p1 p2))
             (unless (equalp p1 p2)
               (eikonal.base:session-edit
                session :delete-text
                :range (eikonal.document:make-document-range p1 p2))
               t)))))
      ;; 表格结构：插删行/列、改对齐（自带事务，撤销要能撤回）。
      ((= operation 5) (random-table-edit session document))
      ((= operation 3)
       (when (or (= (length path) 1)
                 (and block (eq (eikonal.document:node-block-kind block) :code)))
         (eikonal.base:session-edit
          session :insert-text :range (my-range path start start)
          :nodes (list (eikonal.document:make-line-break)))
         t)))))

(format t "~&caps=~s~%" (eikonal.base:mode-document-capabilities
                          (eikonal.api:find-mode "markdown-mode")))
(let ((iterations 0))
  (dolist (source *documents*)
    (dotimes (attempt 6)
      (let* ((document (parse-tree source))
             (session (make-session document))
             (edited nil))
        (dotimes (step 3)
          (let ((paths (collect-runs document)))
            (when paths
              (setf edited (or (random-edit session document paths) edited)))))
        (when edited
          (incf iterations)
          (let* ((after (serialize document))
                 (reparsed (parse-tree after)))
            (check "随机编辑：重解析后纯文本一致"
                   (string= (eikonal.document:document-plain-text document)
                            (eikonal.document:document-plain-text reparsed))
                   (format nil "~s vs ~s"
                           (eikonal.document:document-plain-text document)
                           (eikonal.document:document-plain-text reparsed)))
            ;; 每一步编辑一个事务：撤到不能撤为止，再逐字节比原文。
            (loop repeat 10 while (eikonal.base:session-undo session))
            (check "随机编辑：撤销全部后逐字节回原文"
                   (string= source (serialize document))
                   (format nil "~s vs ~s" source (serialize document)))
            (loop repeat 10 while (eikonal.base:session-redo session))
            (check "随机编辑：重做全部回到编辑后的字节"
                   (string= after (serialize document))
                   (format nil "~s vs ~s" after (serialize document))))))))
  (check "随机编辑至少跑到若干轮" (>= iterations 20)
         (format nil "轮数 ~d" iterations)))

(unless (report-audit :label "树文档编辑随机回归") (uiop:quit 1))
(format t "@@@ BLOCK-EDIT-FUZZ-OK~%")
(finish-output)
