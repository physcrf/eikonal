;;; check-clim-overlay-shell.lisp --- CL2.1 shell lifecycle in an offscreen frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-overlay-shell.lisp
;;;
;;; Verifies placement in parent coordinates, timeout, focus restore, z-order,
;;; Escape dismissal, and reposition after an anchor/parent resize.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-overlay-probe-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame overlay-probe-frame ()
  ()
  (:geometry :width 640 :height 480)
  (:panes (host :overlay-pane))
  (:layouts (default host)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun probe-check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun close-rectangle-p (actual expected)
  (and (= (length actual) 4)
       (= (length expected) 4)
       (every (lambda (a e)
                (and (numberp a) (numberp e)
                     (< (abs (- a e)) 0.01)))
              actual expected)))

(defun shell-position-in-parent (shell parent)
  (multiple-value-list
   (eikonal.clim:bounding-rectangle*
    (eikonal.clim:transform-region
     (eikonal.clim:sheet-delta-transformation shell parent)
     (eikonal.clim:sheet-region shell)))))

(defun make-probe-content (width height)
  (make-instance 'eikonal.clim:application-pane
                 :width width :height height
                 :background eikonal.clim:+gray80+))

(defun make-pointer-press (sheet)
  (make-instance 'eikonal.clim:pointer-button-press-event
                 :sheet sheet :x 10 :y 10
                 :button eikonal.clim:+pointer-left-button+))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *shell* nil)
