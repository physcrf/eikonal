;;; check-cursor-single-truth.lisp --- UC1.0：指针/选区唯一性的红基线。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cursor-single-truth.lisp
;;;
;;; UC1 的合同（documentation/tasks/2026-12-12-UC1-document-cursor-projection.md
;;; §0.3/§0.4/§2）：
;;;   - 文档 cursor 是 `eikonal.focus:text-cursor`，`document-cursor` 只做兼容子类；
;;;   - 同一 session 的 GUI `current-cursor` 与 `session-focus-cursor` 是同一个对象；
;;;   - `edit:point` 是同一个类族的 cursor（headless fallback），不是第二个类；
;;;   - 选区只有一个写者：cursor 的 anchor/active；view state 不再存 range/mark；
;;;   - goal 归 cursor；projection/hit-test 走 focus 协议（`document-focus-view`）。
;;;
;;; 这是 **UC1.0 的红基线**：断言按最终合同写，修完 UC1.2/1.3/1.4/1.6 后才应全绿。
;;; 旧实现上每一条“红”都是分叉本身；不要为了让本探针变绿而放宽断言。
;;; 不是门禁，不进 `make test`；`@@@ ...-RED` 是预期的基线状态。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun fbound-symbol-p (name package)
  "PACKAGE 里 NAME 是 fbound 的（不要求导出，避免读错包时直接 reader error）。"
  (multiple-value-bind (symbol status) (find-symbol name package)
    (and status (fboundp symbol) symbol)))

(defun class-slot-names (class-name)
  (let ((class (find-class class-name nil)))
    (when class
      ;; 懒继承的类在第一次实例化前 CLASS-SLOTS 会报 not yet finalized。
      (ignore-errors (sb-mop:finalize-inheritance class))
      (ignore-errors
        (mapcar #'sb-mop:slot-definition-name
                (sb-mop:class-slots class))))))

(defclass probe-esclados ()
  ((pane :initarg :pane :reader probe-esclados-pane)))

(defmethod eikonal.clim.esa.frame:present-window ((esclados probe-esclados))
  "让 CURRENT-WINDOW 在探针里看见这块 surface（真命令线程里是 frame 的窗口）。"
  (probe-esclados-pane esclados))

(defun class-small-name (object)
  (let ((name (string (class-name (class-of object)))))
    (or (and (search "TEXT-CURSOR" name) "text-cursor")
        (and (search "DOCUMENT-CURSOR" name) "document-cursor")
        (and (search "TEXT-CURSOR" (string-upcase name)) "text-cursor")
        name)))

;;; ---------------------------------------------------------------------------
;;; 1. 纯层：类身份与状态所有权
;;; ---------------------------------------------------------------------------

