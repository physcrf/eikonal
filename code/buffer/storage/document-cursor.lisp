;;; DOCUMENT-CURSOR：text-editing 在 text-document 上的 cursor（DS1 P2 主体）。
;;;
;;; 依赖方向（UC1 D2）：eikonal.buffer-storage → eikonal.focus；focus 仍是零依赖
;;; 叶子（buffer-storage 内部使用，不形成环）。document-cursor 是
;;; `focus:text-cursor` 的兼容子类：位置/文档访问器从 location 派生，不另存
;;; document/position 槽。text-editing 只提供 generic（MAKE-BUFFER-POINT /
;;; CURSOR-ATTACHED-P / DETACH-CURSOR / CURSOR-LINE-NUMBER / …）和 document 方法。
;;; SITE 的初始化从这里拿 point。
;;;
;;; 位置模型与 text-document 一致：一个 document position；行/列由 text-document 的
;;; 行索引派生。插入/删除直接走 document 协议（text-document 已支持 text-run 内部
;;; 的位置），一次操作一个事务、一条撤销。
;;;
;;; 本文件只做**行内/行间**的原语：插入字符串、向前/向后删一个 item、移到行/列、
;;; clone、mark 所需的 cursor。所有单位运动在 DOCUMENT-MOTION.LISP；单位矩阵与
;;; 区间/apply 方法在 DOCUMENT-CURSOR-MOVE.LISP（DC1：纯层基底，不依赖 GUI）。
(cl:in-package #:eikonal.buffer)

(define-condition document-cursor-boundary-error
    (edit:editing-condition eikonal.conditions:eikonal.error)
  ((direction :initarg :direction :reader document-cursor-error-direction))
  (:report (lambda (condition stream)
             (format stream "document cursor 已经在缓冲区~a边界（~a）。"
                     (if (eq (document-cursor-error-direction condition) :forward)
                         "末尾"
                         "开头")
                     (document-cursor-error-direction condition))))
  (:documentation
   "光标在文档开头/末尾还继续移动或删除。应用层用
EDIT:BUFFER-BOUNDARY-ERROR-P 判断它，语义同旧 Cluffer 的 end/beginning-of-buffer。"))

(define-condition document-cursor-range-error
    (edit:editing-condition eikonal.conditions:eikonal.error)
  ((line :initarg :line :reader document-cursor-error-line)
   (column :initarg :column :reader document-cursor-error-column))
  (:report (lambda (condition stream)
             (format stream "document cursor 目标 (~a, ~a) 超出文档范围。"
                     (document-cursor-error-line condition)
                     (document-cursor-error-column condition))))
  (:documentation
   "MOVE-CURSOR-TO-LINE 给了不存在的行/列。语义同旧 Cluffer 的 end-of-line：
调用方应当先 clamp；越界是程序错误。"))

(defclass document-cursor (eikonal.focus:text-cursor)
  ()
  (:documentation
   "A cursor into a TEXT-DOCUMENT: one document position, no line objects.

`focus:text-cursor` 的兼容子类（UC1 D2）：唯一状态是继承的 location
（navigable + position + revision）；document 从 navigable-document 派生。"))

(defun document-cursor-document (cursor)
  "CURSOR 所在根 document；detached / 没有 navigable 时 NIL。

表格/公式的 location.navigable 是 wrapper，位置仍是根 document 的位置；
必须经 `navigable-document` 回根，不能把 wrapper 当 document（UC1 §0.7）。"
  (let ((location (eikonal.focus:cursor-location cursor)))
    (and location
         (eikonal.focus:navigable-document
          (eikonal.focus:location-navigable location)))))

(defun document-cursor-position (cursor)
  "CURSOR 的 document position；detached 时 NIL。"
  (let ((location (eikonal.focus:cursor-location cursor)))
    (and location (eikonal.focus:location-position location))))

(defun (setf document-cursor-position) (position cursor)
  "写 CURSOR 的位置（折 canonical）。NIL 表示 detach（location 清空）。

navigable/revision 从现有 location 保留：位置是值，cursor 不另存 document。
detached cursor 没有 navigable，不能凭空写位置。"
  (let ((location (eikonal.focus:cursor-location cursor)))
    (if (null position)
        (setf (eikonal.focus:cursor-location cursor) nil)
        (let* ((navigable (and location
                               (eikonal.focus:location-navigable location)))
               (document (and navigable
                              (eikonal.focus:navigable-document navigable))))
          (when (null document)
            (error 'document-cursor-detached
                   :operation 'document-cursor-position))
          ; swallow-ok: document cursor 位置 canonical 化回落；cursor 数据仍由调用方设置
          (let ((canonical (or (ignore-errors
                                (doc:document-position-canonical
                                 document position))
                               position)))
            (setf (eikonal.focus:cursor-location cursor)
                  (eikonal.focus:make-location
                   :navigable navigable
                   :position canonical
                   :revision (eikonal.focus:navigable-revision navigable)))
            canonical)))))

(defmethod print-object ((cursor document-cursor) stream)
  (print-unreadable-object (cursor stream :type t)
    (if (document-cursor-position cursor)
        (format stream "~d:~d"
                (edit:cursor-line-number cursor)
                (edit:cursor-column cursor))
        (format stream "detached"))))

(defun make-document-cursor (document position)
  "在 DOCUMENT 的 POSITION 上造一个 document cursor；NIL position = detached。"
  (let ((canonical (and position
                        ; swallow-ok: document cursor 位置 canonical 化回落；cursor 数据仍由调用方设置
                        (or (ignore-errors
                              (doc:document-position-canonical document position))
                            position))))
    (make-instance
     'document-cursor
     :location (and canonical
                    (eikonal.focus:make-location
                     :navigable document
                     :position canonical
                     :revision (doc:document-revision document))))))

;;; ---------------------------------------------------------------------------
;;; text-editing 的 generic：造点 / 挂载 / 位置
;;; ---------------------------------------------------------------------------

(defmethod edit:make-buffer-point ((document text-document)
                                   &key (line 0) (column 0))
  (make-document-cursor document (text-document-position document line column)))

(defmethod edit:cursor-attached-p ((cursor document-cursor))
  (not (null (document-cursor-position cursor))))

(defmethod edit:detach-cursor ((cursor document-cursor))
  (setf (document-cursor-position cursor) nil)
  cursor)

(defmethod edit:detach ((cursor document-cursor))
  (edit:detach-cursor cursor))

(defmethod edit:cursor-buffer ((cursor document-cursor))
  (document-cursor-document cursor))

(defmethod edit:cursor-line-number ((cursor document-cursor))
  (nth-value 0 (document-position-line-column
                (document-cursor-document cursor)
                (document-cursor-position cursor))))

(defmethod edit:cursor-column ((cursor document-cursor))
  (nth-value 1 (document-position-line-column
                (document-cursor-document cursor)
                (document-cursor-position cursor))))

(defmethod (setf edit:cursor-column) (column (cursor document-cursor))
  (let ((document (document-cursor-document cursor)))
    (setf (document-cursor-position cursor)
          (text-document-position document
                                  (edit:cursor-line-number cursor)
                                  column))
    column))

(defun %document-cursor-canonical (cursor)
  "CURSOR 的 canonical gap；detach 的 cursor 返回 NIL（比较不报错）。

canonical 化很重要：move 循环把 run 末尾 (i, len) 和下一个 (i+1, 0) 当成两个
位置就会多走一步（DC1 §2.4）。"
  (let ((position (document-cursor-position cursor))
        (document (document-cursor-document cursor)))
    (and position document
         (document-position-gap document position))))

(defmethod edit:cursor-before-p ((first document-cursor) (second document-cursor))
  (let ((first (%document-cursor-canonical first))
        (second (%document-cursor-canonical second)))
    (and first second (doc:position< first second))))

(defmethod edit:cursor-same-p ((first document-cursor) (second document-cursor))
  "canonical gap 相等（不是拼法相等）。"
  ;; DOCUMENT 要从 cursor 取：canonical 化之后 FIRST/SECOND 是位置，没有
  ;; DOCUMENT-CURSOR-DOCUMENT 方法（FM1.7.1 删词路径第一次走到这里时暴露）。
  (let ((document (document-cursor-document first))
        (first (%document-cursor-canonical first))
        (second (%document-cursor-canonical second)))
    (and first second
         (doc:position-same-gap-p document first second))))

;;; text-document 也实现 buffer 访问器，这样应用层/审计对两个后端一视同仁。

(defmethod edit:buffer-line-count ((document text-document))
  (text-document-line-count document))

(defmethod edit:buffer-line-string ((document text-document) line-number)
  (text-document-line-text document line-number))

(defmethod edit:buffer-line-width ((document text-document) line-number)
  (%line-item-count document line-number))

(defmethod edit:buffer-line-items ((document text-document) line-number)
  "一行的 item 向量：字符一个 item，行内对象本身一个 item。"
  (let* ((starts (%line-starts document))
         (start (%line-start starts line-number))
         (end (%line-end-index starts line-number))
         (items '()))
    (loop for index from start below end
          for node = (doc:document-node-at document index)
          do (case (doc:node-kind node)
               (:text
                (loop for character across (doc:node-text node)
                      do (push character items)))
               (:inline-object
                (push (doc:node-object node) items))))
    (coerce (nreverse items) 'vector)))

(defmethod edit:buffer-line-item-at ((document text-document) line-number column)
  (let* ((starts (%line-starts document))
         (start (%line-start starts line-number))
         (end (%line-end-index starts line-number))
         (remaining column))
    (loop for index from start below end
          for node = (doc:document-node-at document index)
          do (case (doc:node-kind node)
               (:text
                (let ((text (doc:node-text node)))
                  (if (< remaining (length text))
                      (return (char text remaining))
                      (decf remaining (length text)))))
               (:inline-object
                (if (zerop remaining)
                    (return (doc:node-object node))
                    (decf remaining))))
          finally (return nil))))

(defmethod edit:buffer-boundary-error-p ((condition document-cursor-boundary-error))
  (declare (ignore condition))
  t)

;;; ---------------------------------------------------------------------------
;;; 移动
;;; ---------------------------------------------------------------------------

(defmethod edit:move-cursor-to-line ((cursor document-cursor) (line integer)
                                     &optional (position 0))
  (let* ((document (document-cursor-document cursor))
         (line-count (text-document-line-count document)))
    (unless (<= 0 line (1- line-count))
      (error 'document-cursor-range-error :line line :column position))
    (let ((column (case position
                    (:start 0)
                    (:end (edit:buffer-line-width document line))
                    (t position))))
      (unless (<= 0 column (edit:buffer-line-width document line))
        (error 'document-cursor-range-error :line line :column column))
      (setf (document-cursor-position cursor)
            (text-document-position document line column)))
    (document-cursor-position cursor)))

(defmethod edit:move-cursor-to-line ((cursor document-cursor) (line (eql :first))
                                     &optional (position 0))
  (edit:move-cursor-to-line cursor 0 position))

(defmethod edit:move-cursor-to-line ((cursor document-cursor) (line (eql :last))
                                     &optional (position 0))
  (edit:move-cursor-to-line
   cursor (1- (edit:buffer-line-count (document-cursor-document cursor))) position))

(defmethod edit:clone-cursor ((cursor document-cursor)
                              &rest initargs
                              &key (class (class-of cursor))
                              &allow-other-keys)
  "复制位置（location 是值快照），不复制 anchor/marks；detached 也照样复制。"
  (declare (ignore initargs))
  (let ((clone (make-instance class)))
    (setf (eikonal.focus:cursor-location clone)
          (eikonal.focus:cursor-location cursor))
    clone))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
