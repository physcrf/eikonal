;;; check-focus-binding.lisp --- UC2：binding 叶子携带 cursor/selection/goal。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-binding.lisp
;;;
;;; 纯层：binding 快照/恢复 anchor/selection-active-p/goal/marks；
;;; active path 的叶子投影（focus-manager-binding）报 context-id/cursor/策略。
;;; 离屏 editor frame：主编辑 CURRENT-BINDING 是叶子；分窗 A→B→A 恢复
;;; caret + 选区 anchor/active + goal；OS 失焦/恢复不换叶子。
;;; 这是探针，不是门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t)
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; ---------------------------------------------------------------------------
;;; 1. 纯层：binding 快照 / 恢复 + manager 叶子投影
;;; ---------------------------------------------------------------------------

(let* ((navigable (eikonal.focus:make-list-navigable
                   :labels '("a" "b" "c" "d" "e")))
       (cursor (make-instance 'eikonal.focus:text-cursor
                              :location (eikonal.focus:make-location
                                         :navigable navigable
                                         :position 1 :revision 0)))
       (anchor (eikonal.focus:make-location
                :navigable navigable :position 2 :revision 0))
       (frame (eikonal.focus:make-focus-frame))
       (manager (eikonal.focus:make-focus-manager
                 :cursor-resolver (lambda (id)
                                    (and (eq id (eikonal.focus:cursor-id cursor))
                                         cursor)))))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :root :kind :frame :command-table :frame-table
            :event-target :frame))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :pane :kind :pane :parent-id :root
            :cursor-id (eikonal.focus:cursor-id cursor)
            :location (eikonal.focus:cursor-location cursor)
            :event-target :pane :command-table :editor-table
            :binding-kind :editor))
  (eikonal.focus:focus-activate manager :pane)
  (eikonal.focus:register-cursor frame cursor)
  (setf (eikonal.focus:cursor-anchor cursor) anchor
        (eikonal.focus:cursor-selection-active-p cursor) t
        (eikonal.focus:cursor-goal cursor) '(:goal 17)
        (eikonal.focus:cursor-marks cursor) (list anchor))
  (eikonal.focus:focus-snapshot-active manager)

  ;; 叶子投影
  (let* ((binding (eikonal.focus:focus-manager-binding manager))
         (snapshot (eikonal.focus::%snapshot-binding binding)))
    (check "manager 叶子 binding 存在" (eikonal.focus:binding-p binding))
    (check "叶子 context-id 是 active pane"
           (eq :pane (eikonal.focus:binding-context-id binding)))
    (check "叶子 cursor 是 live cursor"
           (eq cursor (eikonal.focus:binding-cursor binding)))
    (check "叶子 pane/命令表来自 path"
           (and (eq :pane (eikonal.focus:binding-pane binding))
                (eq :editor-table (eikonal.focus:binding-command-table binding))
                (eq :editor (eikonal.focus:binding-kind binding))))
    (check "叶子携带位置/anchor/active/goal/marks"
           (and (eikonal.focus:location= (eikonal.focus:cursor-location cursor)
                                         (eikonal.focus:binding-snapshot-location snapshot))
                (eikonal.focus:location= anchor (eikonal.focus:binding-anchor binding))
                (eq t (eikonal.focus:binding-selection-active-p binding))
                (equal '(:goal 17) (eikonal.focus:binding-goal binding))
                (equal (list anchor) (eikonal.focus:binding-marks binding))))
    (check "快照不是 live alias"
           (progn
             (setf (eikonal.focus:cursor-anchor cursor) nil)
             (and (eikonal.focus:location= anchor
                                           (eikonal.focus:binding-snapshot-anchor snapshot))
                  (eq t (eikonal.focus:binding-snapshot-selection-active-p snapshot)))))
    ;; 从快照恢复 cursor 状态（事务回滚路径）
    (eikonal.focus::%binding-from-snapshot frame snapshot)
    (check "from/to 快照恢复 anchor/active/goal/marks"
           (and (eikonal.focus:location= anchor (eikonal.focus:cursor-anchor cursor))
                (eq t (eikonal.focus:cursor-selection-active-p cursor))
                (equal '(:goal 17) (eikonal.focus:cursor-goal cursor))
                (equal (list anchor) (eikonal.focus:cursor-marks cursor))))))

;;; activate-binding 自己产生的快照也要带状态（回归：新 binding 不该清掉刚设的选区）。
(let* ((navigable (eikonal.focus:make-list-navigable :labels '("a" "b" "c")))
       (cursor (make-instance 'eikonal.focus:text-cursor
                              :location (eikonal.focus:make-location
                                         :navigable navigable
                                         :position 1 :revision 0)))
       (anchor (eikonal.focus:make-location :navigable navigable
                                            :position 2 :revision 0))
       (frame (eikonal.focus:make-focus-frame)))
  (setf (eikonal.focus:cursor-anchor cursor) anchor
        (eikonal.focus:cursor-selection-active-p cursor) t
        (eikonal.focus:cursor-goal cursor) '(:goal 3))
  (eikonal.focus:activate-binding frame cursor
                                  :kind :editor :pane :pane-1
                                  :event-target :pane-1)
  (check "activate-binding 不清掉刚设的选区/goal"
         (and (eikonal.focus:location= anchor (eikonal.focus:cursor-anchor cursor))
              (eq t (eikonal.focus:cursor-selection-active-p cursor))
              (equal '(:goal 3) (eikonal.focus:cursor-goal cursor))))
  (let* ((plan (eikonal.focus:transition-plan
                (eikonal.focus:frame-last-transition frame)))
         (to (eikonal.focus:focus-plan-to plan)))
    (check "focus-plan 的 to 快照也带选区/goal"
           (and (eikonal.focus:location= anchor
                                         (eikonal.focus:binding-snapshot-anchor to))
                (eq t (eikonal.focus:binding-snapshot-selection-active-p to))
                (equal '(:goal 3) (eikonal.focus:binding-snapshot-goal to))))))

;;; ---------------------------------------------------------------------------
;;; 2. 离屏 editor frame：主编辑 CURRENT-BINDING + A→B→A + OS 焦点
;;; ---------------------------------------------------------------------------

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun %probe-pane-cursor (pane)
  (let ((session (and pane
                      (eikonal.editor.surface:document-surface-session pane))))
    (and session (eikonal.base:session-focus-cursor session))))

(defun %probe-pane-caret (pane)
  (let ((session (and pane
                      (eikonal.editor.surface:document-surface-session pane))))
    (and session
         (eikonal.base:view-state-caret (eikonal.base:session-view-state session)))))

(defun %probe-binding-snapshot (frame)
  (let ((binding (eikonal.focus:current-binding frame)))
    (and binding
         (list :kind (eikonal.focus:binding-kind binding)
               :context-id (eikonal.focus:binding-context-id binding)
               :pane (eikonal.focus:binding-pane binding)
               :cursor (eikonal.focus:binding-cursor binding)
               :anchor (eikonal.focus:binding-anchor binding)
               :active (eikonal.focus:binding-selection-active-p binding)
               :goal (eikonal.focus:binding-goal binding)))))

(defun %probe-set-cursor-state (pane anchor active goal)
  (let ((cursor (%probe-pane-cursor pane)))
    (setf (eikonal.focus:cursor-anchor cursor) anchor
          (eikonal.focus:cursor-selection-active-p cursor) active
          (eikonal.focus:text-cursor-goal cursor) goal)
    cursor))

(define-internal-command (com-probe-focus-binding :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (a (frame-main-surface-pane frame))
             (a-session (eikonal.editor.surface:document-surface-session a))
             (document (eikonal.base:session-document a-session))
             (gap-0 (eikonal.document:make-document-position 0 0))
             (gap-1 (or (ignore-errors
                          (eikonal.document:document-gap-next document gap-0))
                        gap-0))
             (gap-2 (or (ignore-errors
                          (eikonal.document:document-gap-next document gap-1))
                        gap-1)))
        ;; 主 pane 是 manager active；CURRENT-BINDING 必须是 editor 叶子。
        (eikonal.editor.surface:frame-focus-activate-pane frame a)
        (eikonal.base:session-set-caret a-session gap-1)
        (eikonal.editor.surface:frame-focus-activate-pane frame a)
        (let ((binding (%probe-binding-snapshot frame)))
          (setf (getf cl-user::*result* :main-binding) binding)
          (setf (getf cl-user::*result* :main-binding-ok)
                (and binding
                     (eq :editor (getf binding :kind))
                     (eq a (getf binding :context-id))
                     (eq a (getf binding :pane))
                     (eq (%probe-pane-cursor a) (getf binding :cursor)))))
        (setf (getf cl-user::*result* :current-binding-eq-session-cursor)
              (eq (%probe-pane-cursor a)
                  (eikonal.focus:binding-cursor (eikonal.focus:current-binding frame))))
        ;; A 的选区/活动标志/goal
        (%probe-set-cursor-state a gap-1 t (cons gap-1 41.0))
        (eikonal.editor.surface:frame-focus-activate-pane frame a)
        (setf (getf cl-user::*result* :expected-a-goal) (cons gap-1 41.0))
        ;; 分窗 B：新 pane 注册但不抢 active。
        (let* ((b (split-window-in-frame frame :horizontal a))
               (b-session (eikonal.editor.surface:document-surface-session b)))
          (setf (getf cl-user::*result* :b) b)
          (eikonal.editor.surface:frame-focus-activate-pane frame b)
          (eikonal.base:session-set-caret b-session gap-2)
          (%probe-set-cursor-state b gap-0 t (cons gap-0 23.0))
          (eikonal.editor.surface:frame-focus-activate-pane frame b)
          (setf (getf cl-user::*result* :expected-b-goal) (cons gap-0 23.0))
          ;; 切回 A：位置/选区/active/goal 都要恢复。
          (eikonal.editor.surface:frame-focus-activate-pane frame a)
          (let* ((a-cursor (%probe-pane-cursor a))
                 (a-caret (%probe-pane-caret a))
                 (binding (eikonal.focus:current-binding frame)))
            (setf (getf cl-user::*result* :a-caret-ok)
                  (eikonal.document:position-same-gap-p document gap-1 a-caret))
            (setf (getf cl-user::*result* :a-anchor-ok)
                  (and (eikonal.focus:cursor-anchor a-cursor)
                       (eikonal.document:position-same-gap-p
                        document gap-1 (eikonal.focus:cursor-anchor a-cursor))))
            (setf (getf cl-user::*result* :a-active)
                  (eikonal.focus:cursor-selection-active-p a-cursor))
            (setf (getf cl-user::*result* :a-goal)
                  (eikonal.focus:text-cursor-goal a-cursor))
            (setf (getf cl-user::*result* :a-binding-cursor)
                  (eikonal.focus:binding-cursor binding)))
          ;; 切回 B：B 的自己的状态。
          (eikonal.editor.surface:frame-focus-activate-pane frame b)
          (let ((b-cursor (%probe-pane-cursor b))
                (b-caret (%probe-pane-caret b)))
            (setf (getf cl-user::*result* :b-caret-ok)
                  (eikonal.document:position-same-gap-p document gap-2 b-caret))
            (setf (getf cl-user::*result* :b-goal)
                  (eikonal.focus:text-cursor-goal b-cursor)))
          ;; 失活但保留 anchor：切换往返后 active 仍 NIL。
          (eikonal.editor.surface:frame-focus-activate-pane frame a)
          (%probe-set-cursor-state a gap-1 nil (cons gap-1 41.0))
          (eikonal.editor.surface:frame-focus-activate-pane frame a)
          (eikonal.editor.surface:frame-focus-activate-pane frame b)
          (eikonal.editor.surface:frame-focus-activate-pane frame a)
          (setf (getf cl-user::*result* :inactive-active)
                (eikonal.focus:cursor-selection-active-p (%probe-pane-cursor a)))
          (setf (getf cl-user::*result* :inactive-anchor-present)
                (not (null (eikonal.focus:cursor-anchor (%probe-pane-cursor a))))))
        ;; OS 失焦/恢复：叶子与 cursor 状态不变。
        (eikonal.focus:handle-frame-focus frame :inactive)
        (let ((before (%probe-binding-snapshot frame)))
          (eikonal.focus:handle-frame-focus frame :active)
          (let ((after (%probe-binding-snapshot frame)))
            (setf (getf cl-user::*result* :os-focus-state)
                  (eikonal.focus:frame-focus-state frame))
            (setf (getf cl-user::*result* :os-focus-binding-same)
                  (and before after
                       (eq (getf before :context-id) (getf after :context-id))
                       (eq (getf before :cursor) (getf after :cursor))
                       (equal (getf before :goal) (getf after :goal))))))
        (setf (getf cl-user::*result* :done) t)
        (setf (getf cl-user::*result* :active-id)
              (eikonal.focus:focus-manager-active-id
               (eikonal.editor.surface:frame-focus-manager frame))))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "focus binding probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-focus-binding))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "focus binding 探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "主编辑 CURRENT-BINDING 是 editor 叶子"
                    (getf result :main-binding-ok)
                    (format nil "~s" (getf result :main-binding)))
             (check "binding cursor == session cursor"
                    (getf result :current-binding-eq-session-cursor))
             (check "A→B→A 恢复 caret"
                    (getf result :a-caret-ok))
             (check "A→B→A 恢复选区 anchor"
                    (getf result :a-anchor-ok))
             (check "A→B→A 恢复 active=T"
                    (eq t (getf result :a-active)))
             (check "A→B→A 恢复 goal"
                    (equal (getf result :expected-a-goal)
                           (getf result :a-goal))
                    (format nil "goal=~s" (getf result :a-goal)))
             (check "A→B→A 后 binding 指向 A 的 live cursor"
                    (eq (getf result :a-binding-cursor)
                        (eikonal.focus:binding-cursor
                         (eikonal.focus:current-binding *frame*))))
             (check "B 的 caret/goal 各自保存"
                    (and (getf result :b-caret-ok)
                         (equal (getf result :b-goal)
                                (getf result :expected-b-goal)))
                    (format nil "goal=~s" (getf result :b-goal)))
             (check "anchor 在但选区失活往返后仍失活"
                    (and (equal (getf result :inactive-active) nil)
                         (getf result :inactive-anchor-present)))
             (check "OS 失焦/恢复后 frame 仍 :active"
                    (eq :active (getf result :os-focus-state)))
             (check "OS 失焦/恢复不换叶子/cursor/goal"
                    (getf result :os-focus-binding-same))))
       (check "探针进程仍活着" (not (null *process*))))
  (when *process*
    (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 焦点 binding 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-BINDING-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-BINDING-FAILED~%")
           (uiop:quit 1)))
