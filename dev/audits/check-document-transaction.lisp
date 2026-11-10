;;; 审计：document 事务与 document 级撤销（Phase 4 的协议层）。
;;;
;;; 验的是（documentation/document-model.md §2.6 / §6 Phase 4）：
;;;
;;;   * 每次编辑是一个事务：一次 revision、一次监听通知、一个撤销步；
;;;   * WITH-DOCUMENT-TRANSACTION 把多条编辑合成一个撤销步；嵌套事务并进外层；
;;;   * 出错回滚：正文、注解、revision 恢复原样，监听者不被告知，历史不增长；
;;;   * 撤销/重做能复原插入/删除/替换的**节点**（包括行内对象身份）与注解；
;;;   * 新的编辑清掉重做栈；撤销/重做历史为空时返回 NIL；
;;;   * 撤销历史有上限；事务不能跨 document 嵌套；
;;;   * 监听者契约：报错不让编辑失败、其余监听者照常收到通知、重入撤销被拒绝并报告；
;;;   * WITH-DOCUMENT-EDIT 的 document 形式只求值一次（副作用形式不能跑两遍）。
;;;
;;; 覆盖 document 事务本身：`SIMPLE-DOCUMENT` 与 `TEXT-DOCUMENT`（text-buffer）共用
;;; 同一套 transaction/undo；DS1 P4 起没有第二套后端历史。
;;;
;;;   sbcl --non-interactive --load check-document-transaction.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun pos (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun rng (start end)
  (eikonal.document:make-document-range start end))

(defun text-document (text)
  (eikonal.document:make-text-document text))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun revision (document)
  (eikonal.document:document-revision document))

(defun kinds (document)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:document-nodes document)))

(defun annotation-at (document)
  (first (eikonal.document:document-annotations document)))

(defun counting-listener ()
  (let ((calls 0))
    (values (lambda (document)
              (declare (ignore document))
              (incf calls))
            (lambda () calls))))

;;; ---------------------------------------------------------------------------
;;; 1. 单条编辑就是一个事务
;;; ---------------------------------------------------------------------------

(let ((document (eikonal.document:document-from-elements (list "a" "b"))))
  (multiple-value-bind (listener call-count) (counting-listener)
    (eikonal.document:document-add-change-listener document listener)
    (eikonal.document:document-insert document (pos 1 0)
                                      (list (eikonal.document:make-text-run "X")))
    (check "自由编辑之后 revision 是 1"
           (= (revision document) 1))
    (check "自由编辑只通知一次"
           (= (funcall call-count) 1))
    (check "自由编辑之后可以撤销"
           (eikonal.document:document-undoable-p document))
    (check "撤销恢复正文"
           (and (eikonal.document:document-undo document)
                (equal (plain document) "ab"))
           (plain document))
    (check "撤销也通知一次"
           (= (funcall call-count) 2))
    (check "撤销之后可以重做"
           (eikonal.document:document-redoable-p document))
    (check "重做把编辑放回去"
           (and (eikonal.document:document-redo document)
                (equal (plain document) "aXb")))
    (check "重做之后 revision 继续前进"
           (= (revision document) 3))
    (check "重做之后又变成可撤销"
           (and (eikonal.document:document-undoable-p document)
                (not (eikonal.document:document-redoable-p document))))))

;;; ---------------------------------------------------------------------------
;;; 1b. 编辑序号：revision 只在提交时动，epoch 每次记录编辑就动
;;; ---------------------------------------------------------------------------

(let ((document (text-document "a")))
  (let ((before (eikonal.document:document-edit-epoch document)))
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:document-insert document (pos 1 0)
                                        (list (eikonal.document:make-text-run "b")))
      (check "事务内 revision 还没前进"
             (= (revision document) 0)
             (format nil "revision=~d" (revision document)))
      (check "事务内编辑序号已经前进"
             (= (eikonal.document:document-edit-epoch document) (1+ before))
             (format nil "epoch=~d before=~d"
                     (eikonal.document:document-edit-epoch document) before)))
    (check "提交后 revision 前进"
           (= (revision document) 1)
           (format nil "revision=~d" (revision document)))))

;;; ---------------------------------------------------------------------------
;;; 2. 一个事务里多条编辑：一个撤销步
;;; ---------------------------------------------------------------------------

