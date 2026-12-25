;;; check-surface-accept.lisp --- CG2.1 (CG1.5): CLIM ACCEPT from a surface presentation.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-surface-accept.lisp
;;;
;;; CG1.5 closed with the private presentation-accept loop; CG2.1 deleted it and
;;; routed M-x node arguments through CLIM ACCEPT.  This probe runs ACCEPT on the
;;; real frame while a real SDL click (SDL_PushEvent, native coordinates) lands on
;;; a recorded block presentation.  Expected: ACCEPT returns that presentation's handle.  A click
;;; on a text presentation must NOT satisfy a BLOCK accept; C-g (the ESA abort
;;; gesture) cancels and the command loop keeps working afterwards.
;;;
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *accept-started* nil)
(defvar *accept-result* nil)
(defvar *accept-error* nil)
(defvar *ping* nil)
(defvar *argument-started* nil)
(defvar *argument-result* nil)
(defvar *argument-error* nil)
(defvar *block-native* nil)
(defvar *text-native* nil)

(defparameter *doc* (format nil "/tmp/eikonal-surface-accept-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# Accept from surface~%~%```lisp~%(+ 1 2)~%```~%~%plain text after the block~%"))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-sdl-button (pane type x y state &key (button 1))
  (declare (ignore state))
  (let ((mirror (or (eikonal.clim:sheet-direct-mirror pane)
                    (eikonal.clim:sheet-direct-mirror
                     (eikonal.clim:frame-top-level-sheet
                      (eikonal.clim:pane-frame pane))))))
    (ecase type
      (:mousemotion
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-MOTION-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror x y))
      ((:mousebuttondown :mousebuttonup)
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-BUTTON-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror type x y :button button)))))

(defun native-point (pane record &key (dx 0) (dy 0) border)
  "Record centre in native coordinates.  With BORDER, use the top-left corner
inside the record: the block presentation is behind the smaller text-run
presentations, so the border is the only reliable block hit."
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* record)
    (multiple-value-bind (nx ny)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation pane)
         (if border (+ x1 2) (round (+ x1 x2) 2))
         (if border (+ y1 2) (round (+ y1 y2) 2)))
      (values (+ nx dx) (+ ny dy)))))

(defun click-native (pane x y &key (button 1))
  (push-sdl-button pane :mousemotion x y 0 :button button)
  (push-sdl-button pane :mousebuttondown x y 1 :button button)
  (push-sdl-button pane :mousebuttonup x y 0 :button button))

