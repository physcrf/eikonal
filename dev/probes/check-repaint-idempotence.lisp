;;; check-repaint-idempotence.lisp --- CG4.1: retained content replay is stable.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-repaint-idempotence.lisp
;;;
;;; Opens a synthetic ~80KB markdown document and checks:
;;;   - scrolling inside the recorded page keeps the same output history and the
;;;     same record count (no WINDOW-CLEAR + re-record);
;;;   - two consecutive refreshes at the same scroll paint the same pixels
;;;     (screenshot bytes).
;;; Manual probe, not a gate.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *out* nil)
(defvar *error* nil)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defparameter *doc*
  (merge-pathnames ".scratch/cg41-idempotence.md" (uiop:getcwd)))
(ensure-directories-exist *doc*)
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (dotimes (i 400)
    (format out "## Section ~d~%~%" i)
    (format out "Paragraph ~d 混合中英文 with enough text to wrap across the editor width and exercise line breaking. 数字 ~d 与标点，测试 CJK 与拉丁字符混排。~%~%"
            i i)
    (format out "- item one ~d~%- item two~%- item three~%~%" i)))

(defun record-count (pane)
  (let ((n 0))
    (labels ((walk (record)
               (incf n)
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    n))

(defun file-bytes (path)
  (with-open-file (in path :direction :input :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence bytes in)
      bytes)))

(defun ppm-data (path)
  "PPM 像素 (VALUES WIDTH HEIGHT BYTES)；跳过 P6/W H/255 头。"
  (let* ((bytes (file-bytes path))
         (header-end
           (loop with newlines = 0
                 for i from 0 below (length bytes)
                 when (= (aref bytes i) 10)
                   do (incf newlines)
                 when (= newlines 3)
                   return (1+ i))))
    (let* ((header (map 'string #'code-char (subseq bytes 0 header-end)))
           (lines (uiop:split-string header :separator '(#\Newline)))
           (size (uiop:split-string (second lines) :separator '(#\Space))))
      (values (parse-integer (first size))
              (parse-integer (second size))
              (subseq bytes header-end)))))

(defun ppm-prefix-equal-p (path-a path-b &key (skip-bottom-rows 60))
  "比较两张 PPM 的正文像素，跳过底部 SKIP-BOTTOM-ROWS 行（状态栏时间/分隔线）。"
  (multiple-value-bind (width height a) (ppm-data path-a)
    (multiple-value-bind (width-b height-b b) (ppm-data path-b)
      (and (= width width-b) (= height height-b)
           (let ((bytes (* width 3 (- height skip-bottom-rows))))
             (and (<= bytes (length a)) (<= bytes (length b))
                  (equalp (subseq a 0 bytes) (subseq b 0 bytes))))))))

(cl:in-package #:eikonal.editor.base)
(defun probe-idempotence (doc)
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (open-path doc)
        (sleep 0.8)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (frame-main-surface-pane frame))
               (history (eikonal.clim:stream-output-history pane))
               (same t)
               (grew nil))
          ;; 先落一帧再取基线：首帧可能只录了可见带。
          (document-surface-refresh pane)
          (let ((count0 (cl-user::record-count pane)))
            (dotimes (i 5)
              (document-surface-scroll pane 30)
              (document-surface-refresh pane)
              (unless (eq history (eikonal.clim:stream-output-history pane))
                (setf same nil))
              (when (> (cl-user::record-count pane) count0)
                (setf grew t)))
            ;; CG4.2：只移动光标应只重录光标/选区记录，正文记录数不变。
            (let ((before (cl-user::record-count pane)))
              (eikonal.editor.surface:document-surface-goto-position
               pane (eikonal.document:make-document-position 0 0))
              (document-surface-refresh pane)
              (setf cl-user::*out*
                    (list :count0 count0
                          :count1 (cl-user::record-count pane)
                          :caret-before before
                          :caret-after (cl-user::record-count pane)
                          :same-history same
                          :grew grew))))
          ;; 两次同位置刷新 → 像素一致（截图在主线程拍，见下面的命令序列）。
          (eikonal.editor.surface:document-surface-scroll-to pane 0)
          (document-surface-refresh pane)))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-refresh :command-table global-table)
    ()
  (document-surface-refresh
   (frame-main-surface-pane eikonal.clim:*application-frame*)))

(define-internal-command (com-probe-idempotence :command-table global-table)
    ((doc 'string))
  (probe-idempotence doc))

(cl:in-package #:cl-user)

(defvar *frame* nil)
(defvar *process* nil)
(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "repaint idempotence"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-idempotence (namestring *doc*)))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "idempotence 测量无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ ~s~%" *out*)
         (check "滚动不换 history" (getf *out* :same-history))
         (check "滚动不增加记录数" (not (getf *out* :grew))
                (format nil "~d -> ~d" (getf *out* :count0) (getf *out* :count1)))
         (check "只移动光标不重录正文"
                (= (getf *out* :caret-before) (getf *out* :caret-after))
                (format nil "~d -> ~d" (getf *out* :caret-before)
                        (getf *out* :caret-after)))
         (let ((a "/home/crf/.quicklisp/local-projects/.scratch/cg41-idem-a.ppm")
               (b "/home/crf/.quicklisp/local-projects/.scratch/cg41-idem-b.ppm"))
           (eikonal.editor.platform::frame-screenshot
            *frame* :path a :format :ppm)
           (eikonal.clim:execute-frame-command
            *frame* '(eikonal.editor.base::com-probe-refresh))
           (eikonal.editor.platform::frame-screenshot
            *frame* :path b :format :ppm)
           (multiple-value-bind (width height bytes) (ppm-data a)
             (check "连续两次 replay 像素一致"
                    (ppm-prefix-equal-p a b)
                    (format nil "~dx~d, ~d bytes" width height (length bytes)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ REPAINT-IDEMPOTENCE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ REPAINT-IDEMPOTENCE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ REPAINT-IDEMPOTENCE-FAILED~%") (uiop:quit 1)))
