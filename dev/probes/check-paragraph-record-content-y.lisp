;;; check-paragraph-record-content-y.lisp --- 段落记录的内容原点必须落在行顶。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-paragraph-record-content-y.lisp
;;;
;;; 用户 2026-12-23：「光标路过的时候字符显示仍然会往上提一点」。原因是 CLIM 的
;;; 段落 output record 的包围盒顶会比 painter 的行顶高出一小段（文字包围盒高度取整），
;;; 而 OUTPUT-RECORD-POSITION 设的是包围盒顶；只把记录摆在行顶，普通文字就整体低
;;; 0.12px（Noto）或 0.758px（HarmonyOS Sans SC 18pt）。后者会让光标的反白字看起来
;;; 向上跳 1px。这里检查新建和复用两条记录路径都把内容原点放在行顶。
;;;
;;; 水平定位的回归见 check-paragraph-record-origin.lisp；这里只查纵向内容原点。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "paragraph-record-content-y-probe")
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
  (finish-output))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-find-paragraph-record (record)
  "在输出历史树里找第一个 DOCUMENT-PARAGRAPH-RECORD。"
  (cond
    ((null record) nil)
    ((typep record 'eikonal.editor.surface::document-paragraph-record) record)
    (t (let ((children (ignore-errors (eikonal.clim:output-record-children record))))
         (when children
           (some #'probe-find-paragraph-record (coerce children 'list)))))))

(defun probe-paragraph-content-y (pane)
  "返回 (values 记录 内容原点Y 期望行顶Y 是否复用)。"
  (let* ((history (eikonal.clim:stream-output-history pane))
         (record (and history (probe-find-paragraph-record history)))
         (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
         (draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll pane))
         (layout (eikonal.editor.surface::document-surface-layout pane))
         (first (eikonal.typesetting:line-index-line
                 (eikonal.typesetting:layout-page-line-index layout) 0))
         (expected (+ draw-y (eikonal.typesetting:line-box-y first))))
    (values record
            (and record (multiple-value-bind (x y)
                            (eikonal.clim.internals::output-record-origin record)
                          (declare (ignore x))
                          y))
            expected)))

(define-internal-command (com-probe-paragraph-record-content-y :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-input frame))
             (buffer (eikonal.editor.chat::frame-chat-input-buffer frame)))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.chat:chat-layout-intent frame :type)
        (sleep 0.2)
        (eikonal.editor.chat:chat-input-set-text buffer "abcdef")
        (eikonal.editor.chat:chat-input-refresh-full frame)
        (sleep 0.2)
        (multiple-value-bind (record1 origin1 expected1)
            (probe-paragraph-content-y pane)
          (eikonal.editor.chat:chat-input-refresh-full frame)
          (sleep 0.2)
          (multiple-value-bind (record2 origin2 expected2)
              (probe-paragraph-content-y pane)
            (setf cl-user::*result*
                  (list :origin1 origin1 :expected1 expected1
                        :origin2 origin2 :expected2 expected2
                        :reused (and record1 record2 (eq record1 record2))
                        :found (and record1 record2 t)))))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (eikonal.editor.base::load-configured-theme)
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "paragraph record origin probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-paragraph-record-content-y))
       (wait-until (lambda () (or *done* *error*)) :seconds 60)
       (check "段落记录探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let ((origin1 (getf *result* :origin1))
             (expected1 (getf *result* :expected1))
             (origin2 (getf *result* :origin2))
             (expected2 (getf *result* :expected2)))
         (check "新建段落记录的内容原点对齐行顶"
                (and origin1 expected1 (< (abs (- origin1 expected1)) 0.01))
                (format nil "origin=~,4f expected=~,4f" origin1 expected1))
         (check "复用段落记录的内容原点对齐行顶"
                (and origin2 expected2 (< (abs (- origin2 expected2)) 0.01))
                (format nil "origin=~,4f expected=~,4f" origin2 expected2))
         (check "第二次刷新复用同一个段落记录"
                (getf *result* :reused))
         (format t "~&@@@ result=~s~%" *result*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ PARAGRAPH-RECORD-CONTENT-Y：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
