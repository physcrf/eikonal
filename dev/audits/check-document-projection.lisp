;;; 审计：Cluffer 文档视图的节点缓存、索引与坐标换算。
;;;
;;; 验的是 T3 的 contract：同一未改行复用节点对象；改第 k 行只换第 k 行；
;;; node-at 是二分而不是 nth；注解缓存复用；位置往返覆盖行尾与行内对象。
;;;
;;;   sbcl --non-interactive --load check-document-projection.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun make-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items
     (eikonal.text.editing:point buffer) text)
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun cluffer-buffer (buffer)
  (eikonal.cluffer:buffer (eikonal.text.editing:point buffer)))

(defun make-view (buffer)
  (eikonal.cluffer.document:document-view (cluffer-buffer buffer)))

(defun revision (buffer)
  (eikonal.base:buffer-document-revision buffer))

(defun sync-view (view buffer)
  (eikonal.cluffer.document:document-view-sync view (revision buffer)))

(defun move-to (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) line column)
  buffer)

;;; ---------------------------------------------------------------------------
;;; 1. 节点身份：连续读同一节点 EQ；改一行只换一行
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "line0~%line1~%line2~%line3~%"))
       (buffer (make-buffer source))
       (view (make-view buffer))
       (rev (revision buffer)))
  (sync-view view buffer)
  (let ((first (eikonal.cluffer.document:document-view-node-at view 0 rev))
        (again (eikonal.cluffer.document:document-view-node-at view 0 rev)))
    (check "同一未改行的节点对象 EQ" (eq first again)))
  (let* ((line1-before
           (eikonal.cluffer.document:document-view-line-nodes view 1))
         (line2-before
           (eikonal.cluffer.document:document-view-line-nodes view 2))
         (line1-start (eikonal.cluffer.document:document-view-line-start view 1))
         (line1-count (length line1-before)))
    (move-to buffer 1 0)
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "X")
    (sync-view view buffer)
    (let* ((line1-after
             (eikonal.cluffer.document:document-view-line-nodes view 1))
           (line2-after
             (eikonal.cluffer.document:document-view-line-nodes view 2)))
      (check "改第 1 行后该行节点是新造的"
             (not (every #'eq line1-before line1-after)))
      (check "改第 1 行不换第 2 行的节点对象"
             (and (= (length line2-before) (length line2-after))
                  (every #'eq line2-before line2-after)))
      (check "行号索引仍指向第 1 行"
             (= (eikonal.cluffer.document:document-view-line-start view 1)
                line1-start))
      (check "第 1 行仍可读回自己的节点数"
             (= (length line1-after) line1-count)))))

;;; ---------------------------------------------------------------------------
;;; 2. line-break 身份；node-count / node-at 边界
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer (format nil "a~%b~%")))
       (view (make-view buffer))
       (rev (revision buffer))
       (count (eikonal.cluffer.document:document-view-node-count view rev)))
  (sync-view view buffer)
  (check "节点数 = 两个字符 run + 两个 break"
         (= count 4) (format nil "~a" count))
  (check "line-break 节点连续读 EQ"
         (eq (eikonal.cluffer.document:document-view-node-at view 1 rev)
             (eikonal.cluffer.document:document-view-node-at view 1 rev)))
  (check "越界 node-at 报 document-boundary-error"
         (handler-case
             (progn (eikonal.cluffer.document:document-view-node-at view count rev)
                    nil)
           (eikonal.document:document-boundary-error () t))))

;;; ---------------------------------------------------------------------------
;;; 3. 坐标往返：行尾、文本内部、行内对象
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer (format nil "abc~%de~%")))
       (view (make-view buffer))
       (rev (revision buffer)))
  (sync-view view buffer)
  (loop for line below 2
        do (let ((items (eikonal.cluffer.document:document-view-line-item-count
                         view line)))
             (loop for column from 0 to items
                   do (let ((position
                              (eikonal.cluffer.document:document-view-line-column->position
                               view line column rev)))
                        (multiple-value-bind (back-line back-column)
                            (eikonal.cluffer.document:document-view-position->line-column
                             view position rev)
                          (unless (and (= back-line line)
                                       (= back-column column))
                            (check (format nil "位置 (~a,~a) 往返" line column)
                                   nil
                                   (format nil "-> (~a,~a)"
                                           back-line back-column)))))))
  (check "行尾位置往返到行尾" t)))

(let* ((buffer (make-buffer "ab"))
       (point (eikonal.text.editing:point buffer)))
  (eikonal.text.editing:move-cursor-to-line point 0 1)
  (eikonal.cluffer:insert-item point 42)
  (let* ((view (make-view buffer))
         (rev (revision buffer)))
    (sync-view view buffer)
    (check "行内对象占一个节点"
           (= 3 (eikonal.cluffer.document:document-view-node-count view rev)))
    (let ((position
            (eikonal.cluffer.document:document-view-line-column->position
             view 0 2 rev)))
      (multiple-value-bind (line column)
          (eikonal.cluffer.document:document-view-position->line-column
           view position rev)
        (check "对象后的缺口往返" (and (= line 0) (= column 2)))))))

;;; ---------------------------------------------------------------------------
;;; 4. 注解缓存：不改 decoration 时复用同一张表
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abcdef"))
       (view (make-view buffer))
       (rev (revision buffer)))
  (sync-view view buffer)
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 1)
    (eikonal.document:make-document-position 0 4)
    '(:ink :red)))
  (let ((first (eikonal.document:document-annotations buffer))
        (second (eikonal.document:document-annotations buffer)))
    (check "注解缓存连续读 EQ" (eq first second))
    (check "注解数量为 1" (= 1 (length first))))
  (eikonal.document:document-clear-annotations buffer)
  (check "清掉注解后缓存为空"
         (null (eikonal.document:document-annotations buffer))))

;;; ---------------------------------------------------------------------------
;;; 5. 20000 行 node-at 微秒级
;;; ---------------------------------------------------------------------------

(let* ((line-count 20000)
       (text (with-output-to-string (out)
               (loop for i below line-count
                     do (format out "~5,'0d line~%" i))))
       (buffer (make-buffer text))
       (view (make-view buffer))
       (rev (revision buffer)))
  (sync-view view buffer)
  (let* ((iterations 20000)
         (target (floor (eikonal.cluffer.document:document-view-node-count
                         view rev)
                        2))
         (start (get-internal-real-time)))
    (dotimes (i iterations)
      (declare (ignore i))
      (eikonal.cluffer.document:document-view-node-at view target rev))
    (let ((us (* 1000000.0
                 (/ (- (get-internal-real-time) start)
                    (* internal-time-units-per-second iterations)))))
      (check "20000 行 node-at 单次低于 10 µs"
             (< us 10.0)
             (format nil "~,3f µs" us)))))

;;; ---------------------------------------------------------------------------
;;; 6. 聊天 message-node 缓存：同消息/同状态复用，正文变了才重建
;;; ---------------------------------------------------------------------------

(let* ((message (eikonal.chat:make-chat-message :assistant "hello"))
       (first (eikonal.chat:make-message-node message))
       (second (eikonal.chat:make-message-node message)))
  (check "同一条消息的 message-node 复用" (eq first second))
  (let ((live (eikonal.chat:make-message-node message :live t)))
    (check "live 状态变化后 message-node 重建" (not (eq first live)))))

(report-audit :label "document 投影检查")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
