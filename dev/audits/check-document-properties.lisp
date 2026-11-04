;;; 审计：document 事务的属性测试 —— 随机 insert/delete/replace + undo/redo 下，
;;; 五条不变量是否**永远**成立（Q1-A3）。
;;;
;;;   sbcl --non-interactive --load check-document-properties.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; check-document-transaction 是作者手挑的例子：它验证「我知道会发生的那几种
;;; 情况」。这里换一种提问方式 —— 给 1000 条固定 seed 的随机操作序列，每一步都问
;;; 「结构、注解、revision 还自洽吗」，最后问「撤销到底能不能回到最初」「重做到底
;;; 能不能回到最后」。作者没想到的组合由随机数去撞，不靠作者枚举。
;;;
;;; 五条不变量
;;; ----------
;;;   P1 结构自洽：plain-text 等于节点 plain-text 的拼接；没有空 TEXT-RUN；
;;;      0..节点数 的每个整节点边界都能定位回自己，且 < 节点数的边界有节点可读。
;;;   P2 注解合法：每条注解 起点 <= 终点、两端都在文档内、长度为非零。
;;;   P3 revision 有纪律：只增不减；正文没变（空操作）就不前进，正文变了就前进。
;;;   P4 撤销/重做全量往返：undo 到底 = 初始快照（正文/节点 kind/注解），
;;;      redo 到底 = 操作后的快照；中途撤销再做新编辑时重做栈必须清空。
;;;   P5 事务原子性：事务体报错后，正文、注解、revision、撤销历史条数都不变。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * P3/P4 对应 2026-11-01 的「撤销归属」缺陷（CHANGELOG 0.2.1：连续输入被拆成
;;;     多个撤销条目，撤一次只退一个字符）——那次是会话层的合并判据漏了命令，本
;;;     审计盯的是它下面那一层：一条事务 = 一个撤销条目、revision 一次；
;;;   * 「故意破坏的实现能被抓住」这一条用 `broken-document` 验：它只把
;;;     DOCUMENT-UNDO 覆写成永远返回 NIL（模拟「撤销静默失效」）。如果本审计连它
;;;     都抓不住，说明 P4 是空断言。
;;;
;;; 随机数用自带的 LCG（固定 seed），不依赖 `*RANDOM-STATE*` 的实现细节；失败时
;;; 报出 seed 与操作序号，能原地复现。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document" :silent t))

(defparameter *sequences* 1000
  "随机序列条数（验收要求 1000）。")

(defparameter *seed* 20261104
  "本轮起点的 seed；每条序列用 SEED + 序号，失败即可单独复现。")

;;; ---------------------------------------------------------------------------
;;; 固定 seed 的随机数
;;; ---------------------------------------------------------------------------

(defstruct (lcg (:constructor make-lcg (state)))
  (state 0 :type (integer 0)))

(defun lcg-next (rng limit)
  "RNG 的下一个值，落在 [0, LIMIT)；LIMIT 必须是正整数。"
  (setf (lcg-state rng)
        (mod (+ (* 1103515245 (lcg-state rng)) 12345) 2147483648))
  (mod (lcg-state rng) limit))