(defun push-abort-key ()
  "Push C-g (the ESA abort gesture) as a real SDL key event.
LCTRLMOD is #x40."
  (let* ((pane (eikonal.editor.api:editor-window *frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror pane)
                     (eikonal.clim:sheet-direct-mirror
                      (eikonal.clim:frame-top-level-sheet
                       (eikonal.clim:pane-frame pane))))))
    (funcall (or (eikonal.editor.platform::%sdl-backend-function
                  "PUSH-KEY-EVENT" mirror)
                 (error "This image has no SDL input backend."))
             mirror :scancode-g :modifier #x40)))

(cl:in-package #:eikonal.editor.base)

(defun probe-block-presentation-p (record)
  (when (typep record 'eikonal.clim:presentation)
    (eikonal.clim:presentation-subtypep
     (eikonal.clim:presentation-type record)
     'eikonal.presentation.types:block)))

(defun probe-text-presentation-p (record)
  (when (typep record 'eikonal.clim:presentation)
    (eikonal.clim:presentation-subtypep
     (eikonal.clim:presentation-type record)
     'eikonal.presentation.types:text-run)))

(defun probe-find-presentations (pane)
  "Pick a block and a text presentation that is NOT inside any block.

The scene path presents code-block lines as text boxes too; clicking one of
those correctly lets a BLOCK accept find the enclosing block, so the text-click
case must use a paragraph outside every block (2026-12-09)."
  (let ((blocks '()) (texts '()))
    (eikonal.clim:map-over-output-records
     (lambda (record)
       (multiple-value-bind (x1 y1 x2 y2)
           (eikonal.clim:bounding-rectangle* record)
         (cond ((probe-block-presentation-p record)
                (push (list record x1 y1 x2 y2) blocks))
               ((probe-text-presentation-p record)
                (push (list record x1 y1 x2 y2) texts)))))
     (eikonal.clim:stream-output-history pane))
    (let* ((block-row (first blocks))
           (block (first block-row))
           (text
             (first
              (remove-if
               (lambda (row)
                 (destructuring-bind (record x1 y1 x2 y2) row
                   (declare (ignore record))
                   (let ((cx (/ (+ x1 x2) 2))
                         (cy (/ (+ y1 y2) 2)))
                     (some (lambda (other)
                             (destructuring-bind (other-record bx1 by1 bx2 by2) other
                               (declare (ignore other-record))
                               (and (<= bx1 cx bx2) (<= by1 cy by2))))
                           blocks))))
               texts))))
      (values block (first text)))))

(eikonal.editor.base:define-internal-command (com-probe-ping
                                              :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*ping* t))

(eikonal.editor.base:define-internal-command (com-probe-read-block-argument
                                              :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*argument-started* nil
        cl-user::*argument-result* nil
        cl-user::*argument-error* nil)
  (handler-case
      (progn
        (setf cl-user::*argument-started* t)
        (multiple-value-bind (value cancelled available)
            (eikonal.editor.surface:read-presentation-argument
             eikonal.clim:*application-frame*
             'eikonal.presentation.types:block "Block")
          (setf cl-user::*argument-result* (list value cancelled available))))
    (error (condition)
      (setf cl-user::*argument-error* condition))))

(eikonal.editor.base:define-internal-command (com-probe-accept-setup
                                              :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*block-native* nil
        cl-user::*text-native* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame))
               )
          ;; CG3.2: every surface is record-only; no scene branch.
          (eikonal.editor.surface:document-surface-refresh frame)
          (multiple-value-bind (block text) (probe-find-presentations pane)
            (when block
              (multiple-value-bind (nx ny)
                  (cl-user::native-point pane block :border t)
                (setf cl-user::*block-native* (list nx ny))))
            (when text
              (multiple-value-bind (nx ny) (cl-user::native-point pane text)
                (setf cl-user::*text-native* (list nx ny)))))))
    (error (condition)
      (setf cl-user::*accept-error* condition))))

(eikonal.editor.base:define-internal-command (com-probe-accept-block
                                              :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*accept-started* nil
        cl-user::*accept-result* nil
        cl-user::*accept-error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (stream (eikonal.clim:frame-standard-input frame)))
        (setf cl-user::*accept-started* t)
        (multiple-value-bind (object type)
            (eikonal.clim:accept 'eikonal.presentation.types:block
                                 :stream stream :prompt "Block: ")
          (setf cl-user::*accept-result* (list object type))))
    (error (condition)
      (setf cl-user::*accept-error* condition))))
(cl:in-package #:cl-user)

(defun probe-edit-at-end ()
  "RD8: perform a real content edit at the document end on the frame thread.

The command-boundary full redisplay is deliberately not involved here: the
insertion command's own after-edit tail paints the changed band, leaving the
retained output history (and its presentation handles) stale.  The following
ACCEPT click then proves that hit-testing/history rebuilding still resolves the
block presentation."
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((eikonal.clim:*application-frame* *frame*)
            (pane (eikonal.editor.api:editor-window *frame*))
            (session (eikonal.editor.api:document-surface-session pane))
            (document (eikonal.editor.api:session-document session))
            (end (eikonal.editor.api:document-end-position document)))
       (eikonal.editor.api:session-edit session :insert-text
         :range (eikonal.editor.api:make-document-range end end)
         :nodes "z")
       (eikonal.editor.surface:document-surface-edit-finished pane)))
   :seconds 10))

(defun run-accept-case (target-kind &key (expect-cancel nil))
  "Run COM-PROBE-ACCEPT-BLOCK, click TARGET-KIND (:block/:text/:none), then ESC."
  (setf *accept-started* nil *accept-result* nil *accept-error* nil)
  (eikonal.clim:execute-frame-command *frame*
                                     '(eikonal.editor.base::com-probe-accept-block))
  (unless (wait-until (lambda () *accept-started*) :seconds 5)
    (check "accept 在 frame 线程开始" nil
           (format nil "command never reached accept (error=~s)"
                   (and *accept-error* (type-of *accept-error*))))
    (return-from run-accept-case nil))
  ;; The command computes the native coordinates; read them only after it ran.
  (let ((click-target (ecase target-kind
                        (:block *block-native*)
                        (:text *text-native*)
                        (:none nil))))
    (when click-target
      (click-native (eikonal.editor.api:editor-window *frame*)
                    (first click-target) (second click-target))
      (sleep 0.3)))
  ;; Always ESC after the click when no result arrived, so a mismatch cannot
  ;; leave the frame blocked in the next ACCEPT.
  (unless (or *accept-result* *accept-error*)
    (push-abort-key)
    (sleep 0.2))
  (wait-until (lambda () (or *accept-result* *accept-error*)) :seconds 5)
  (values *accept-result* *accept-error*))

(defun block-handle-p (object)
  (and object
       (eikonal.presentation:presentation-handle-p object)
       (member (eikonal.presentation:presentation-handle-kind object)
               '(:block :code-block :heading :quote :list-item))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal surface accept probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))))
       (check "frame 有独立进程（execute-frame-command 才会排队）"
              (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
              (format nil "~s" (eikonal.clim:frame-process *frame*)))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-accept-setup))
       (check (format nil "record 路径找到 block/text presentation"
                      (uiop:getenv "EIKONAL_PROBE_SCENE"))
              (wait-until (lambda () (and *block-native* *text-native*)) :seconds 8)
              (format nil "block=~s text=~s" *block-native* *text-native*))
       ;; RD8.1：先做一次真实内容编辑（在文末插字符），让行带重画把 output
       ;; history 变旧；再验证 presentation accept 仍能从块 presentation 取到块。
       (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
       (let ((before-band eikonal.editor.surface:*document-surface-band-repaint-count*)
             (before-full eikonal.editor.surface:*document-surface-refresh-count*))
         (probe-edit-at-end)
         (let ((after-band eikonal.editor.surface:*document-surface-band-repaint-count*)
               (after-full eikonal.editor.surface:*document-surface-refresh-count*))
           (check "RD8 行带编辑完成（不改整窗 refresh）"
                  (and (> after-band before-band)
                       (= after-full before-full))
                  (format nil "band ~d→~d full ~d→~d"
                          before-band after-band before-full after-full))))
       ;; 第一例：accept block，点 block presentation。
       (multiple-value-bind (result error)
           (run-accept-case :block)
         (check "block presentation 的 SDL 点击满足 ACCEPT"
                (and (null error) result (block-handle-p (first result)))
                (format nil "valid=~s debug=~s native=~s"
                        (and result
                             (eikonal.presentation:presentation-handle-valid-p
                              (first result)))
                        (and result
                             (let* ((h (first result))
                                    (d (eikonal.presentation:presentation-handle-document h))
                                    (path (eikonal.presentation:presentation-handle-path h)))
                               (list :rev (eikonal.presentation:presentation-handle-revision h)
                                     :epoch (eikonal.document:document-edit-epoch d)
                                     :kind (eikonal.presentation:presentation-handle-kind h)
                                     :node (ignore-errors
                                            (eikonal.presentation:node-presentation-kind
                                             (eikonal.document:document-node-at-path d path))))))
                        *block-native*)))
       (setf *ping* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ping))
       (check "第一例之后命令循环仍可执行命令"
              (wait-until (lambda () *ping*) :seconds 3))
       ;; 第二例：accept block，点 text presentation 不应返回。
       ;; ESC 取消目前仍会让 frame 卡在 accept（见 CG2 结果），这一例只验证
       ;; “text 不能满足 BLOCK accept”，不把取消当作已验收。
       (multiple-value-bind (result error)
           (run-accept-case :text :expect-cancel t)
         (check "text 点击不满足 BLOCK accept"
                (and (null error) (null result))
                (format nil "result=~s error=~s" *accept-result*
                        (and error (type-of error)))))
       ;; 第三例：不点击，C-g 取消；取消后命令循环必须还能执行命令。
       (multiple-value-bind (result error)
           (run-accept-case :none :expect-cancel t)
         (check "不点击时 C-g 取消 accept"
                (and (null error) (null result))
                (format nil "result=~s error=~s" *accept-result*
                        (and error (type-of error)))))
       (setf *ping* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ping))
       (check "取消之后命令循环仍可执行命令"
              (wait-until (lambda () *ping*) :seconds 3))
       ;; 第四例：M-x 的 presentation 参数走同一条 CLIM ACCEPT。
       (setf *argument-started* nil *argument-result* nil *argument-error* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-read-block-argument))
       (check "M-x 参数读取进入 ACCEPT"
              (wait-until (lambda () *argument-started*) :seconds 5))
       (when *block-native*
         (click-native (eikonal.editor.api:editor-window *frame*)
                       (first *block-native*) (second *block-native*)))
       (wait-until (lambda () (or *argument-result* *argument-error*)) :seconds 5)
       (check "M-x 块参数经 CLIM accept 返回块节点"
              (and (null *argument-error*) *argument-result*
                   (null (second *argument-result*))
                   (third *argument-result*)
                   (eq (eikonal.document:node-kind (first *argument-result*)) :block))
              (format nil "result=~s error=~s" *argument-result*
                      (and *argument-error* (princ-to-string *argument-error*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ surface accept：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SURFACE-ACCEPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SURFACE-ACCEPT-FAILED~%") (uiop:quit 1)))