(let ((document (text-document "abc")))
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:document-insert document (pos 1 0)
                                      (list (eikonal.document:make-text-run "X")))
    (eikonal.document:document-insert document (pos 0 0)
                                      (list (eikonal.document:make-text-run "Y")))
    (eikonal.document:document-delete document (rng (pos 1 0) (pos 2 0))))
  (check "事务里三次编辑只前进一步 revision"
         (= (revision document) 1)
         (format nil "~d" (revision document)))
  (check "事务里三次编辑的正文"
         (equal (plain document) "YX"))
  (check "一次撤销把整组撤掉"
         (and (eikonal.document:document-undo document)
              (equal (plain document) "abc")
              (not (eikonal.document:document-undoable-p document))))
  (check "一次重做把整组放回去"
         (and (eikonal.document:document-redo document)
              (equal (plain document) "YX"))))

;;; ---------------------------------------------------------------------------
;;; 3. 嵌套事务并进外层
;;; ---------------------------------------------------------------------------

(let ((document (text-document "")))
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:document-insert document (pos 0 0)
                                      (list (eikonal.document:make-text-run "a")))
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:document-insert document (pos 1 0)
                                        (list (eikonal.document:make-text-run "b")))))
  (check "嵌套事务仍只前进一步 revision"
         (= (revision document) 1))
  (check "嵌套事务一次撤销撤两层"
         (and (eikonal.document:document-undo document)
              (equal (plain document) ""))))

;;; ---------------------------------------------------------------------------
;;; 4. 出错回滚
;;; ---------------------------------------------------------------------------

