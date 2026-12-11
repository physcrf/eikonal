;;; check-paragraph-record-origin.lisp --- the bubble text must stay in its line.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-paragraph-record-origin.lisp
;;;
;;; 2026-12-11 用户报「右侧用户气泡里的文字跑到最左边」。根因（0dd19a98）是
;;; `%DOCUMENT-SURFACE-RECORD-PARAGRAPH` 把段落记录定位在内容原点 X，而不是这一行
;;; 自己的起始 X（X + box-x）：子记录是 painter x=0 按盒的 x 录的，记录一重定位，
;;; 右对齐/居中/缩进的行就整体滑到左边距。左对齐的 box-x=0，所以平时看不出来。
;;;
;;; 这个探针不看像素、不依赖聊天：给普通文档一个右对齐的段落样式（对齐宽度 600），
;;; 刷新后读输出记录里文字的绝对 X。修前文字在内容原点（约 15），修后在右对齐位置
;;; （数百像素）。再切回左对齐做对照，确认不是「所有文字都被挪走」。
;;;
;;; 手动探针，不进 `make test`。父提交 0dd19a98^ 上应红（文字在 15），HEAD 应绿。
(cl:in-package #:cl-user)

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

(defparameter *doc* (merge-pathnames ".scratch/paragraph-record-origin.md" (uiop:getcwd)))
(ensure-directories-exist *doc*)
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (format out "Short.~%~%")
  (format out "A deliberately longer paragraph so the right-aligned group has~%")
  (format out "to move every line away from the content origin.~%~%"))

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun make-para-style (align align-width)
  "A fresh closure each call: TYPESET-DOCUMENT keys its layout on the function
object, so changing the captured alignment forces a real relayout."
  (lambda (nodes width)
    (declare (ignore nodes width))
    (list :group :probe :align align :align-width align-width :before 3 :after 3)))

(defun text-x-rows (pane)
  "Absolute X of every painted text record, in tree order."
  (let ((history (eikonal.clim:stream-output-history pane))
        (rows '()))
    (labels ((walk (record ox oy)
               (multiple-value-bind (rx ry)
                   (eikonal.clim:output-record-position record)
                 (declare (ignore ry))
                 (let ((ax (+ ox rx))
                       (text (or (ignore-errors
                                   (eikonal.clim:text-displayed-output-record-string record))
                                 (ignore-errors (slot-value record 'climi::string)))))
                   (when text
                     (push (round ax) rows))
                   (dolist (child (ignore-errors
                                   (coerce (eikonal.clim:output-record-children record)
                                           'list)))
                     (walk child ax oy))))))
      (when history (walk history 0 0)))
    (nreverse rows)))

(defun first-paragraph-record (pane)
  (let ((history (eikonal.clim:stream-output-history pane)))
    (labels ((find-record (record)
               (if (typep record 'eikonal.editor.surface::document-paragraph-record)
                   record
                   (some #'find-record
                         (ignore-errors
                           (coerce (eikonal.clim:output-record-children record)
                                   'list))))))
      (and history (find-record history)))))

(defun refresh-with-style (pane align width)
  (setf (eikonal.editor.surface:document-surface-paragraph-style pane)
        (make-para-style align width))
  (eikonal.editor.surface:document-surface-invalidate-layout pane)
  (eikonal.editor.surface:document-surface-refresh pane)
  (sleep 0.1))

(defun probe-render (frame)
  "Runs on the frame thread; returns the measurements as a plist."
  (let ((pane (eikonal.editor.base:frame-main-surface-pane frame)))
    (refresh-with-style pane :right 600)
    (let ((right-rows (text-x-rows pane))
          (right-record (first-paragraph-record pane)))
      ;; Same layout again: the reuse branch must keep the position too.
      (eikonal.editor.surface:document-surface-invalidate-layout pane)
      (eikonal.editor.surface:document-surface-refresh pane)
      (sleep 0.1)
      (let ((reuse-rows (text-x-rows pane))
            (reuse-record (first-paragraph-record pane)))
        (refresh-with-style pane :left 600)
        (let ((left-rows (text-x-rows pane))
              (left-record (first-paragraph-record pane)))
          (list :right-min-x (and right-rows (reduce #'min right-rows))
                :right-max-x (and right-rows (reduce #'max right-rows))
                :right-record-x (and right-record
                                     (eikonal.clim:output-record-position right-record))
                :right-rows (length right-rows)
                :reuse-min-x (and reuse-rows (reduce #'min reuse-rows))
                :reuse-record-x (and reuse-record
                                     (eikonal.clim:output-record-position reuse-record))
                :left-min-x (and left-rows (reduce #'min left-rows))
                :left-max-x (and left-rows (reduce #'max left-rows))
                :left-record-x (and left-record
                                    (eikonal.clim:output-record-position left-record))))))))

(defun run-checks (result)
  (format t "~&@@@ ~s~%" result)
  (check "右对齐段落有文字记录"
         (plusp (or (getf result :right-rows) 0)))
  (check "右对齐文字不在内容原点（气泡文字贴左的回归）"
         (let ((x (getf result :right-min-x)))
           (and x (> x 150)))
         (format nil "min-x=~s max-x=~s" (getf result :right-min-x)
                 (getf result :right-max-x)))
  (check "右对齐段落记录的原点在这一行，不在内容原点"
         (let ((x (getf result :right-record-x)))
           (and x (> x 50)))
         (format nil "record-x=~s" (getf result :right-record-x)))
  (check "复用同一版面后文字仍在右对齐位置"
         (let ((x (getf result :reuse-min-x)))
           (and x (> x 150)))
         (format nil "min-x=~s" (getf result :reuse-min-x)))
  (check "复用路径的记录原点也在这一行"
         (let ((x (getf result :reuse-record-x)))
           (and x (> x 50)))
         (format nil "record-x=~s" (getf result :reuse-record-x)))
  (check "左对齐对照仍在内容原点（没有把所有文字挪走）"
         (let ((x (getf result :left-min-x)))
           (and x (< x 50)))
         (format nil "min-x=~s record-x=~s" (getf result :left-min-x)
                 (getf result :left-record-x))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "paragraph record origin"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *doc*)))
       (sleep 1)
       (run-checks
        (eikonal.editor.platform::editor-call-on-frame
         *frame*
         (lambda () (probe-render *frame*))
         :seconds 180)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ PARAGRAPH-RECORD-ORIGIN：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PARAGRAPH-RECORD-ORIGIN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PARAGRAPH-RECORD-ORIGIN-FAILED~%") (uiop:quit 1)))
