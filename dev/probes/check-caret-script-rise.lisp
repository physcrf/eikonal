;;; check-caret-script-rise.lisp --- 光标压住上/下标时，字符不能掉回行基线。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-script-rise.lisp
;;;
;;; 用户 2026-12-23：「有时候光标滑过的时候，字符显示会变位置，虽然变得不多」。
;;; 复现：`A x<sup>2</sup> B y`，光标走到上标 2 上时，反白 2 掉回行基线（约 8px 下移）。
;;; 原因：DOCUMENT-SURFACE-CARET-CELL 的 text-box 带 RISE（上/下标缩放 + 抬升/下沉），
;;; 光标绘制只用了 line baseline，没有减 RISE。
;;;
;;; 契约：光标压住上标 2 时的字形，和光标不在那里时的普通 2，屏幕位置一致。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-caret-script-rise-~d.eikon" (random 1000000)))
(let ((document
        (eikonal.eikon:make-eikon-document
         :nodes (list
                 (eikonal.document:make-block
                  :paragraph
                  (list (eikonal.document:make-text-run "A x")
                        (eikonal.document:make-text-run
                         "2" :attributes '(:script :super))
                        (eikonal.document:make-text-run " B y"))))
         :style (eikonal.eikon:find-eikon-style "generic")
         :style-name "generic")))
  (eikonal.eikon:eikon-document-save document *document-path*))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-snapshot ()
  "把当前 mirror 复制成 (:width :height :pixels)。帧线程调用。"
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and image (eikonal.clim:pattern-width image)))
         (height (and image (eikonal.clim:pattern-height image))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-caret-window-rect (pane)
  "PANE 的光标块窗口矩形（含 2px 余量）：(x0 y0 x1 y1)。"
  (let ((rect (eikonal.editor.surface:document-surface-caret-rect pane)))
    (when rect
      (multiple-value-bind (x0 y0 x1 y1)
          (eikonal.clim:bounding-rectangle* rect)
        (multiple-value-bind (wx wy)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation pane) x0 y0)
          (list (round wx) (round wy)
                (round (+ wx (- x1 x0)))
                (round (+ wy (- y1 y0)))))))))

(defun probe-rgb24 (color)
  "CLIM color → 0xRRGGBB（和 mirror 像素同序）。"
  (multiple-value-bind (r g b)
      (eikonal.clim:color-rgb color)
    (logior (ash (round (* 255 r)) 16)
            (ash (round (* 255 g)) 8)
            (round (* 255 b)))))