(defvar *shown-p* nil)
(defvar *done* nil)
(defvar *closed* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command (com-probe-show :command-table overlay-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (shell (make-instance 'eikonal.clim:overlay-shell
                                   :contents (list (make-probe-content 200 100))
                                   :anchor :top-right
                                   :preferred-direction :below
                                   :align :end
                                   :timeout 0.3
                                   :focus-p t
                                   :on-close
                                   (lambda (shell)
                                     (declare (ignore shell))
                                     (setf cl-user::*closed* t)))))
        (cl-user::probe-check "父窗格已 graft 且尺寸正确"
                              (and (eikonal.clim:sheet-grafted-p host)
                                   (close-rectangle-p
                                    (multiple-value-list
                                     (eikonal.clim:bounding-rectangle* host))
                                    '(0 0 640 480)))
                              (format nil "~s"
                                      (multiple-value-list
                                       (eikonal.clim:bounding-rectangle* host))))
        (eikonal.clim:activate-sheet-input-focus host)
        (setf cl-user::*shell* shell)
        (eikonal.clim:show-overlay-shell shell host)
        (setf cl-user::*shown-p* t)
        (cl-user::probe-check "show 后 active、父窗格和 graft 正确"
                              (and (eikonal.clim:overlay-shell-active-p shell)
                                   (eq (eikonal.clim:sheet-parent shell) host)
                                   (eikonal.clim:sheet-grafted-p shell))
                              (format nil "active=~s parent=~s"
                                      (eikonal.clim:overlay-shell-active-p shell)
                                      (eikonal.clim:sheet-parent shell)))
        (cl-user::probe-check "右上角锚点按 align :end/margin 定位"
                              (close-rectangle-p
                               (cl-user::shell-position-in-parent shell host)
                               '(432 8 632 108))
                              (format nil "~s"
                                      (cl-user::shell-position-in-parent
                                       shell host)))
        (cl-user::probe-check "show 时取得键盘焦点"
                              (eq (eikonal.clim:current-input-focus frame) shell)
                              (format nil "~s"
                                      (eikonal.clim:current-input-focus frame)))
        (setf cl-user::*done* nil))
    (error (condition) (setf cl-user::*error* condition))))

(eikonal.clim:define-command (com-probe-after :command-table overlay-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (shell cl-user::*shell*))
        (cl-user::probe-check "超时后 shell 已关闭且 parent 已摘除"
                              (and (not (eikonal.clim:overlay-shell-active-p shell))
                                   (null (eikonal.clim:sheet-parent shell)))
                              (format nil "active=~s parent=~s"
                                      (eikonal.clim:overlay-shell-active-p shell)
                                      (eikonal.clim:sheet-parent shell)))
        (cl-user::probe-check "超时关闭触发 on-close"
                              (not (null cl-user::*closed*)))
        (cl-user::probe-check "焦点回退到 show 前的窗格"
                              (eq (eikonal.clim:current-input-focus frame) host)
                              (format nil "~s"
                                      (eikonal.clim:current-input-focus frame)))
        ;; Multiple layers: the second shown shell is raised to the front.
        (let* ((first (make-instance 'eikonal.clim:overlay-shell
                                     :contents (list
                                                (cl-user::make-probe-content 150 70))
                                     :anchor :top-left))
               (second (make-instance 'eikonal.clim:overlay-shell
                                      :contents (list
                                                 (cl-user::make-probe-content 120 60))
                                      :anchor :bottom-right
                                      :preferred-direction :above
                                      :align :end)))
          (eikonal.clim:show-overlay-shell first host)
          (eikonal.clim:show-overlay-shell second host)
          (cl-user::probe-check "多层同时存在且都能定位"
                                (and (eikonal.clim:overlay-shell-active-p first)
                                     (eikonal.clim:overlay-shell-active-p second)
                                     (eq (eikonal.clim:sheet-parent first) host)
                                     (eq (eikonal.clim:sheet-parent second) host)))
          (cl-user::probe-check "后显示的 shell 在 host 子表首位（z-order）"
                                (eq (first (eikonal.clim:sheet-children host))
                                    second))
          (eikonal.clim:hide-overlay-shell first)
          (cl-user::probe-check "隐藏下层不影响上层"
                                (and (eikonal.clim:overlay-shell-active-p second)
                                     (null (eikonal.clim:sheet-parent first))))
          (eikonal.clim:hide-overlay-shell second))
        ;; Escape closes the focused shell through HANDLE-EVENT.
        (let* ((escape-shell (make-instance 'eikonal.clim:overlay-shell
                                            :contents (list
                                                       (cl-user::make-probe-content
                                                        120 60))
                                            :anchor :top-left)))
          (eikonal.clim:show-overlay-shell escape-shell host)
          (let ((event (make-instance 'eikonal.clim:key-press-event
                                      :sheet escape-shell :x 0 :y 0
                                      :key-name :escape
                                      :key-character #\Escape)))
            (eikonal.clim:handle-event escape-shell event))
          (cl-user::probe-check "Escape 关闭 shell"
                                (and (not (eikonal.clim:overlay-shell-active-p
                                           escape-shell))
                                     (null (eikonal.clim:sheet-parent
                                            escape-shell)))))
        ;; A click on the scrim is outside the shell: dismiss it.
        (let* ((click-shell (make-instance 'eikonal.clim:overlay-shell
                                           :contents (list
                                                      (cl-user::make-probe-content
                                                       140 70))
                                           :anchor :top-left)))
          (eikonal.clim:show-overlay-shell click-shell host)
          (let ((scrim (eikonal.clim.internals::overlay-shell-scrim
                        click-shell)))
            (cl-user::probe-check "close-on-outside-click 建立全父区 scrim"
                                  (and scrim
                                       (eq (eikonal.clim:sheet-parent scrim) host)
                                       (close-rectangle-p
                                        (cl-user::shell-position-in-parent
                                         scrim host)
                                        '(0 0 640 480)))
                                  (format nil "~s"
                                          (and scrim
                                               (cl-user::shell-position-in-parent
                                                scrim host))))
            (cl-user::probe-check "scrim 在 shell 之下（子表顺序）"
                                  (and (eq (first (eikonal.clim:sheet-children
                                                   host))
                                           click-shell)
                                       (eq (second (eikonal.clim:sheet-children
                                                    host))
                                           scrim)))
            (eikonal.clim:handle-event scrim (cl-user::make-pointer-press scrim))
            (cl-user::probe-check "点击 scrim 关闭 shell 并摘除 scrim"
                                  (and (not (eikonal.clim:overlay-shell-active-p
                                             click-shell))
                                       (null (eikonal.clim:sheet-parent
                                              click-shell))
                                       (null (eikonal.clim:sheet-parent
                                              scrim))))))
        ;; Blocking without dismissal: the scrim swallows the press.
        (let* ((block-shell (make-instance 'eikonal.clim:overlay-shell
                                           :contents (list
                                                      (cl-user::make-probe-content
                                                       140 70))
                                           :anchor :top-left
                                           :blocking-p t
                                           :close-on-outside-click-p nil)))
          (eikonal.clim:show-overlay-shell block-shell host)
          (let ((scrim (eikonal.clim.internals::overlay-shell-scrim
                        block-shell)))
            (cl-user::probe-check "blocking-p 也建立 scrim"
                                  (and scrim
                                       (eq (eikonal.clim:sheet-parent scrim) host)))
            (let ((handled (eikonal.clim:handle-event
                            scrim (cl-user::make-pointer-press scrim))))
              (cl-user::probe-check "blocking scrim 吞掉点击且不关闭"
                                    (and handled
                                         (eikonal.clim:overlay-shell-active-p
                                          block-shell)
                                         (eq (eikonal.clim:sheet-parent scrim)
                                             host))))
            (eikonal.clim:hide-overlay-shell block-shell)))
        ;; Reposition when a sheet anchor moves.
        (let* ((anchor (make-instance 'eikonal.clim:application-pane
                                      :width 80 :height 30
                                      :background eikonal.clim:+gray60+))
               (anchored (make-instance 'eikonal.clim:overlay-shell
                                        :contents
                                        (list (cl-user::make-probe-content 200 100))
                                        :anchor anchor
                                        :preferred-direction :below)))
          (eikonal.clim:sheet-adopt-child host anchor)
          (eikonal.clim:resize-sheet anchor 80 30)
          (eikonal.clim:move-sheet anchor 100 100)
          (eikonal.clim:show-overlay-shell anchored host)
          (cl-user::probe-check "sheet 锚点跟随到 (100 100)"
                                (close-rectangle-p
                                 (cl-user::shell-position-in-parent anchored host)
                                 '(100 138 300 238))
                                (format nil "~s"
                                        (cl-user::shell-position-in-parent
                                         anchored host)))
          (eikonal.clim:move-sheet anchor 300 200)
          (multiple-value-bind (x y direction fits)
              (eikonal.clim:reposition-overlay-shell anchored)
            (cl-user::probe-check "锚点移动后 reposition 重新定位"
                                  (and (= x 300) (= y 238)
                                       (eq direction :below) fits)
                                  (format nil "~s ~s ~s ~s"
                                          x y direction fits)))
          (eikonal.clim:hide-overlay-shell anchored))
        ;; A nested host simulates a parent/window resize.
        (let* ((subhost (make-instance 'eikonal.clim:overlay-pane))
               (resize-shell (make-instance 'eikonal.clim:overlay-shell
                                            :contents
                                            (list (cl-user::make-probe-content
                                                   200 100))
                                            :anchor :top-right
                                            :preferred-direction :below
                                            :align :end)))
          (eikonal.clim:sheet-adopt-child host subhost)
          (eikonal.clim:resize-sheet subhost 400 300)
          (eikonal.clim:move-sheet subhost 20 20)
          (eikonal.clim:show-overlay-shell resize-shell subhost)
          (cl-user::probe-check "子宿主 400 宽时右上角位置正确"
                                (close-rectangle-p
                                 (cl-user::shell-position-in-parent
                                  resize-shell subhost)
                                 '(192 8 392 108))
                                (format nil "~s"
                                        (cl-user::shell-position-in-parent
                                         resize-shell subhost)))
          (eikonal.clim:resize-sheet subhost 500 350)
          (cl-user::probe-check "父窗格 resize 自动重定位 overlay shell"
                                (close-rectangle-p
                                 (cl-user::shell-position-in-parent
                                  resize-shell subhost)
                                 '(292 8 492 108))
                                (format nil "~s"
                                        (cl-user::shell-position-in-parent
                                         resize-shell subhost)))
          (eikonal.clim:hide-overlay-shell resize-shell))
        ;; Modal subclass: centered, with a non-transparent blocking scrim.
        (let* ((modal (make-instance 'eikonal.clim:modal-shell
                                     :contents
                                     (list (cl-user::make-probe-content
                                            200 100)))))
          (eikonal.clim:show-overlay-shell modal host)
          (cl-user::probe-check "modal-shell 居中定位"
                                (close-rectangle-p
                                 (cl-user::shell-position-in-parent modal host)
                                 '(220 190 420 290))
                                (format nil "~s"
                                        (cl-user::shell-position-in-parent
                                         modal host)))
          (let ((scrim (eikonal.clim.internals::overlay-shell-scrim modal)))
            (cl-user::probe-check "modal-shell 建立带墨色的 scrim"
                                  (and scrim
                                       (eq (eikonal.clim:sheet-parent scrim) host)
                                       (not (eq
                                             (eikonal.clim.internals::overlay-scrim-ink
                                              scrim)
                                             eikonal.clim:+transparent-ink+))))
            (eikonal.clim:handle-event
             scrim (cl-user::make-pointer-press scrim))
            (cl-user::probe-check "modal scrim 吞点击且保持打开"
                                  (eikonal.clim:overlay-shell-active-p modal))
            (eikonal.clim:hide-overlay-shell modal)
            (cl-user::probe-check "modal 隐藏后 scrim 也摘除"
                                  (null (eikonal.clim:sheet-parent scrim)))))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'overlay-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "overlay shell probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)

(eikonal.clim:execute-frame-command *frame* '(com-probe-show))
(wait-until (lambda () (or *shown-p* *error*)) :seconds 30)
(wait-until (lambda ()
              (or *error*
                  (and *shell*
                       (not (eikonal.clim:overlay-shell-active-p *shell*)))))
            :seconds 30)
(eikonal.clim:execute-frame-command *frame* '(com-probe-after))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ OVERLAY-SHELL：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