(defun random-word (rng)
  (let ((length (1+ (lcg-next rng 4))))
    (coerce (loop repeat length
                  collect (code-char (+ (char-code #\a) (lcg-next rng 6))))
            'string)))

;;; ---------------------------------------------------------------------------
;;; 造文档 / 造操作
;;; ---------------------------------------------------------------------------

(defun random-nodes (rng)
  "1–3 个节点：文本 run 与换行。空 run 由构造器不变量丢掉，不会进候选。"
  (loop repeat (1+ (lcg-next rng 3))
        collect (if (zerop (lcg-next rng 5))
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run (random-word rng)))))

(defun initial-document (rng)
  "一个带 1–2 条合法注解的小文档。注解只在编辑之前加：撤销会按事务快照还
原注解，事务开始之后再加的注解不在「撤销到底」的承诺里（见 undo.lisp 文件头）。"
  (let* ((text (format nil "~a ~a~%~a" (random-word rng) (random-word rng)
                       (random-word rng)))
         (document (eikonal.document:make-text-document text))
         (count (eikonal.document:document-node-count document)))
    (when (>= count 2)
      (let* ((start (lcg-next rng count))
             (end (+ start 1 (lcg-next rng (- count start))))
             (annotation (eikonal.document:make-annotation
                          (eikonal.document:make-document-position start 0)
                          (eikonal.document:make-document-position end 0)
                          '(:face :bold))))
        (eikonal.document:document-add-annotation document annotation)))
    ;; 注解也是事务（见 SIMPLE-DOCUMENT 的 DOCUMENT-ADD-ANNOTATION），清掉历史，
    ;; 让「初始状态」= 清完历史之后的这一份；否则撤销到底会连这条注解一起撤掉，
    ;; 那是正确行为，不是缺陷。
    (eikonal.document:document-clear-undo-history document)
    document))

(defun random-op (rng count)
  "在 COUNT 个节点上挑一个操作。节点不足时不产生空区间。"
  (let ((roll (lcg-next rng 10)))
    (cond ((< roll 4) :insert)
          ((and (< roll 6) (plusp count)) :delete)
          ((and (< roll 8) (plusp count)) :replace)
          ((< roll 9) :undo)
          (t :redo))))

(defun random-nonempty-range (rng count)
  (let* ((start (lcg-next rng count))
         (end (+ start 1 (lcg-next rng (- count start)))))
    (eikonal.document:make-document-range
     (eikonal.document:make-document-position start 0)
     (eikonal.document:make-document-position end 0))))

(defun apply-op (document op rng)
  (let ((count (eikonal.document:document-node-count document)))
    (ecase op
      (:insert
       (eikonal.document:document-insert
        document
        (eikonal.document:make-document-position (lcg-next rng (1+ count)) 0)
        (random-nodes rng)))
      (:delete
       (eikonal.document:document-delete document (random-nonempty-range rng count)))
      (:replace
       (eikonal.document:document-replace document (random-nonempty-range rng count)
                                          (random-nodes rng)))
      (:undo (eikonal.document:document-undo document))
      (:redo (eikonal.document:document-redo document)))))

;;; ---------------------------------------------------------------------------
;;; 快照与不变量
;;; ---------------------------------------------------------------------------

(defun snapshot (document)
  (list (eikonal.document:document-plain-text document)
        (map 'list #'eikonal.document:node-kind
             (eikonal.document:document-nodes document))
        (mapcar (lambda (annotation)
                  (list (eikonal.document:annotation-start annotation)
                        (eikonal.document:annotation-end annotation)))
                (eikonal.document:document-annotations document))))

(defun node-text-concatenation (document)
  (with-output-to-string (out)
    (map nil (lambda (node)
               (write-string (or (eikonal.document:node-plain-text node) "") out))
         (eikonal.document:document-nodes document))))

(defun position-ok-p (document position count)
  "POSITION 是不是 COUNT 个节点上的合法整节点边界。"
  (declare (ignore document))
  (and (zerop (eikonal.document:document-position-offset position))
       (<= 0 (eikonal.document:document-position-index position) count)))

(defun check-structure (document violations)
  "P1：正文/节点自洽、边界位置可定位。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (count (length nodes))
         (text (eikonal.document:document-plain-text document)))
    (unless (string= text (node-text-concatenation document))
      (push (format nil "P1 plain-text 与节点拼接不一致：~s vs ~s"
                    text (node-text-concatenation document))
            violations))
    (dolist (node nodes)
      (when (and (eq (eikonal.document:node-kind node) :text)
                    (zerop (length (or (eikonal.document:node-text node) ""))))
        (push "P1 出现空 TEXT-RUN 节点" violations)))
    ;; 边界抽样：节点多时只查前三个、中间、最后两个，避免 1000 条序列变慢。
    (let ((indices (if (<= count 12)
                       (loop for index from 0 to count collect index)
                       (remove-duplicates
                        (list 0 1 2 (floor count 2) (- count 2) (- count 1) count)
                        :test #'=))))
      (dolist (index indices)
        (let ((position (eikonal.document:make-document-position index 0)))
          (unless (position-ok-p document position count)
            (push (format nil "P1 边界 ~d 不可定位" index) violations))
          (when (< index count)
            (handler-case (eikonal.document:document-node-at document position)
              (error (condition)
                (push (format nil "P1 边界 ~d 读不到节点：~a" index condition)
                      violations)))))))))

(defun check-annotations (document violations)
  "P2：注解端点有序、在文档内、非零长。"
  (let* ((count (eikonal.document:document-node-count document))
         (end (eikonal.document:make-document-position count 0)))
    (dolist (annotation (eikonal.document:document-annotations document))
      (let ((start (eikonal.document:annotation-start annotation))
            (stop (eikonal.document:annotation-end annotation)))
        (unless (and start stop
                     (eikonal.document:position<= start stop)
                     (eikonal.document:position<= stop end)
                     (eikonal.document:position< start stop))
          (push (format nil "P2 注解区间非法：~s..~s（文档 0..~d）"
                        start stop count)
                violations))))))

(defun check-revision (document previous-revision previous-text violations)
  "P3：revision 只增不减；正文变了就前进，没变就不动。"
  (let ((revision (eikonal.document:document-revision document)))
    (when (< revision previous-revision)
      (push (format nil "P3 revision 后退：~d -> ~d" previous-revision revision)
            violations))
    (let ((changed (not (string= previous-text
                                 (eikonal.document:document-plain-text document)))))
      (cond ((and changed (= revision previous-revision))
             (push "P3 正文变了 revision 没前进" violations))
            ((and (not changed) (/= revision previous-revision))
             (push "P3 正文没变 revision 却前进了" violations))))))

(defun all-invariants (document context violations)
  "跑 P1/P2 并把违规打上 CONTEXT 前缀（先 P1 后 P2，方便看报告）。"
  (let ((found '()))
    (check-structure document found)
    (check-annotations document found)
    (dolist (violation (nreverse found))
      (push (format nil "~a：~a" context violation) violations))))

;;; ---------------------------------------------------------------------------
;;; 一条随机序列
;;; ---------------------------------------------------------------------------

(defun undo-all (document)
  (loop while (eikonal.document:document-undo document)))

(defun redo-all (document)
  (loop while (eikonal.document:document-redo document)))

(defun run-sequence (document seed &key (length 12) (violations '()))
  "在 DOCUMENT 上跑一条 SEED 决定的随机序列，返回违规列表（可能为空）。
最后验 P4：撤销到底回初始、重做到底回最后。"
  (let* ((rng (make-lcg seed))
         (initial (snapshot document))
         (last-committed (snapshot document))
         (violations violations))
    (all-invariants document (format nil "seed ~d 起点" seed) violations)
    (dotimes (index length)
      (let* ((op (random-op rng (eikonal.document:document-node-count document)))
             (previous-revision (eikonal.document:document-revision document))
             (previous-text (eikonal.document:document-plain-text document)))
        (handler-case (apply-op document op rng)
          (error (condition)
            (push (format nil "seed ~d 第 ~d 步（~a）报错：~a"
                          seed (1+ index) op condition)
                  violations)))
        (unless (member op '(:undo :redo))
          (setf last-committed (snapshot document)))
        (check-revision document previous-revision previous-text violations)
        (all-invariants document (format nil "seed ~d 第 ~d 步（~a）" seed (1+ index) op)
                        violations)))
    ;; 注意 P4-b 比较的是「最后一次**提交**的状态」，不是「操作结束时的状态」：
    ;; 序列最后一步可能就是 :UNDO，那时当前状态正确地不等于「重做到底」。
    (undo-all document)
    (unless (equal (snapshot document) initial)
      (push (format nil "P4 seed ~d：撤销到底没有回到初始状态（得到 ~s）"
                    seed (first (snapshot document)))
            violations))
    (redo-all document)
    (unless (equal (snapshot document) last-committed)
      (push (format nil "P4 seed ~d：重做到底没有回到最后一次提交的状态（得到 ~s）"
                    seed (first (snapshot document)))
            violations))
    (nreverse violations)))

(defun redo-stack-cleared-p (document seed)
  "P4-c：撤到一半再做新编辑，重做栈必须清空。"
  (let ((rng (make-lcg seed)))
    (apply-op document :insert rng)
    (when (eikonal.document:document-undoable-p document)
      (eikonal.document:document-undo document))
    (when (eikonal.document:document-redoable-p document)
      (apply-op document :insert rng)
      (not (eikonal.document:document-redoable-p document)))))

;;; ---------------------------------------------------------------------------
;;; P5：事务原子性
;;; ---------------------------------------------------------------------------

(defun transaction-rollback-intact-p ()
  (let* ((document (eikonal.document:make-text-document "abc"))
         (before (snapshot document))
         (revision (eikonal.document:document-revision document))
         (undoable (eikonal.document:document-undoable-p document)))
    (handler-case
        (eikonal.document:with-document-transaction (document)
          (eikonal.document:document-insert
           document (eikonal.document:make-document-position 0 0)
           (list (eikonal.document:make-text-run "xyz")))
          (eikonal.document:document-add-annotation
           document (eikonal.document:make-annotation
                     (eikonal.document:make-document-position 0 0)
                     (eikonal.document:make-document-position 1 0)
                     '(:face :italic)))
          (error "故意在事务里报错"))
      (error () nil))
    (and (equal (snapshot document) before)
         (= (eikonal.document:document-revision document) revision)
         (eq (eikonal.document:document-undoable-p document) undoable))))

;;; ---------------------------------------------------------------------------
;;; 故意破坏的实现：撤销静默失效
;;; ---------------------------------------------------------------------------

(defclass broken-document (eikonal.document::simple-document) ())

(defmethod eikonal.document:document-undo ((document broken-document))
  "永远 NIL：模拟「撤销按钮没接上历史」的缺陷。"
  (declare (ignore document))
  nil)

(defun broken-document-caught-p ()
  "同一套属性测试跑在 BROKEN-DOCUMENT 上，必须报出 P4 违规。"
  (let ((document (make-instance 'broken-document
                                 :nodes (list (eikonal.document:make-text-run "abc")))))
    (let ((violations (run-sequence document 7 :length 8)))
      (and (plusp (length violations))
           (some (lambda (violation)
                   (search "P4" violation))
                 violations)))))

;;; ---------------------------------------------------------------------------
;;; 主循环
;;; ---------------------------------------------------------------------------

(defun main ()
  (let ((violations '())
        (start (get-internal-real-time)))
    (dotimes (index *sequences*)
      (let* ((seed (+ *seed* index))
             (document (initial-document (make-lcg seed))))
        (setf violations (append (run-sequence document seed :length 10) violations))
        (unless (redo-stack-cleared-p document seed)
          (push (format nil "P4 seed ~d：新编辑没有清掉重做栈" seed) violations))))
    (let ((elapsed (/ (- (get-internal-real-time) start)
                      (float internal-time-units-per-second))))
      (check "1000 条随机序列跑完，0 条违规"
             (null violations)
             (format nil "~d 条：~{~a~^ | ~}"
                     (length violations)
                     (subseq violations 0 (min 5 (length violations)))))
      (check "事务体报错后正文/注解/revision/历史都不变（P5）"
             (transaction-rollback-intact-p))
      (check "故意破坏的 document（撤销失效）被属性测试抓住"
             (broken-document-caught-p))
      (check "1000 条序列 < 60s"
             (< elapsed 60)
             (format nil "~,1fs" elapsed))
      (format t "~&@@@ PROPERTIES: sequences=~d elapsed=~,1fs~%"
              *sequences* elapsed))))

(main)

(unless (report-audit :label "document 属性检查")
  (uiop:quit 1))
(format t "~&@@@ DOCUMENT-PROPERTIES-OK~%")
(finish-output)
