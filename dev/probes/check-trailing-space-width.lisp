;;; check-trailing-space-width.lisp --- 行尾空格也是内容：它要占宽，光标停在它后面，
;;; 删除它时光标要有可见位移（用户 2026-12-25：「需要修改，空格也算是内容的一部分」）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-trailing-space-width.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-tsw-mode
    (:description "Probe trailing space width" :lighter "PTW"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-tsw-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *index* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*) (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun make-probe-document ()
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "Doc Title"))
   :nodes (list
           (eikonal.document:make-text-run "Lead paragraph text.")
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "Alpha beta "))
            :attributes (list :level 0))
           (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "After heading."))))

(defun heading-block-index (document text)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :heading)
                  (equal (eikonal.document:node-plain-text node) text))
          do (return i)))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-tsw-setup :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (eikonal.editor.base::document-editor-editor-pane eikonal.clim:*application-frame*))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (i (cl-user::heading-block-index document "Alpha beta ")))
        (if (null i)
            (setf cl-user::*result* (list :no-heading))
            (progn
              (setf cl-user::*index* i)
              ;; 块尾缝隙：块只有 1 个文字子节点时为 #(i 1)@0（和活窗口光标一致）。
              (eikonal.editor.surface:document-surface-apply-caret
               pane (eikonal.document:document-position-from-path document (vector i 1) 0)
               :prefix nil)
              (sleep 0.1)
              (setf cl-user::*result* (list :ok t :index i)))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-tsw-snapshot :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (eikonal.editor.base::document-editor-editor-pane eikonal.clim:*application-frame*))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (i cl-user::*index*)
             (layout (eikonal.editor.surface:document-surface-layout pane))
             (p (eikonal.editor.surface:document-surface-caret pane))
             (block (eikonal.document:document-node-at document i))
             (text (eikonal.document:node-plain-text block))
             (len (length text))
             (heading-line
               (loop for line across (eikonal.typesetting:layout-content-lines layout)
                     for lb = (eikonal.typesetting::content-line-line line)
                     for sp = (eikonal.typesetting::line-box-start-position lb)
                     when (and sp
                               (let ((path (eikonal.document:document-position-path sp)))
                                 (and (plusp (length path)) (= (aref path 0) i))))
                       do (return lb)))
             (trailing (and heading-line
                            (eikonal.typesetting::line-box-trailing heading-line)))
             (end-position (and heading-line
                                (eikonal.typesetting::line-box-end-position heading-line))))
        (flet ((gx (pos)
                 (first (multiple-value-list
                         (eikonal.typesetting::caret-cell-geometry
                          layout (eikonal.typesetting::caret-cell layout pos))))))
          (setf cl-user::*result*
                (list :text text
                      :caret-path (eikonal.document:document-position-path p)
                      :caret-offset (eikonal.document:document-position-offset p)
                      :caret-x (gx p)
                      :end-path (and end-position
                                     (eikonal.document:document-position-path end-position))
                      :end-x (and end-position (gx end-position))
                      :before-space-x (gx (eikonal.document:document-position-from-path
                                           document (vector i 0) (max 0 (1- len))))
                      :trailing-widths (mapcar #'eikonal.typesetting::box-width trailing)
                      :line-width (and heading-line
                                       (eikonal.typesetting::line-box-width heading-line))
                      :line-x (and heading-line
                                   (loop for line across (eikonal.typesetting:layout-content-lines layout)
                                         when (eikonal.typesetting::line-box-start-position
                                               (eikonal.typesetting::content-line-line line))
                                           return (eikonal.typesetting::content-line-x line)))
                      :box-widths (and heading-line
                                       (mapcar #'eikonal.typesetting::box-width
                                                (eikonal.typesetting::line-box-boxes heading-line)))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(defun run-command (frame name &key (expect t))
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command frame (list name))
  (if expect
      (progn (wait-until (lambda () (or *result* *error*)))
             (when *error* (error *error*))
             *result*)
      (sleep 0.2)))

(defun snap (frame)
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-probe-tsw-snapshot))
  (wait-until (lambda () (or *result* *error*)))
  (if *error* (error *error*) *result*))

(defun run ()
  (let* ((session (eikonal.base:make-document-session
                   (make-probe-document) :backend :tree :mode probe-tsw-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "trailing space width probe")))
    (unwind-protect
         (progn
           (check "离屏 frame/session 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane
                            (eikonal.editor.surface:document-surface-session pane)
                            (eikonal.editor.surface:document-surface-layout pane))))))
           (run-command frame 'eikonal.editor.base::com-probe-tsw-setup)
           (let ((s (snap frame)))
             (format t "~&@@@ 初始 ~s~%"
                     (list (getf s :caret-path) (getf s :caret-offset)
                           (round (getf s :caret-x)) (round (getf s :before-space-x))
                           (round (getf s :end-x)) (round (getf s :line-width))
                           (round (getf s :line-x))
                           (mapcar #'round (getf s :trailing-widths))
                           (mapcar #'round (getf s :box-widths))))
             (check "标题文本带行尾空格" (equal (getf s :text) "Alpha beta "))
             (check "行尾空格有非零宽度（被裁进行尾盒）"
                    (and (getf s :trailing-widths)
                         (plusp (first (getf s :trailing-widths))))
                    (format nil "trailing=~s" (getf s :trailing-widths)))
             (check "光标 x 比最后一个字符右边多出一个空格宽"
                    (and (getf s :caret-x) (getf s :before-space-x)
                         (> (getf s :caret-x) (+ (getf s :before-space-x) 1.0)))
                    (format nil "caret-x=~s before-space-x=~s end-x=~s line-width=~s"
                            (getf s :caret-x) (getf s :before-space-x)
                            (getf s :end-x) (getf s :line-width)))
             (run-command frame 'eikonal.editor.surface::com-document-editor-backspace :expect nil)
             (let ((s2 (snap frame)))
               (format t "~&@@@ 删空格后 ~s~%" s2)
               (check "退格删掉行尾空格" (equal (getf s2 :text) "Alpha beta"))
               (check "删除后光标左移一个空格宽"
                      (and (getf s2 :caret-x) (getf s :caret-x)
                           (< (getf s2 :caret-x) (- (getf s :caret-x) 1.0)))
                      (format nil "before=~s after=~s"
                              (getf s :caret-x) (getf s2 :caret-x))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ TS-WIDTH：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 160 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ TS-WIDTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TS-WIDTH-FAILED~%") (uiop:quit 1)))
