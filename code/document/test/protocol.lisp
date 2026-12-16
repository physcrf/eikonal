;;; document 协议的最小回归集：改纯层时先跑它（`make test-fast`）。
;;;
;;; 这里只放**协议本身**的断言；集成行为（surface/CLIM/modeline）归门禁审计。
;;; 选的都是改 document/transaction 最容易碰坏的不变量：
;;;   * 一行一个 text-run + line-break，位置是 (节点下标, 偏移)；
;;;   * 编辑是一个事务：revision 只在提交时前进，edit-epoch 每次编辑就前进；
;;;   * 撤销/重做恢复正文；with-document-edit 的 document 形式只求值一次；
;;;   * fragment 按 range 切出纯文本。
(in-package #:eikonal.document.tests)
(in-suite :document)

(defun doc (text)
  (make-text-document text))

(defun plain (document)
  (document-plain-text document))

(defun pos (index &optional (offset 0))
  (make-document-position index offset))

(test text-document-shape
  (let ((document (doc (format nil "ab~%cd"))))
    (is (= 3 (document-node-count document)))
    (is (equal (format nil "ab~%cd") (plain document)))
    (is (= 3 (document-position-index (document-end-position document))))))

(test empty-block-and-leaf-paths
  ;; An empty block is still a container: #(0 0) is its end gap.  A text run is
  ;; a leaf, so the same path must be a boundary error.
  (let* ((empty (make-simple-document
                 :nodes (list (make-block :paragraph '()))))
         (position (document-position-from-path empty #(0 0))))
    (is (= 0 (document-position-index position)))
    (is (= 0 (document-position-offset position))))
  (let ((document (make-text-document "abc")))
    (signals document-boundary-error
      (document-position-from-path document #(0 0)))))

(test positions-and-ranges
  (let ((document (doc "abc")))
    (let ((start (pos 0 0))
          (middle (pos 0 1))
          (end (document-end-position document)))
      (is (position< start middle))
      (is (position< middle end))
      (is (= 1 (document-position-offset middle)))
      (is (range-empty-p (make-document-range middle middle)))
      (is (not (range-empty-p (make-document-range start middle)))))))

(test insert-and-delete
  ;; 这里只碰节点边界：追加到 end position，删除按整节点 range。run 内的
  ;; 任意偏移由 DOCUMENT-INSERT/-DELETE 自己拆 run（见 simple-document-edit.lisp）。
  (let ((document (doc "ac")))
    (document-insert document (document-end-position document)
                     (list (make-text-run "b")))
    (is (equal "acb" (plain document)))
    (document-delete document (make-document-range (pos 0 0) (pos 1 0)))
    (is (equal "b" (plain document)))))

(test fragment-plain-text
  ;; fragment 也按节点边界切：取 "ab" 那个 text-run，不含换行。
  (let* ((document (doc (format nil "ab~%cd")))
         (fragment (document-fragment
                    document
                    (make-document-range (pos 0 0) (pos 1 0)))))
    (is (equal "ab" (document-fragment-plain-text fragment)))))

(test transaction-commit-and-undo
  (let ((document (doc "a")))
    (let ((before (document-revision document)))
      (with-document-transaction (document)
        (document-insert document (document-end-position document)
                         (list (make-text-run "b")))
        ;; 事务内：revision 不动，edit-epoch 已经前进（版面缓存靠它）。
        (is (= before (document-revision document)))
        (is (= (1+ before) (document-edit-epoch document))))
      (is (= (1+ before) (document-revision document)))
      (is (equal "ab" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document)))
      (is (document-redo document))
      (is (equal "ab" (plain document))))))

(test nested-paths-for-annotations-and-fragments
  ;; DP1.1：路径可以指到块内；注解与 fragment 接受嵌套端点，insert/delete 仍按
  ;; D3 只做根级。
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :quote
                                  (list (make-text-run "abc"))))))
         (start (make-document-position-path #(0 0) 0))
         (end (make-document-position-path #(0 0) 2))
         (annotation (make-annotation start end (list :test t))))
    ;; 嵌套注解能加、能读回。
    (document-add-annotation document annotation)
    (let ((fragment (document-fragment document (make-document-range start end))))
    (is (equal (list :test t)
               (annotation-attributes (first (document-annotations document)))))
    (is (equalp #(0 0) (document-position-path
                        (annotation-start (first (document-annotations document))))))
      ;; 嵌套 fragment 取到块内文字，注解跟着 fragment 走。
      (is (equal "ab" (document-fragment-plain-text fragment)))
      (is (= 1 (length (document-fragment-annotations fragment))))
      (is (equalp #(0) (document-position-path
                        (annotation-start
                         (first (document-fragment-annotations fragment)))))))
    ;; CM3 T4：insert/delete 现在接受**同一容器**的嵌套范围（跨容器仍是边界错误）。
    (let ((after (document-insert document start (list (make-text-run "x")))))
      (is (equalp #(0 1) (document-position-path after)))
      (is (= 0 (document-position-offset after))))
    (is (equal "xabc" (document-fragment-plain-text
                       (document-fragment
                        document
                        (make-document-range (make-document-position 0 0)
                                             (make-document-position 1 0))))))
    ;; 跨容器仍是边界错误：起点在块内、终点在根级。
    (signals document-boundary-error
      (document-replace document
                        (make-document-range
                         (make-document-position-path #(0 0) 0)
                         (make-document-position 1 0))
                        (list (make-text-run "y"))))))

(test nested-cross-run-annotation-and-fragment
  ;; 一个块里两个相邻 run：注解跨两个 run；fragment 取中间一段时注解被裁剪并
  ;; 重定基到 fragment 自己的坐标。
  (let* ((document (make-simple-document
                    :nodes (list (make-block :quote
                                             (list (make-text-run "ab")
                                                   (make-text-run "cd"))))))
         (start (make-document-position-path #(0 0) 1))
         (end (make-document-position-path #(0 1) 1))
         (annotation (make-annotation start end (list :test :cross))))
    (document-add-annotation document annotation)
    (is (= 1 (length (document-annotations document))))
    (let ((fragment (document-fragment document (make-document-range start end))))
      (is (equal "bc" (document-fragment-plain-text fragment)))
      (is (= 1 (length (document-fragment-annotations fragment))))
      (let ((relative (first (document-fragment-annotations fragment))))
        (is (equalp #(0) (document-position-path (annotation-start relative))))
        (is (equalp #(1) (document-position-path (annotation-end relative))))
        (is (= 0 (document-position-offset (annotation-start relative))))
        (is (= 1 (document-position-offset (annotation-end relative))))))))

(test suspended-transaction-has-empty-context
  ;; TX1.2：挂起 = 空 context。里面深度 0、可以给派生 document 开自己的事务；
  ;; 返回后外层事务仍在、深度不变。
  (let* ((outer (make-simple-document :nodes (list (make-text-run "a"))))
         (derived (make-simple-document :nodes (list (make-text-run "b"))))
         (inner-depth nil))
    (with-document-transaction (outer)
      (is (= 1 (document-transaction-depth)))
      (call-with-document-transaction-suspended
       (lambda ()
         (setf inner-depth (document-transaction-depth))
         (document-insert derived (make-document-position 0 0)
                          (list (make-text-run "x"))))
       derived)
      (is (= 1 (document-transaction-depth)))
      (is (equal "a" (document-plain-text outer))))
    (is (= 0 inner-depth))
    (is (= 0 (document-transaction-depth)))
    (is (equal "xb" (document-plain-text derived)))))

(test strict-cross-thread-edit-signals-thread-ownership
  ;; TX1.3：context 记创建线程；strict 下把同一个 context 带到别的线程编辑，
  ;; 报 THREAD-OWNERSHIP-ERROR（非 strict 只 warn 一次）。
  (let* ((document (make-simple-document :nodes (list (make-text-run "abc"))))
         (caught nil)
         (context nil))
    (let ((*strict-document-transactions* t))
      (with-document-transaction (document)
        (setf context *document-context*)
        (let ((thread (sb-thread:make-thread
                       (lambda ()
                         (let ((*document-context* context))
                           (handler-case
                               (document-insert
                                document (make-document-position 0 0)
                                (list (make-text-run "x")))
                             (thread-ownership-error (condition)
                               (setf caught condition))))))))
          (sb-thread:join-thread thread))))
    (is (typep caught 'thread-ownership-error))
    (is (equal "abc" (document-plain-text document)))))

(defvar *test-fail-commit-p* nil)

(defmethod document-transaction-commit :around
    ((document simple-document) (transaction document-transaction))
  "测试钩子：TX1.4 要在 commit-on-error 路径上让提交自己失败。"
  (declare (ignore document transaction))
  (when *test-fail-commit-p*
    (error "commit boom"))
  (call-next-method))

(test commit-on-error-keeps-both-conditions
  ;; TX1.4：commit-on-error 路径上提交自己失败时，原始错误与提交错误都在
  ;; DOCUMENT-COMMIT-ERROR 里。
  ;;
  ;; 顺序：body 先 signal（cleanup 还没跑），提交错误在 unwind 的 cleanup 里才
  ;; 出现。两条 clause 一起写：`(error …)` 先接住 body 错误并让它继续 unwind，
  ;; 然后 cleanup 里的提交失败命中第一条 clause，两个现场都在。
  (let* ((document (make-simple-document :nodes (list (make-text-run "abc"))))
         (*test-fail-commit-p* t)
         (caught nil))
    (handler-case
        (call-with-document-command-transaction
         document
         (lambda ()
           (document-insert document (make-document-position 0 0)
                            (list (make-text-run "x")))
           (error "body boom"))
         :commit-on-error t)
      (document-commit-error (condition) (setf caught condition))
      (error (condition) (declare (ignore condition)) nil))
    (is (typep caught 'document-commit-error))
    (is (search "body boom"
                (princ-to-string
                 (document-commit-error-original caught))))
    (is (search "commit boom"
                (princ-to-string
                 (document-commit-error-commit-error caught))))))

(test nested-annotation-remap-after-root-edit
  ;; DP1.2：根级插入/删除让嵌套注解随它的顶层块平移，路径其余段不变。
  (let* ((document (make-simple-document
                    :nodes (list (make-text-run "a")
                                 (make-block
                                  :paragraph (list (make-text-run "bc"))))))
         (annotation (make-annotation
                      (make-document-position-path #(1 0) 0)
                      (make-document-position-path #(1 0) 2)
                      (list :test :nested))))
    (document-add-annotation document annotation)
    ;; 在顶层 run "a" 内插入 "X"：run 拆成两个节点，块从下标 1 移到 2。
    (document-insert document (make-document-position 0 1)
                     (list (make-text-run "X")))
    (let ((mapped (first (document-annotations document))))
      (is (equalp #(2 0) (document-position-path (annotation-start mapped))))
      (is (equalp #(2 0) (document-position-path (annotation-end mapped))))
      (is (= 0 (document-position-offset (annotation-start mapped))))
      (is (= 2 (document-position-offset (annotation-end mapped)))))
    ;; 删除插入的节点（下标 1）：块回到下标 1，注解也随之回来。
    (document-delete document (make-document-range (make-document-position 1 0)
                                                   (make-document-position 2 0)))
    (let ((mapped (first (document-annotations document))))
      (is (equalp #(1 0) (document-position-path (annotation-start mapped))))
      (is (= 2 (document-position-offset (annotation-end mapped)))))))

(test block-edit-annotation-mapper-shifts-within-run
  ;; DP1.2：块内 run 编辑的映射规则在 document 里（base 只选块/run）。
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :quote (list (make-text-run "abcd"))))))
         (annotation (make-annotation
                      (make-document-position-path #(0 0) 1)
                      (make-document-position-path #(0 0) 3)
                      (list :test t))))
    (document-add-annotation document annotation)
    ;; "abcd" 的 offset 2 处插入 "XY"：run 变成 "abXYcd"。插入点之前的起点不动，
    ;; 之后的终点后移插入的字符数（与根级插入同一条规则）。
    (document-remap-annotations
     document
     (make-block-edit-annotation-mapper #(0 0) 2 2 4 '((0 . 6))))
    (let ((mapped (first (document-annotations document))))
      (is (= 1 (document-position-offset (annotation-start mapped))))
      (is (= 5 (document-position-offset (annotation-end mapped))))
      (is (equalp #(0 0) (document-position-path (annotation-start mapped)))))
    ;; 再把 "XY" 删掉：run 回到 "abcd"，注解回到 1..3。
    (document-remap-annotations
     document
     (make-block-edit-annotation-mapper #(0 0) 2 4 6 '((0 . 4))))
    (let ((mapped (first (document-annotations document))))
      (is (= 1 (document-position-offset (annotation-start mapped))))
      (is (= 3 (document-position-offset (annotation-end mapped)))))))

(test nested-fragment-concatenate-shifts-annotations
  ;; fragment-concatenate 给后面的 fragment 注解整体后移，嵌套来源也一样。
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :quote (list (make-text-run "ab")
                                               (make-text-run "cd"))))))
         (start (make-document-position-path #(0 0) 0))
         (end (make-document-position-path #(0 1) 2))
         (annotation (make-annotation
                      (make-document-position-path #(0 0) 0)
                      (make-document-position-path #(0 0) 1)
                      (list :test :first)))
         (document (progn (document-add-annotation document annotation) document))
         (first-fragment (document-fragment
                          document (make-document-range
                                    (make-document-position 0 0)
                                    (make-document-position 1 0))))
         (nested-fragment (document-fragment
                           document (make-document-range start end)))
         (combined (fragment-concatenate first-fragment nested-fragment)))
    (is (equal "abcdabcd" (document-fragment-plain-text combined)))
    ;; 根级 fragment（块是一整个节点）带不了块内注解；嵌套 fragment 的那条往后移
    ;; 一个节点。
    (is (= 1 (length (document-fragment-annotations combined))))
    (let ((annotation (first (document-fragment-annotations combined))))
      (is (equalp #(1) (document-position-path (annotation-start annotation))))
      (is (equalp #(1) (document-position-path (annotation-end annotation))))
      (is (= 0 (document-position-offset (annotation-start annotation))))
      (is (= 1 (document-position-offset (annotation-end annotation)))))))

(test root-block-fragment-drops-inner-annotations
  ;; DF1.4a：根级 fragment 把整块当单个节点，块内注解无法表示，明确丢弃；
  ;; 取块内范围（嵌套 fragment）时注解保留并重定基。
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :quote
                                  (list (make-text-run "ab"))))))
         (annotation (make-annotation
                      (make-document-position-path #(0 0) 0)
                      (make-document-position-path #(0 0) 1)
                      (list :test :inner)))
         (document (progn (document-add-annotation document annotation)
                          document))
         (root-fragment
           (document-fragment
            document (make-document-range
                      (make-document-position 0 0)
                      (make-document-position 1 0))))
         (inner-fragment
           (document-fragment
            document (make-document-range
                      (make-document-position-path #(0 0) 0)
                      (make-document-position-path #(0 0) 2)))))
    (is (= 1 (fragment-node-count root-fragment)))
    (is (null (document-fragment-annotations root-fragment)))
    (is (= 1 (length (document-fragment-annotations inner-fragment))))))

(test undo-merge-respects-owner
  ;; D1：同一文档上两个 pane session 的连续打字不能合并成一条撤销。
  (let ((document (doc "a")))
    (flet ((type-text (owner character)
             (call-with-document-command-transaction
              document
              (lambda ()
                (document-insert document (document-end-position document)
                                 (list (make-text-run character))))
              :amalgamate t :owner owner)))
      (type-text :pane-a "b")
      (type-text :pane-a "c")
      ;; 同一个 owner 的连续事务仍合并成一条（连续打字的常规行为）。
      (is (= 1 (document-undo-depth document)))
      (type-text :pane-b "d")
      ;; 换 owner：新的一条，不并进 A 的输入。
      (is (= 2 (document-undo-depth document)))
      (type-text :pane-a "e")
      (is (= 3 (document-undo-depth document)))
      (is (equal "abcde" (plain document)))
      (is (document-undo document))
      (is (equal "abcd" (plain document)))
      (is (document-undo document))
      (is (equal "abc" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document))))))

(test with-document-edit-evaluates-form-once
  (let ((document (doc "a"))
        (evaluations 0))
    (with-document-edit ((progn (incf evaluations) document))
      (document-insert document (document-end-position document)
                         (list (make-text-run "b"))))
    (is (= 1 evaluations))
    (is (equal "ab" (plain document)))))

(test nested-transaction-joins
  (let ((document (doc "a")))
    (let ((before (document-revision document)))
      (with-document-transaction (document)
        (with-document-transaction (document)
          (document-insert document (document-end-position document)
                         (list (make-text-run "b")))))
      ;; 内层并进外层：只提交一次。
      (is (= (1+ before) (document-revision document)))
      (is (equal "ab" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document))))))

(defun caught-condition (thunk)
  "Run THUNK and answer the condition it signalled, or NIL when it returned."
  (handler-case (progn (funcall thunk) nil)
    (condition (condition) condition)))

(test editing-outside-a-transaction-signals-document-state-error
  ;; ER2.1：无事务时记录编辑不再抛字符串，GUI/agent 可按类型捕获。
  (let* ((document (make-simple-document :nodes (list (make-text-run "abc"))))
         (revision (document-revision document))
         (condition (caught-condition
                     (lambda ()
                       (eikonal.document:document-note-edit document (list :probe))))))
    (is (typep condition 'document-state-error))
    (is (eq 'eikonal.document:document-note-edit
                (document-state-error-operation condition)))
    (is (eq document (document-state-error-document condition)))
    (is (= revision (document-state-error-revision condition)))))

(test undo-and-redo-inside-a-transaction-signal-document-state-error
  (let* ((document (make-simple-document :nodes (list (make-text-run "abc"))))
         (undo-condition nil)
         (redo-condition nil))
    (with-document-transaction (document)
      (setf undo-condition (caught-condition (lambda () (document-undo document)))
            redo-condition (caught-condition (lambda () (document-redo document)))))
    (is (typep undo-condition 'document-state-error))
    (is (typep redo-condition 'document-state-error))
    (is (eq 'eikonal.document:document-undo
                (document-state-error-operation undo-condition)))
    (is (eq 'eikonal.document:document-redo
                (document-state-error-operation redo-condition)))
    (is (equal "abc" (document-plain-text document)))))

(test block-span-annotation-mapper-drops-edited-and-shifts-following
  ;; DP1.2：跨 run 重建块时，被替换子节点里的注解丢掉，后面的按子节点数差平移，
  ;; 前面的不动。路径是 #(block child ...)，只比较本层 child。
  (let* ((mapper (make-block-span-annotation-mapper #(0) 1 2 -1))
         (before (make-document-position-path #(0 0) 1))
         (inside-start (make-document-position-path #(0 2) 0))
         (inside-end (make-document-position-path #(0 2) 2))
         (after (make-document-position-path #(0 3) 1)))
    (is (equalp #(0 0) (document-position-path (funcall mapper before))))
    (is (= 1 (document-position-offset (funcall mapper before))))
    (is (null (funcall mapper inside-start)))
    (is (null (funcall mapper inside-end)))
    (let ((moved (funcall mapper after)))
      (is (equalp #(0 2) (document-position-path moved)))
      (is (= 1 (document-position-offset moved))))))

(test paths-drop-annotation-mapper-only-drops-under-the-prefix
  ;; 表格重建用：只有落在被重写单元格下面的位置丢掉，其他单元格/块外不动。
  (let ((mapper (make-paths-drop-annotation-mapper (list #(0 1 0)))))
    (is (null (funcall mapper (make-document-position-path #(0 1 0) 0))))
    (is (null (funcall mapper (make-document-position-path #(0 1 0 2) 0))))
    (is (equalp #(0 0 0)
                (document-position-path
                 (funcall mapper (make-document-position-path #(0 0 0) 0)))))
    (is (equalp #(0 1)
                (document-position-path
                 (funcall mapper (make-document-position-path #(0 1) 0)))))
    (is (equalp #(1)
                (document-position-path
                 (funcall mapper (make-document-position 1 0)))))))