(let ((document-cursor (find-class 'eikonal.buffer:document-cursor nil))
      (text-cursor (find-class 'eikonal.focus:text-cursor nil)))
  (check "focus:text-cursor 存在" (not (null text-cursor)))
  (check "document-cursor 是 focus:text-cursor 的子类"
         (and document-cursor text-cursor
              (subtypep 'eikonal.buffer:document-cursor
                        'eikonal.focus:text-cursor))
         (format nil "subtypep=~s"
                 (and document-cursor text-cursor
                      (subtypep 'eikonal.buffer:document-cursor
                                'eikonal.focus:text-cursor))))
  (check "document-cursor 不再自带 document 槽"
         (let ((slots (class-slot-names 'eikonal.buffer:document-cursor)))
           (and slots (not (member 'eikonal.buffer::document slots))))
         (format nil "slots=~s"
                 (class-slot-names 'eikonal.buffer:document-cursor))))

(let* ((buffer (eikonal.base:make-text-buffer-from-string "alpha beta"))
       (session (eikonal.base:make-buffer-document-session buffer)))
  (check "edit:point 是 focus:text-cursor"
         (typep (eikonal.text.editing:point buffer) 'eikonal.focus:text-cursor)
         (format nil "point=~s" (class-of (eikonal.text.editing:point buffer))))
  (check "session-focus-cursor 与 edit:point 同类"
         (eq (class-of (eikonal.base:session-focus-cursor session))
             (class-of (eikonal.text.editing:point buffer)))
         (format nil "session=~s point=~s"
                 (class-of (eikonal.base:session-focus-cursor session))
                 (class-of (eikonal.text.editing:point buffer))))
  (check "session-focus-cursor 每次都返回同一个 cursor（身份稳定）"
         (eq (eikonal.base:session-focus-cursor session)
             (eikonal.base:session-focus-cursor session)))
  (check "session cursor 的 revision 是 document-revision"
         (let* ((cursor (eikonal.base:session-focus-cursor session))
                (location (eikonal.focus:cursor-location cursor)))
           (= (eikonal.focus:location-revision location)
              (eikonal.document:document-revision buffer))))
  ;; 两个 session 看同一个 buffer：cursor 必须是两个对象（不是进程级单例）。
  (let* ((other (eikonal.base:make-buffer-document-session buffer))
         (first (eikonal.base:session-focus-cursor session))
         (second (eikonal.base:session-focus-cursor other)))
    (check "同一 buffer 的两个 session 各有 cursor"
           (not (eq first second)))))

;;; ---------------------------------------------------------------------------
;;; 2. 纯层：选区/goal 的状态归属
;;; ---------------------------------------------------------------------------

(let ((state-slots (class-slot-names 'eikonal.base:document-view-state)))
  (check "view state 不再有 %selection 槽"
         (and state-slots
              (not (member 'eikonal.base::%selection state-slots))))
  (check "view state 不再有 %mark 槽"
         (and state-slots
              (not (member 'eikonal.base::%mark state-slots))))
  (check "view state 不再有 %caret-cache 槽"
         (and state-slots
              (not (member 'eikonal.base::%caret-cache state-slots))))
  (check "view state 仍只有 cursor 镜像（%focus-cursor）"
         (and state-slots
              (member 'eikonal.base::%focus-cursor state-slots))))

(let* ((tree (eikonal.file-io:make-tree-document
              :nodes (list (eikonal.document:make-text-run "tree"))))
       (session (eikonal.base:make-document-session tree :backend :tree))
       (cursor (eikonal.base:session-focus-cursor session)))
  (check "tree session cursor 可打印且能取行/列（不因 text-document 专有方法报错）"
         (and (stringp (princ-to-string cursor))
              (integerp (eikonal.text.editing:cursor-line-number cursor))
              (integerp (eikonal.text.editing:cursor-column cursor)))
         (format nil "~a" cursor)))

(check "cursor 有 selection-active-p"
       (fbound-symbol-p "SELECTION-ACTIVE-P" "EIKONAL.FOCUS"))
(check "text cursor 有 goal"
       (or (fbound-symbol-p "CURSOR-GOAL" "EIKONAL.FOCUS")
           (fbound-symbol-p "GOAL" "EIKONAL.FOCUS")))
(check "document-site 存在（mark/goal 的可写代理或 per-view 实体）"
       (or (find-class (find-symbol "DOCUMENT-SITE" "EIKONAL.BUFFER") nil)
           (fbound-symbol-p "DOCUMENT-SITE" "EIKONAL.BUFFER")))

;;; ---------------------------------------------------------------------------
;;; 3. GUI：current-cursor 与 session cursor 是同一对象
;;; ---------------------------------------------------------------------------

(handler-case
    (let* ((buffer (eikonal.base:make-text-buffer-from-string
                    (format nil "alpha~%beta~%")))
           (session (eikonal.base:make-buffer-document-session buffer))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "cursor single truth")))
      (unwind-protect
           (progn
             (check "surface 就绪"
                    (loop repeat 100
                          for pane = (eikonal.editor.base::document-editor-editor-pane
                                      frame)
                          when (and pane
                                    (eikonal.editor.surface:document-surface-layout
                                     pane))
                            return t
                          do (sleep 0.02)))
             (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                    (session (eikonal.editor.surface:document-surface-session pane))
                    ;; CURRENT-WINDOW 读 frame 线程的 *ESCLADOS-INSTANCE*；探针在
                    ;; 主线程，绑一个只回答 PRESENT-WINDOW 的替身。
                    (eikonal.clim.esa.frame::*esclados-instance*
                     (make-instance 'probe-esclados :pane pane))
                    (current (eikonal.editor.base::current-cursor))
                    (expected (eikonal.base:session-focus-cursor session)))
               (check "GUI current-cursor 与 session-focus-cursor 是同一个对象"
                      (eq current expected)
                      (format nil "current=~s expected=~s" current expected))))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2)))
  (error (condition)
    (check "GUI 光标的同一性检查能跑" nil (format nil "~a" condition))))

;;; ---------------------------------------------------------------------------
;;; 4. GUI：投影/命中走 focus 协议
;;; ---------------------------------------------------------------------------

(let ((view (find-class (find-symbol "DOCUMENT-FOCUS-VIEW"
                                      "EIKONAL.EDITOR.SURFACE")
                        nil)))
  (check "document-focus-view 存在（GUI 投影宿主）" (not (null view))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "hello"))))
       (methods (and (fboundp 'eikonal.focus:navigable-hit-test)
                     (compute-applicable-methods
                      #'eikonal.focus:navigable-hit-test
                      (list document 0 0 :content)))))
  (check "navigable-hit-test 有 document 的 GUI 方法（不只默认 NIL）"
         (> (length methods) 1)
         (format nil "methods=~d" (length methods))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 光标单真探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(cond ((zerop *failures*)
       (format t "~&@@@ CURSOR-SINGLE-TRUTH-OK~%")
       (uiop:quit 0))
      (t
       ;; UC1.0 的红基线：失败是分叉清单，不是探针坏了。
       (format t "~&@@@ CURSOR-SINGLE-TRUTH-RED（UC1 基线；修完 UC1.2/1.3/1.4/1.6 应变绿）~%")
       (uiop:quit 1)))
