;;; Real SDL pointer path (not pane queue-event): open a block, push an SDL
;;; mouse button at its native coordinates, and check the translator count.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)
(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defparameter *doc* (format nil "/tmp/eikonal-sdl-click-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# SDL click~%~%```lisp~%(+ 1 2)~%```~%~%tail~%"))
(defun wait-until (p &key (s 10)) (loop repeat (round (* s 100)) until (funcall p) do (sleep 0.01)) (funcall p))

(defun push-sdl-button (pane type x y state &key (button 1))
  (let* ((mirror (or (eikonal.clim:sheet-direct-mirror pane)
                     (eikonal.clim:sheet-direct-mirror
                      (eikonal.clim:frame-top-level-sheet
                       (eikonal.clim:pane-frame pane)))))
         (window-id (eikonal.sdl2.ffi.functions:sdl-get-window-id
                     (eikonal.clim.sdl2::sdl2-mirror-window mirror))))
    (plus-c:c-with ((event eikonal.sdl2.ffi:sdl-event))
      (setf (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :type)
            (eikonal.sdl2::get-event-code type)
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :window-id) window-id
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :which) 0
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :button) button
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :state) state
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :clicks) 1
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :x) x
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :button :y) y)
      (eikonal.sdl2.ffi.functions:sdl-push-event (event plus-c:&)))))

(cl:in-package #:eikonal.editor.base)
(defun probe-block-presentation-p (r)
  (when (typep r 'eikonal.clim:presentation)
    (eikonal.clim:presentation-subtypep
     (eikonal.clim:presentation-type r)
     'eikonal.presentation.types:block)))

(defun probe-click-presentation (pane presentation &key (button 1))
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* presentation)
    (multiple-value-bind (nx ny)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation pane)
         (round (+ x1 x2) 2) (round (+ y1 y2) 2))
      (cl-user::push-sdl-button pane :mousemotion nx ny 0 :button button)
      (cl-user::push-sdl-button pane :mousebuttondown nx ny 1 :button button)
      (cl-user::push-sdl-button pane :mousebuttonup nx ny 0 :button button))))

(define-internal-command (com-probe-sdl-click :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame))
               (before (eikonal.editor.surface:document-surface-caret pane))
               (block-presentation nil)
               (text-presentation nil))
          (setf (eikonal.editor.surface:document-surface-record-path-p pane) t)
          (eikonal.editor.surface:document-surface-refresh frame)
          (eikonal.clim:map-over-output-records
           (lambda (r)
             (cond ((probe-block-presentation-p r) (setf block-presentation r))
                   ((typep r 'eikonal.clim:presentation) (setf text-presentation r))))
           (eikonal.clim:stream-output-history pane))
          (when block-presentation
            (probe-click-presentation pane block-presentation))
          (sleep 0.4)
          (when text-presentation
            (probe-click-presentation pane text-presentation))
          (sleep 0.4)
          (sleep 0.4)
          ;; Right-click the block border (not the text inside it) to hit the
          ;; block presentation itself.
          (when block-presentation
            (multiple-value-bind (x1 y1 x2 y2)
                (eikonal.clim:bounding-rectangle* block-presentation)
              (declare (ignore x2 y2))
              (multiple-value-bind (nx ny)
                  (eikonal.clim:transform-position
                   (eikonal.clim:sheet-native-transformation pane)
                   (round (+ x1 2)) (round (+ y1 2)))
                (cl-user::push-sdl-button pane :mousemotion nx ny 0 :button 3)
                (cl-user::push-sdl-button pane :mousebuttondown nx ny 1 :button 3)
                (cl-user::push-sdl-button pane :mousebuttonup nx ny 0 :button 3))))
          (sleep 0.4)
          (let ((after (eikonal.editor.surface:document-surface-caret pane)))
            (setf cl-user::*out*
                  (list :before (and before (eikonal.document:document-position-index before))
                        :after (and after (eikonal.document:document-position-index after))
                        :block (not (null block-presentation))
                        :text (not (null text-presentation))
                        :described eikonal.editor.surface::*block-describe-translator-count*
                        :translated eikonal.editor.surface::*document-click-translator-count*)))))
    (error (c) (setf cl-user::*error* c))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*)) :name "sdl click"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))))
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-sdl-click))
       (wait-until (lambda () (or *out* *error*)) :s 8)
       (check "SDL click 探测无错误" (null *error*) (and *error* (princ-to-string *error*)))
       (check "SDL click 后 translator 执行"
              (and *out* (plusp (getf *out* :translated)))
              (format nil "~s" *out*))
       (check "SDL 文本节点 click 也走 translator"
              (and *out* (getf *out* :text) (>= (getf *out* :translated) 2))
              (format nil "~s" *out*))
       (check "SDL 右键 block 边框触发 describe translator"
              (and *out* (plusp (or (getf *out* :described) 0)))
              (format nil "~s" *out*))
       (check "SDL click 后 caret 移动"
              (and *out* (getf *out* :after) (getf *out* :before)
                   (/= (getf *out* :after) (getf *out* :before)))
              (format nil "~s" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))
(format t "~&@@@ SDL-CLICK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*) (progn (format t "~&@@@ SDL-CLICK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SDL-CLICK-FAILED~%") (uiop:quit 1)))
