;;; DOCUMENT-SITE：vendored `edit:site` 在 document cursor 上的可写投影（UC1.4）。
;;;
;;; 设计（UC1 §0.6/§0.8 D-SITE）：
;;;   - site 的 POINT 就是 view 的 live cursor（换绑，不复制位置）；
;;;   - site 的 MARK 是一个**可写代理** cursor：它的 location 读写目标 cursor 的
;;;     ANCHOR，`mark-active-p` 读写 `selection-active-p`，`preferred-column` 读写
;;;     `cursor-goal`；mark-stack 仍是 site 自己的 ring（存 clone 快照）。
;;;
;;; 于是 vendored marking.lisp 的 `rotatef (cursor-location point)
;;; (cursor-location mark)`、`mark-object` 的 `move-cursor-to-line mark`、
;;; `pop-mark` 都不用改；site 不是只读视图（只读视图会与 marking 冲突）。
;;;
;;; 一个 view/session 一个 document-site（session 懒建），buffer 的
;;; `text-buffer-site` 只服务 headless/后台 —— GUI 不再经它读 caret/mark/goal。
(cl:in-package #:eikonal.buffer)

;;; ---------------------------------------------------------------------------
;;; mark 代理
;;; ---------------------------------------------------------------------------

(defclass document-mark-cursor (document-cursor)
  ((target :initarg :target :reader document-mark-cursor-target))
  (:documentation
   "A cursor whose location is another cursor's ANCHOR.

MARKING.LISP 直接改 mark cursor 的位置（`move-cursor-to-line`、
`exchange-point-and-mark` 的 `rotatef`）；代理让这些写点落回目标 cursor 的
anchor，不产生第二份选区状态。
"))

(defmethod eikonal.focus:cursor-location ((cursor document-mark-cursor))
  (let* ((target (document-mark-cursor-target cursor))
         (location (eikonal.focus:cursor-location target))
         (anchor (eikonal.focus:cursor-anchor target)))
    (when (and location anchor)
      (eikonal.focus:make-location
       :navigable (eikonal.focus:location-navigable location)
       :position anchor
       :revision (eikonal.focus:location-revision location)))))

(defmethod (setf eikonal.focus:cursor-location) (value (cursor document-mark-cursor))
  (let ((target (document-mark-cursor-target cursor)))
    (setf (eikonal.focus:cursor-anchor target)
          (and value (eikonal.focus:location-position value)))
    value))

(defmethod edit:clone-cursor ((cursor document-mark-cursor)
                              &rest initargs
                              &key &allow-other-keys)
  "Clone 是位置快照（plain document-cursor），不共享目标 cursor 的 anchor。"
  (declare (ignore initargs))
  (let ((document (document-cursor-document cursor))
        (position (document-cursor-position cursor)))
    (if (and document position)
        (make-document-cursor document position)
        (make-instance 'document-cursor))))

;;; ---------------------------------------------------------------------------
;;; document-site
;;; ---------------------------------------------------------------------------

(defclass document-site (edit:site)
  ((%mark-cursor :initform nil :accessor %document-site-mark-cursor))
  (:documentation
   "EDIT:SITE over a live DOCUMENT-CURSOR.

POINT 是目标 cursor 本身（不复制）；MARK 是 `document-mark-cursor` 代理；
MARK-ACTIVE-P / PREFERRED-COLUMN / MARK-STACK 全部投影到 cursor 状态或留在 site
自己的 ring 里。GUI 每个 view 一个；buffer 的主 site 只给 headless 用。
"))

(defun make-document-site (cursor &key (buffer nil))
  "在 live CURSOR 上造一个 document-site；BUFFER 只为旧调用方保留。"
  (declare (ignore buffer))
  (check-type cursor eikonal.focus:text-cursor)
  (make-instance 'document-site :point cursor))

(defun document-site-cursor (site)
  "SITE 的 live cursor（site 的 POINT）。"
  (check-type site document-site)
  (edit:point site))

(defmethod (setf edit:point) (value (site document-site))
  "换绑 point：mark 代理跟着换目标，mark ring 保留在 site 上。"
  (setf (%document-site-mark-cursor site) nil)
  (call-next-method))

(defmethod edit:mark ((site document-site))
  (let* ((point (edit:point site))
         (anchor (eikonal.focus:cursor-anchor point)))
    (when anchor
      (or (%document-site-mark-cursor site)
          (setf (%document-site-mark-cursor site)
                (make-instance 'document-mark-cursor :target point))))))

(defmethod (setf edit:mark) (value (site document-site))
  "写 mark = 写目标 cursor 的 ANCHOR；NIL 同时关掉选区。"
  (let ((point (edit:point site)))
    (cond
      ((null value)
       (setf (eikonal.focus:cursor-anchor point) nil
             (eikonal.focus:cursor-selection-active-p point) nil
             (%document-site-mark-cursor site) nil)
       nil)
      (t
       ; swallow-ok: site mark 的 buffer position 转换回落；mark 仍是可选投影
       (let ((position (ignore-errors (document-cursor-position value))))
         (when position
           (setf (eikonal.focus:cursor-anchor point) position
                 (eikonal.focus:cursor-selection-active-p point) t)))
       (or (%document-site-mark-cursor site)
           (setf (%document-site-mark-cursor site)
                 (make-instance 'document-mark-cursor :target point)))))))

(defmethod edit:mark-active-p ((site document-site))
  (let ((point (edit:point site)))
    (and point (eikonal.focus:cursor-selection-active-p point))))

(defmethod (setf edit:mark-active-p) (value (site document-site))
  (let ((point (edit:point site)))
    (setf (eikonal.focus:cursor-selection-active-p point) (and value t))
    (and value t)))

(defmethod edit:preferred-column ((site document-site))
  (let ((point (edit:point site)))
    (and point (eikonal.focus:cursor-goal point))))

(defmethod (setf edit:preferred-column) (value (site document-site))
  (let ((point (edit:point site)))
    (setf (eikonal.focus:cursor-goal point) value)
    value))

(defmethod edit:set-mark ((site document-site))
  "SET-MARK：anchor = point，mark 进 ring 的是一份位置快照（不是代理对象）。"
  (let* ((point (edit:point site))
         (old-mark (edit:mark site))
         (new-mark (edit:clone-cursor point)))
    (when old-mark
      (push (edit:clone-cursor old-mark) (edit:mark-stack site)))
    (setf (edit:mark-active-p site) t
          (edit:mark site) new-mark)
    (edit:mark site)))

(defmethod edit:detach ((site document-site))
  "site 是 live view 的投影：只清选区/ring，不 detach 共享的 session cursor。"
  (let ((point (edit:point site)))
    (setf (eikonal.focus:cursor-anchor point) nil
          (eikonal.focus:cursor-selection-active-p point) nil
          (%document-site-mark-cursor site) nil)
    (setf (edit:mark-stack site) '())
    site))