(defun probe-pixel-rgb (snapshot x y)
  (let ((pixel (logand (aref (getf snapshot :pixels) y x) #xffffff)))
    (values (ldb (byte 8 16) pixel)
            (ldb (byte 8 8) pixel)
            (ldb (byte 8 0) pixel))))

(defun probe-color-dist2 (r g b target-r target-g target-b)
  (+ (expt (- r target-r) 2)
     (expt (- g target-g) 2)
     (expt (- b target-b) 2)))

(defun probe-rgb-list (rgb24)
  (list (ldb (byte 8 16) rgb24)
        (ldb (byte 8 8) rgb24)
        (ldb (byte 8 0) rgb24)))

(defun probe-color-close-p (r g b target-rgb &optional (tolerance 2))
  "Mirror 像素与主题色可能有 1 的舍入差；按每通道容差比较。"
  (destructuring-bind (tr tg tb)
      (probe-rgb-list target-rgb)
    (and (<= (abs (- r tr)) tolerance)
         (<= (abs (- g tg)) tolerance)
         (<= (abs (- b tb)) tolerance))))

(defun probe-find-color-bbox (snapshot rect target-rgb)
  "RECT 里颜色等于 TARGET-RGB 的像素包围盒；没有给 NIL。"
  (destructuring-bind (x0 y0 x1 y1) rect
    (let ((min-x nil) (min-y nil) (max-x nil) (max-y nil))
      (loop for y from y0 below y1
            do (loop for x from x0 below x1
                     do (multiple-value-bind (r g b) (probe-pixel-rgb snapshot x y)
                          (when (probe-color-close-p r g b target-rgb)
                            (setf min-x (if min-x (min min-x x) x)
                                  max-x (if max-x (max max-x x) x)
                                  min-y (if min-y (min min-y y) y)
                                  max-y (if max-y (max max-y y) y))))))
      (when min-x
        (list min-x min-y max-x max-y)))))

(defun probe-find-glyph-bbox (snapshot rect fg-rgb bg-rgb)
  "RECT 里更接近 FG 而不是 BG 的像素包围盒；没有给 NIL。"
  (destructuring-bind (x0 y0 x1 y1) rect
    (destructuring-bind (fr fg fb) (probe-rgb-list fg-rgb)
      (destructuring-bind (br bg bb) (probe-rgb-list bg-rgb)
        (let ((min-x nil) (min-y nil) (max-x nil) (max-y nil))
          (loop for y from y0 below y1
                do (loop for x from x0 below x1
                         do (multiple-value-bind (r g b) (probe-pixel-rgb snapshot x y)
                              (when (< (probe-color-dist2 r g b fr fg fb)
                                       (probe-color-dist2 r g b br bg bb))
                                (setf min-x (if min-x (min min-x x) x)
                                      max-x (if max-x (max max-x x) x)
                                      min-y (if min-y (min min-y y) y)
                                      max-y (if max-y (max max-y y) y))))))
          (when min-x
            (list min-x min-y max-x max-y)))))))

(define-internal-command (com-probe-caret-script-rise :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (let* ((pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (and session (eikonal.editor.api:session-document session)))
               (text (eikonal.document:document-plain-text document))
               (offset (search "2" text)))
          (unless offset (error "测试文档里找不到上标 2"))
          (eikonal.editor.surface:document-surface-set-caret
           pane (eikonal.editor.surface:document-surface-position-from-flat
                 document offset))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (sleep 0.1)
          (let* ((with-caret (probe-snapshot))
                 (caret-rect (probe-caret-window-rect pane)))
            (eikonal.editor.surface:document-surface-set-caret
             pane (eikonal.editor.surface:document-surface-position-from-flat document 0))
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
            (sleep 0.1)
            (let* ((normal (probe-snapshot))
                   (cursor-bg (probe-rgb24 (eikonal.theme:face-ink :cursor :background nil)))
                   (cursor-fg (probe-rgb24 (eikonal.theme:face-ink :cursor :foreground nil)))
                   (text-fg (probe-rgb24 (eikonal.theme:face-ink :default :foreground nil)))
                   (text-bg (probe-rgb24 (eikonal.theme:face-ink :default :background nil)))
                   (block (and caret-rect
                               (probe-find-color-bbox with-caret caret-rect cursor-bg)))
                   (with-bbox (and block
                                   (probe-find-glyph-bbox
                                    with-caret block cursor-fg cursor-bg)))
                  (normal-bbox (and block
                                     (probe-find-glyph-bbox
                                      normal block text-fg text-bg))))
              (setf cl-user::*result*
                    (list :text text
                          :offset offset
                          :caret-rect caret-rect
                          :block block
                          :with-bbox with-bbox
                          :normal-bbox normal-bbox)))))
        (setf cl-user::*done* t))
    (error (condition)
      (setf cl-user::*error* condition)
      (setf cl-user::*done* t))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (eikonal.editor.base::load-configured-theme)
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret script rise probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-caret-script-rise))
       (wait-until (lambda () (or *done* *error*)) :seconds 30)
       (check "光标脚本抬升探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let* ((block (getf *result* :block))
              (with-bbox (getf *result* :with-bbox))
              (normal-bbox (getf *result* :normal-bbox)))
         (check "找到光标蓝块和上标字形"
                (and block with-bbox normal-bbox)
                (format nil "block=~s with=~s normal=~s" block with-bbox normal-bbox))
         (when (and with-bbox normal-bbox)
           (check "光标压住上标时字形与普通显示同一位置"
                  (every (lambda (a b) (<= (abs (- a b)) 2))
                         with-bbox normal-bbox)
                  (format nil "with=~s normal=~s" with-bbox normal-bbox))))
       (format t "~&@@@ result=~s~%" *result*))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (uiop:delete-file-if-exists *document-path*))

(format t "~&@@@ CARET-SCRIPT-RISE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