(let ((document (text-document "ab")))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos 0 0) (pos 1 0) '(:ink :red)))
  ;; 直接 add annotation 现在自己就是一个事务（DM1 §4）；回滚测试从干净历史
  ;; 和 setup 之后的 revision 基线开始，免得把 setup 的事务算进来。
  (eikonal.document:document-clear-undo-history document)
  (let ((revision-before (revision document)))
    (multiple-value-bind (listener call-count) (counting-listener)
      (eikonal.document:document-add-change-listener document listener)
      (check "事务体报错时错误照旧抛出"
             (handler-case
                 (progn
                   (eikonal.document:with-document-transaction (document)
                     (eikonal.document:document-insert
                      document (pos 0 0)
                      (list (eikonal.document:make-text-run "X")))
                     (eikonal.document:document-add-annotation
                      document
                      (eikonal.document:make-annotation (pos 0 0) (pos 0 1)
                                                        '(:ink :blue)))
                     (error "事务里的错误"))
                   nil)
               (error () t)))
      (check "回滚恢复正文"
             (equal (plain document) "ab"))
      (check "回滚恢复注解（事务里加的注解没了）"
             (and (= (length (eikonal.document:document-annotations document)) 1)
                  (equal (eikonal.document:annotation-attributes
                          (annotation-at document))
                         '(:ink :red))))
      (check "回滚不动 revision"
             (= (revision document) revision-before))
      (check "回滚不通知监听者"
             (zerop (funcall call-count)))
      (check "回滚的事务不进撤销历史"
             (not (eikonal.document:document-undoable-p document))))))

(let ((document (text-document "ab")))
  (check "非局部退出也回滚（THROW 不出 unwind-protect）"
         (catch 'leave
           (eikonal.document:with-document-transaction (document)
             (eikonal.document:document-insert
              document (pos 1 0)
              (list (eikonal.document:make-text-run "X")))
             (throw 'leave t))))
  (check "非局部退出之后正文没变"
         (equal (plain document) "ab"))
  (check "非局部退出之后没有历史"
         (not (eikonal.document:document-undoable-p document))))

(let ((document (text-document "ab")))
  (check "事务里不能撤销（会破坏正在记录的历史）"
         (handler-case
             (progn
               (eikonal.document:with-document-transaction (document)
                 (eikonal.document:document-undo document))
               nil)
           (error () t)))
  (check "那次事务被回滚，正文仍是 ab"
         (equal (plain document) "ab")))

;;; ---------------------------------------------------------------------------
;;; 5. 撤销能复原行内对象与节点
;;; ---------------------------------------------------------------------------

(let* ((object (list :formula 'x))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-inline-object object)
                               (eikonal.document:make-text-run "b")))))
  (eikonal.document:document-delete document (rng (pos 1 0) (pos 2 0)))
  (check "删除行内对象节点之后节点数"
         (equal (kinds document) '(:text :text)))
  (eikonal.document:document-undo document)
  (let ((node (eikonal.document:document-node-at document 1)))
    (check "撤销把行内对象节点放回原位"
           (and (eq (eikonal.document:node-kind node) :inline-object)
                (eq (eikonal.document:node-object node) object)))
    (check "撤销后正文里对象不占字符"
           (equal (plain document) "ab"))))

;;; ---------------------------------------------------------------------------
;;; 监听者契约（Q1-A1 升级候选第 9 条，2026-11-05）
;;;
;;; 契约：**监听者不能把编辑弄失败**。事务已经提交、撤销条目已经落下；再往外抛只会
;;; 让调用方以为「没改成」。监听者报错时报到 *ERROR-OUTPUT* 并继续通知下一个。
;;; 重入同理：监听者里撤销/开事务会 signal，被同样忽略。
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "ab"))
       (called '()))
  (eikonal.document:document-add-change-listener
   document (lambda (ignored) (declare (ignore ignored)) (error "listener boom")))
  (eikonal.document:document-add-change-listener
   document (lambda (ignored) (declare (ignore ignored)) (push :second called)))
  (let ((output (with-output-to-string (stream)
                  (let ((*error-output* stream))
                    (eikonal.document:document-insert
                     document (eikonal.document:document-end-position document)
                     (list (eikonal.document:make-text-run "c")))))))
    (check "监听者报错不会让编辑失败：正文改了"
           (string= "abc" (plain document))
           (plain document))
    (check "监听者报错后 revision 仍前进到 1"
           (= 1 (revision document))
           (format nil "~d" (revision document)))
    (check "监听者报错不影响后面的监听者"
           (equal called '(:second)))
    (check "监听者报错被报告到 *ERROR-OUTPUT*"
           (search "listener boom" output)
           output)
    (check "监听者报错的编辑仍留下一个撤销条目"
           (and (eikonal.document:document-undoable-p document)
                (progn (eikonal.document:document-undo document)
                       (string= "ab" (plain document)))))))

(let* ((document (eikonal.document:make-text-document "ab")))
  (eikonal.document:document-add-change-listener
   document (lambda (ignored)
              (declare (ignore ignored))
              ;; 监听者重入：提交过程中撤销 → 事务还开着，必须被拒绝并被忽略。
              (eikonal.document:document-undo document)))
  (let ((output (with-output-to-string (stream)
                  (let ((*error-output* stream))
                    (eikonal.document:document-insert
                     document (eikonal.document:document-end-position document)
                     (list (eikonal.document:make-text-run "c")))))))
    (check "监听者里重入撤销被拒绝，编辑本身不受影响"
           (and (string= "abc" (plain document))
                (search "事务" output))
           output)))

;;; ---------------------------------------------------------------------------
;;; 6. 替换与撤销
;;; ---------------------------------------------------------------------------

(let ((document (text-document (format nil "a~%b"))))
  (eikonal.document:document-replace
   document (rng (pos 1 0) (pos 2 0))
   (list (eikonal.document:make-text-run "XY")))
  (check "替换之后节点"
         (equal (plain document) "aXYb"))
  (eikonal.document:document-undo document)
  (check "撤销替换恢复 line-break"
         (and (equal (kinds document) '(:text :line-break :text))
              (equal (plain document) (format nil "a~%b"))))
  (eikonal.document:document-redo document)
  (check "重做替换"
         (equal (plain document) "aXYb")))

;; 替换的节点数不相等（删 1 个、插 2 个）时，逆操作也必须只删掉插入的那两个。
(let ((document (eikonal.document:document-from-elements (list "a" "b"))))
  (eikonal.document:document-replace
   document (rng (pos 0 0) (pos 1 0))
   (list (eikonal.document:make-text-run "X")
         (eikonal.document:make-text-run "Y")))
  (check "替换 1 个节点为 2 个：正文"
         (equal (plain document) "XYb"))
  (check "换掉不等长节点：撤销恢复成 2 个原节点"
         (and (eikonal.document:document-undo document)
              (equal (kinds document) '(:text :text))
              (equal (plain document) "ab")))
  (check "换掉不等长节点：重做"
         (and (eikonal.document:document-redo document)
              (equal (plain document) "XYb"))))

;;; ---------------------------------------------------------------------------
;;; 7. 撤销恢复注解（含 presentation）
;;; ---------------------------------------------------------------------------

(let* ((presentation (list :rich-text "abc"))
       (document (text-document "abcdef"))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 1 0)
                    (list :ink :red :presentation presentation))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-delete document (rng (pos 0 0) (pos 1 0)))
  (check "删掉整段后注解也没了"
         (null (eikonal.document:document-annotations document)))
  (eikonal.document:document-undo document)
  (let ((back (annotation-at document)))
    (check "撤销把正文与注解一起放回来"
           (and (equal (plain document) "abcdef")
                back))
    (check "注解位置与属性不丢"
           (and (eikonal.document:position=
                 (eikonal.document:annotation-start back) (pos 0 1))
                (eikonal.document:position=
                 (eikonal.document:annotation-end back) (pos 1 0))
                (eq (getf (eikonal.document:annotation-attributes back)
                          :presentation)
                    presentation)))))

;;; ---------------------------------------------------------------------------
;;; 8. 历史语义：新编辑清重做栈、空历史、上限、跨 document
;;; ---------------------------------------------------------------------------

(let ((document (text-document "a")))
  (eikonal.document:document-insert document (pos 1 0)
                                    (list (eikonal.document:make-text-run "b")))
  (eikonal.document:document-undo document)
  (check "撤销之后可重做"
         (eikonal.document:document-redoable-p document))
  (eikonal.document:document-insert document (pos 0 0)
                                    (list (eikonal.document:make-text-run "c")))
  (check "新编辑清掉重做栈"
         (and (not (eikonal.document:document-redoable-p document))
              (null (eikonal.document:document-redo document)))))

(let ((document (text-document "a")))
  (check "空历史时撤销给 NIL"
         (null (eikonal.document:document-undo document)))
  (check "空历史时重做给 NIL"
         (null (eikonal.document:document-redo document))))

(let ((document (text-document "a"))
      (eikonal.document:+document-undo-limit+ 2))
  (dotimes (i 3)
    (eikonal.document:document-insert
     document (eikonal.document:document-end-position document)
     (list (eikonal.document:make-text-run (string (code-char (+ 98 i)))))))
  (check "撤销历史上限：撤两次"
         (and (eikonal.document:document-undo document)
              (eikonal.document:document-undo document)
              (null (eikonal.document:document-undo document))))
  (check "上限之外的旧历史撤不回来"
         (equal (plain document) "ab")))

(let ((a (text-document "a"))
      (b (text-document "b")))
  (check "事务不能跨 document 嵌套"
         (handler-case
             (progn
               (eikonal.document:with-document-transaction (a)
                 (eikonal.document:with-document-transaction (b)
                   nil))
               nil)
           (eikonal.document:document-transaction-error () t)))
  (check "跨 document 报错之后两个 document 都没变"
         (and (equal (plain a) "a")
              (equal (plain b) "b"))))

;;; 投影（聊天转录 document）可以在用户缓冲区的事务开着时重建：它不是用户编辑，
;;; 自己开一个事务、提交完再回到外面那个。以前这里直接报「事务不能跨 document 嵌套」，
;;; 表现为回车发送后字留在输入框、屏幕毫无反应（用户 2026-11-01 报的）。
(let ((user (text-document "a"))
      (projection (text-document "old")))
  (handler-case
      (progn
        (eikonal.document:with-document-transaction (user)
          (eikonal.document:sync-document-nodes
           projection (list (eikonal.document:make-text-run "new"))))
        (check "投影同步在别的 document 事务里不报错" t)
        (check "投影同步结果落了进去"
               (equal (plain projection) "new")
               (plain projection))
        (check "外层用户 document 没有被投影同步带跑"
               (equal (plain user) "a")
               (plain user)))
    (eikonal.document:document-transaction-error ()
      (check "投影同步在别的 document 事务里不报错" nil
             "document-transaction-error"))))

;;; ---------------------------------------------------------------------------
;;; 命令事务：出错时的提交/回滚
;;; ---------------------------------------------------------------------------

(let ((document (text-document "a")))
  (handler-case
      (eikonal.document:with-document-command-transaction (document)
        (eikonal.document:document-insert
         document (eikonal.document:document-end-position document)
         (list (eikonal.document:make-text-run "b")))
        (error "boom"))
    (error () nil))
  (check "命令事务出错默认回滚正文"
         (equal (plain document) "a"))
  (check "命令事务回滚后没有撤销步"
         (null (eikonal.document:document-undo document))))

(let ((document (text-document "a")))
  (handler-case
      (eikonal.document:call-with-document-command-transaction
       document
       (lambda ()
         (eikonal.document:document-insert
          document (eikonal.document:document-end-position document)
          (list (eikonal.document:make-text-run "b")))
         (error "boom"))
       :commit-on-error t)
    (error () nil))
  (check "commit-on-error 提交半截编辑"
         (equal (plain document) "ab")))

;;; ---------------------------------------------------------------------------
;;; WITH-DOCUMENT-EDIT：document 形式只求值一次（Q2-A4）
;;; ---------------------------------------------------------------------------

(let ((document (text-document "a"))
      (evaluations 0))
  (eikonal.document:with-document-edit
      ((progn (incf evaluations) document))
    (eikonal.document:document-insert
     document (eikonal.document:document-end-position document)
     (list (eikonal.document:make-text-run "b"))))
  (check "with-document-edit 对 document 形式只求值一次"
         (= 1 evaluations) (format nil "~d 次" evaluations))
  (check "with-document-edit 在无事务时开事务并提交正文"
         (equal (plain document) "ab")))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "document 事务检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-TRANSACTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-TRANSACTION-FAILED~%") (uiop:quit 1)))
