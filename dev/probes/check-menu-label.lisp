;;; check-menu-label.lisp --- GM2.4: menu-choose label 进卡片、默认项高亮、阴影。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-menu-label.lisp
;;;
;;; 打开真实 MENU-CHOOSE（main frame 线程阻塞在菜单输入循环），从主线程用
;;; MAP-OVER-FRAMES 找到 menu frame，检查：
;;;   - 菜单 frame 里不再有 LABEL-PANE（旧 :groove 方框来源）；
;;;   - 标题文本画在 MENU-PANE 自己的输出历史里；
;;;   - :DEFAULT-ITEM 的包围盒等于该条目 presentation record 的位置（不是左上角局部坐标）；
;;;   - 伪阴影色与卡片底色不同；Esc 中止返回 NIL。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *menu-result* :unset)
(defvar *menu-label* nil)
(defvar *menu-items* nil)
(defvar *menu-default* nil)
(defvar *label-default-y* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-menu-label :command-table global-table) ()
  (setf cl-user::*menu-result* :unset)
  (setf cl-user::*menu-result*
        (eikonal.clim:menu-choose
         cl-user::*menu-items*
         :associated-window (eikonal.clim:frame-top-level-sheet
                             eikonal.clim:*application-frame*)
         :label cl-user::*menu-label*
         :default-item cl-user::*menu-default*)))
(cl:in-package #:cl-user)

(defun find-sheet-of-type (sheet type)
  (if (typep sheet type)
      sheet
      (loop for child in (eikonal.clim:sheet-children sheet)
            thereis (find-sheet-of-type child type))))

(defun find-presentation-record (record predicate)
  "在 RECORD 的输出历史树里找对象满足 PREDICATE 的 presentation record。"
  (let ((found nil))
    (labels ((walk (node)
               (unless found
                 (when (typep node 'eikonal.clim.internals::standard-presentation)
                   (when (funcall predicate
                                  (eikonal.clim.internals::presentation-object node))
                     (setf found node)))
                 (unless found
                   (eikonal.clim.internals::map-over-output-records
                    (lambda (child) (walk child)) node)))))
      (walk record))
    found))

(defun menu-frame ()
  (let (found)
    (eikonal.clim:map-over-frames
     (lambda (frame)
       (when (typep frame 'eikonal.clim.internals::menu-frame)
         (setf found frame)))
     :port (eikonal.clim:port *frame*))
    found))

(defun open-menu (label items default)
  (setf *menu-label* label *menu-items* items *menu-default* default
        *menu-result* :unset)
  (eikonal.clim:execute-frame-command
   *frame* '(eikonal.editor.base::com-probe-menu-label))
  (let ((frame (wait-until #'menu-frame)))
    (when frame
      (let ((pane (find-sheet-of-type
                   (eikonal.clim:frame-top-level-sheet frame)
                   'eikonal.clim.internals::menu-pane)))
        (wait-until (lambda ()
                      (and pane
                           (or (null default)
                               (eikonal.clim.internals::menu-pane-default-bbox pane)))))
        (sleep 0.1)
        (values frame pane)))))

(defun close-menu (pane)
  (eikonal.clim:queue-event
   pane
   (make-instance 'eikonal.clim:key-press-event
                  :sheet pane :x 0 :y 0 :modifier-state 0
                  :key-name :escape :key-character nil))
  (wait-until (lambda () (not (eq *menu-result* :unset))) :seconds 10))

(defun close-enough (a b)
  (every (lambda (x y) (< (abs (- x y)) 0.01)) a b))

(defun default-record-ok (pane)
  (let* ((history (eikonal.clim:stream-output-history pane))
         (record (find-presentation-record
                  history
                  (lambda (object)
                    (equal *menu-default*
                           (eikonal.clim.internals::menu-item-value object)))))
         (bbox (and record (multiple-value-list
                            (eikonal.clim:bounding-rectangle* record)))))
    (values (and record
                 (close-enough bbox
                               (eikonal.clim.internals::menu-pane-default-bbox pane)))
            bbox)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "menu label probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (when *frame*
         (let ((items '(("Save" :value :save)
                        ("Discard" :value :discard)
                        ("Cancel" :value :cancel))))
           (multiple-value-bind (frame pane)
               (open-menu "foo.txt has unsaved changes" items :cancel)
             (check "menu frame/pane 打开" (and frame pane))
             (check "标题绑定在 menu-pane 上"
                    (and pane (equal "foo.txt has unsaved changes"
                                     (eikonal.clim.internals::menu-pane-label pane))))
             (check "菜单层级里没有旧的 label-pane"
                    (null (find-sheet-of-type
                           (eikonal.clim:frame-top-level-sheet frame)
                           'eikonal.clim.internals::label-pane)))
             (multiple-value-bind (ok bbox)
                 (default-record-ok pane)
               (check "默认项高亮包围盒 = Cancel 条目的位置" ok
                      (format nil "bbox=~s default=~s" bbox
                              (eikonal.clim.internals::menu-pane-default-bbox pane)))
               (setf *label-default-y* (second bbox)))
             (check "伪阴影色不同于卡片底色"
                    (let ((shadow (eikonal.clim.internals::menu-shadow-ink pane))
                          (background (eikonal.clim:pane-background pane)))
                      (not (equal (multiple-value-list (eikonal.clim:color-rgb shadow))
                                  (multiple-value-list (eikonal.clim:color-rgb background))))))
             (close-menu pane)
             (check "Esc 关闭菜单并返回 NIL" (null *menu-result*)))
           ;; 长 label 不破版：默认项仍在 Cancel 上，标题仍在记录里。
           (multiple-value-bind (frame pane)
               (open-menu (format nil "~a-0123456789"
                                  "a-very-long-menu-label-that-should-not-break-the-card-layout")
                          items :cancel)
             (check "长 label 菜单仍打开" (and frame pane))
             (multiple-value-bind (ok bbox)
                 (default-record-ok pane)
               (check "长 label 下默认项仍在 Cancel 条目上" ok
                      (format nil "bbox=~s default=~s" bbox
                              (eikonal.clim.internals::menu-pane-default-bbox pane))))
             (close-menu pane))
           ;; 无 label（旧调用）也不退化。
           (multiple-value-bind (frame pane)
               (open-menu nil items :cancel)
             (check "无 label 菜单仍打开" (and frame pane))
             (multiple-value-bind (ok bbox)
                 (default-record-ok pane)
               (check "无 label 时默认项高亮仍在 Cancel 条目上" ok
                      (format nil "bbox=~s default=~s" bbox
                              (eikonal.clim.internals::menu-pane-default-bbox pane)))
               (check "有标题时默认项整体下移（标题占卡片 header）"
                      (and *label-default-y* (> *label-default-y* (second bbox)))
                      (format nil "with-label=~s no-label=~s" *label-default-y* (second bbox))))
             (close-menu pane)))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
