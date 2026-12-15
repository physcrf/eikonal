;;; check-chat-composer-collapse.lisp --- 思考时输入卡片必须保持收起（2026-12-15）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-composer-collapse.lisp
;;;
;;; 用户：聊天面板思考的时候，输入框时隐时现，按道理应该折叠起来。
;;;
;;; 根因在 CHAT-RACK-PANE 的 ALLOCATE-SPACE：它按挂载顺序假设 SHEET-CHILDREN，但 CLIM 的
;;; SHEET-CHILDREN 是后进先出的（最新挂的排最前）。于是「转录区该拿的剩余高度」落到了输入
;;; 卡片上；实时窗格一出现，这块剩余又被挤成 0，实时窗格一收起，卡片又恢复旧高度 ——
;;; 卡片就跟着推理出没时隐时现。修法：先反成挂载顺序再分高，并重画被这次布局改高的
;;; 转录 surface（否则气泡文字会缺一截）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-composer-collapse :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (composer (eikonal.editor.chat::frame-chat-composer frame))
             (live (eikonal.editor.chat::frame-chat-live-pane frame))
             (result '()))
        (labels ((ring-present-p ()
                   (not (null (eikonal.editor.chat::chat-composer-ring-device-rect
                               composer))))
                 (snap (label &key live-shown)
                   (list label
                         :expanded (frame-chat-composer-expanded-p frame)
                         :card-height (eikonal.editor.chat::chat-composer-card-height
                                       composer)
                         :region-height (eikonal.clim:bounding-rectangle-height
                                         composer)
                         :ring (ring-present-p)
                         :live-height (and live
                                           (eikonal.clim:bounding-rectangle-height live))
                         :live-shown live-shown))
                 (set-live (shown)
                   (let ((eikonal.editor.chat::*chat-live-relayout-guard* t))
                     (eikonal.editor.chat::chat-live-set-shown frame shown))))
          (eikonal.editor.chat:chat-composer-set-expanded frame t)
          (sleep 0.2)
          (push (snap :expanded) result)
          (eikonal.editor.chat:chat-composer-collapse frame)
          (sleep 0.2)
          (push (snap :collapsed) result)
          (set-live t)
          (sleep 0.2)
          (push (snap :live-shown) result)
          (set-live nil)
          (sleep 0.2)
          (push (snap :live-hidden) result)
          (set-live t)
          (sleep 0.2)
          (push (snap :live-shown-again) result)
          (set-live nil)
          (sleep 0.2)
          (eikonal.editor.chat:chat-composer-set-expanded frame t)
          (sleep 0.2)
          (push (snap :re-expanded) result)
          (setf cl-user::*out* (nreverse result))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat composer collapse probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-composer-collapse))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "布局顺序探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let ((expanded (cdr (find :expanded *out* :key #'first)))
             (collapsed (cdr (find :collapsed *out* :key #'first)))
             (shown (cdr (find :live-shown *out* :key #'first)))
             (hidden (cdr (find :live-hidden *out* :key #'first)))
             (again (cdr (find :live-shown-again *out* :key #'first)))
             (re-expanded (cdr (find :re-expanded *out* :key #'first))))
         (check "展开态卡片有卡片高与边框"
                (and expanded
                     (getf expanded :expanded)
                     (plusp (getf expanded :card-height))
                     (plusp (getf expanded :region-height))
                     (getf expanded :ring)))
         (check "收起后卡片高度真正变成 0"
                (and collapsed
                     (not (getf collapsed :expanded))
                     (zerop (getf collapsed :card-height))
                     (zerop (getf collapsed :region-height))
                     (not (getf collapsed :ring))))
         (check "实时窗格出没时输入卡片都保持在 0 行"
                (and shown hidden again
                     (plusp (getf shown :live-height))
                     (not (getf shown :expanded))
                     (zerop (getf shown :region-height))
                     (not (getf shown :ring))
                     (not (getf hidden :expanded))
                     (zerop (getf hidden :region-height))
                     (not (getf hidden :ring))
                     (plusp (getf again :live-height))
                     (zerop (getf again :region-height))))
         (check "实时窗格收起后卡片能再展开回三行"
                (and re-expanded
                     (getf re-expanded :expanded)
                     (plusp (getf re-expanded :card-height))
                     (plusp (getf re-expanded :region-height))
                     (getf re-expanded :ring)))
         (format t "~&@@@ 状态 = ~s~%" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 输入卡片收起探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
