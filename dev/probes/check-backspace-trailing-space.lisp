;;; check-backspace-trailing-space.lisp --- 非空标题块「尾随空格」处按 Backspace 要逐个删：
;;; 括号 → 空格 → 字母；不能删掉括号后就没反应。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-backspace-trailing-space.lisp
;;;
;;; 用户 2026-12-25：光标在 derivations.eikon 章节名「Non-additivity over baths (」末尾按退格，
;;; 删掉「(」之后光标直接贴到 s（空格不可见），再按退格光标无反应；期望先删那个空格，
;;; 再按才删 s。此处按真实命令逐次检查文档文本与光标位置。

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

(eikonal.base:define-mode probe-bs-space-mode
    (:description "Probe backspace at trailing space" :lighter "PBS"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-bs-space-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *result* nil)
(defvar *error* nil)
(defvar *index* nil)

(defun make-probe-document ()
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "Doc Title"))
   :nodes (list
           (eikonal.document:make-text-run "Lead paragraph text.")
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "Non-additivity over baths ("))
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

(define-internal-command (com-probe-ts-setup :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (eikonal.editor.base::document-editor-editor-pane eikonal.clim:*application-frame*))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (i (cl-user::heading-block-index document "Non-additivity over baths (")))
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

(define-internal-command (com-probe-ts-snapshot :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (eikonal.editor.base::document-editor-editor-pane eikonal.clim:*application-frame*))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (block (eikonal.document:document-node-at document cl-user::*index*))
             (p (eikonal.editor.surface:document-surface-caret pane)))
        (setf cl-user::*result*
              (list :path (eikonal.document:document-position-path p)
                    :offset (eikonal.document:document-position-offset p)
                    :text (eikonal.document:node-plain-text block))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(defun run-command (frame name &key (expect t))
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command frame (list name))
  (if expect
      (progn (wait-until (lambda () (or *result* *error*)))
             (when *error* (error *error*))
             *result*)
      (sleep 0.15)))

(defun snap (frame)
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-probe-ts-snapshot))
  (wait-until (lambda () (or *result* *error*)))
  (if *error* (error *error*) *result*))

(defun bs-step (frame expect-text)
  (run-command frame 'eikonal.editor.surface::com-document-editor-backspace :expect nil)
  (let ((s (snap frame)))
    (list (equal (getf s :text) expect-text)
          (format nil "text=~s path=~s off=~s"
                  (getf s :text) (getf s :path) (getf s :offset)))))

(defun run ()
  (let* ((session (eikonal.base:make-document-session
                   (make-probe-document) :backend :tree :mode probe-bs-space-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "backspace trailing space probe")))
    (unwind-protect
         (progn
           (check "离屏 frame/session 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane
                            (eikonal.editor.surface:document-surface-session pane)
                            (eikonal.editor.surface:document-surface-layout pane))))))
           (let ((setup (run-command frame 'eikonal.editor.base::com-probe-ts-setup)))
             (check "找到标题块并放到块尾"
                    (equal (getf setup :ok) t)
                    (format nil "~s" setup))
             (let ((start (snap frame)))
               (check "起始标题文本带尾随「 (」"
                      (equal (getf start :text) "Non-additivity over baths (")
                      (format nil "~s" (getf start :text)))
               (multiple-value-bind (ok detail) (bs-step frame "Non-additivity over baths ")
                 (check "第 1 次退格：删掉「(」，留下尾随空格" ok detail))
               (multiple-value-bind (ok detail) (bs-step frame "Non-additivity over baths")
                 (check "第 2 次退格：删掉那个空格" ok detail))
               (multiple-value-bind (ok detail) (bs-step frame "Non-additivity over bath")
                 (check "第 3 次退格：删掉 s" ok detail))
               (let ((s (snap frame)))
                 (check "光标始终在标题块尾（块内）"
                        (and (equal (getf s :offset) 0)
                             (plusp (length (getf s :path)))
                             (plusp (elt (getf s :path) 0)))
                        (format nil "path=~s off=~s" (getf s :path) (getf s :offset)))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ BS-TRAILING-SPACE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 140 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BS-TRAILING-SPACE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BS-TRAILING-SPACE-FAILED~%") (uiop:quit 1)))
