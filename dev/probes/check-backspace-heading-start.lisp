;;; check-backspace-heading-start.lisp --- 非空标题块最前按 Backspace 应左移光标（等同左键），
;;; 不删除、不报错。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-backspace-heading-start.lisp
;;;
;;; 用户 2026-12-25：光标在 derivations.eikon 章节名「How to use these notes」最前（块首
;;; 偏移 0）按退格没有反应；期望是光标左移一格（等同左键），在不可写对象上退格都这样。
;;; 契约：Backspace 既没有可删 range 也没有可删空标题块时，走移动层左移一格（和左键同一条
;;; 路：doc 位置 / 行首生成前缀都要一样）；正文中间的退格仍然删一个字符。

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

(eikonal.base:define-mode probe-bs-heading-mode
    (:description "Probe backspace at heading start" :lighter "PBH"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-bs-heading-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%"
          ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defvar *result* nil)
(defvar *error* nil)
(defvar *at-start* nil)
(defvar *after-left* nil)
(defvar *before-control* nil)

(defun make-probe-document ()
  "标题块前有正文、后有正文：光标在标题块首时左边还有内容，左键能走。"
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "Doc Title"))
   :nodes (list
           (eikonal.document:make-text-run "Lead paragraph text.")
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "Section Alpha"))
            :attributes (list :level 1))
           (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "After heading."))))

(defun heading-block-index (document text)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :heading)
                  (equal (eikonal.document:node-plain-text node) text))
          do (return i)))

(defun text-node-index (document text)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :text)
                  (equal (eikonal.document:node-text node) text))
          do (return i)))

(cl:in-package #:eikonal.editor.base)

(defun cl-user::probe-pane ()
  (eikonal.editor.base::document-editor-editor-pane eikonal.clim:*application-frame*))

(defun cl-user::place-at-heading-start (document pane)
  (let ((i (cl-user::heading-block-index document "Section Alpha")))
    (when i
      (let ((position (eikonal.document:document-position-from-path
                       document (vector i 0) 0)))
        (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
        (sleep 0.1)
        (list :index i
              :caret (eikonal.editor.surface:document-surface-caret pane)
              :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
              :text (eikonal.document:document-plain-text document))))))

(define-internal-command (com-probe-bh-setup :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (cl-user::probe-pane))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (placed (cl-user::place-at-heading-start document pane)))
        (if (null placed)
            (setf cl-user::*result* (list :no-heading))
            (progn (setf cl-user::*at-start* placed)
                   (setf cl-user::*result* (list :ok t :index (getf placed :index))))))
    (error (condition) (setf cl-user::*error* condition))))

;; 左键（基线）和退格（被测）之后都走这个命令记录光标。
(define-internal-command (com-probe-bh-snapshot :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (cl-user::probe-pane))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session)))
        (setf cl-user::*result*
              (list :caret (eikonal.editor.surface:document-surface-caret pane)
                    :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
                    :text (eikonal.document:document-plain-text document))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-bh-control-setup :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((pane (cl-user::probe-pane))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (j (cl-user::text-node-index document "After heading.")))
        (if (null j)
            (setf cl-user::*result* (list :no-text))
            (let ((position (eikonal.document:document-position-from-path
                             document (vector j) 3)))
              (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
              (sleep 0.1)
              (setf cl-user::*before-control*
                    (list :caret (eikonal.editor.surface:document-surface-caret pane)
                          :text (eikonal.document:document-plain-text document)))
              (setf cl-user::*result* (list :ok t)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(defun run-command (frame name &key (expect t))
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command frame (list name))
  (if expect
      (wait-until (lambda () (or *result* *error*)))
      (sleep 0.1)))

(defun run ()
  (let* ((session (eikonal.base:make-document-session
                   (make-probe-document) :backend :tree :mode probe-bs-heading-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "backspace at heading start probe")))
    (unwind-protect
         (progn
           (check "离屏 frame/session 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane
                            (eikonal.editor.surface:document-surface-session pane)
                            (eikonal.editor.surface:document-surface-layout pane))))))
           ;; 1. 基线：光标放到非空标题块首，按真实的左键命令
           (run-command frame 'eikonal.editor.base::com-probe-bh-setup)
           (cond
             (*error*
              (check "准备光标不报错" nil (princ-to-string *error*)))
             ((not (equal (getf *result* :ok) t))
              (check "找到标题块并放好光标" nil (format nil "result=~s" *result*)))
             (t
              (let ((index (getf *result* :index)))
                (check "标题块首光标确实在块首（偏移 0，路径首元素是标题块）"
                       (let ((p (getf *at-start* :caret)))
                         (and (= 0 (eikonal.document:document-position-offset p))
                              (= index (elt (eikonal.document:document-position-path p) 0))))
                       (format nil "caret=~s prefix=~s"
                               (getf *at-start* :caret) (getf *at-start* :prefix)))
                (run-command frame 'eikonal.editor.surface::com-document-editor-left :expect nil)
                (run-command frame 'eikonal.editor.base::com-probe-bh-snapshot)
                (cond
                  (*error*
                   (check "左键不报错" nil (princ-to-string *error*)))
                  ((null *result*)
                   (check "左键后拿到结果" nil "timeout"))
                  (t
                   (setf *after-left* *result*)
                   (check "左键从标题块首把光标挪走（离开块首：位置变或进前缀）"
                          (or (not (eikonal.document:position=
                                    (getf *after-left* :caret)
                                    (getf *at-start* :caret)))
                              (not (equal (getf *after-left* :prefix)
                                          (getf *at-start* :prefix))))
                          (format nil "start=~s/~s left=~s/~s"
                                  (getf *at-start* :caret) (getf *at-start* :prefix)
                                  (getf *after-left* :caret) (getf *after-left* :prefix)))
                   ;; 2. 被测：重新放回同一块首，按真实的 Backspace 命令
                   (run-command frame 'eikonal.editor.base::com-probe-bh-setup)
                   (run-command frame 'eikonal.editor.surface::com-document-editor-backspace :expect nil)
                   (let* ((text-before (getf *at-start* :text))
                          (snap (progn
                                  (setf *result* nil *error* nil)
                                  (eikonal.clim:execute-frame-command
                                   frame '(eikonal.editor.base::com-probe-bh-snapshot))
                                  (wait-until (lambda () (or *result* *error*)))
                                  *result*)))
                     (cond
                       (*error*
                        (check "标题块首退格不报错" nil (princ-to-string *error*)))
                       ((null snap)
                        (check "标题块首退格后拿到结果" nil "timeout"))
                       (t
                        (check "标题块首退格：光标结果与左键完全相同（位置 + 前缀）"
                               (and (eikonal.document:position=
                                     (getf snap :caret) (getf *after-left* :caret))
                                    (equal (getf snap :prefix) (getf *after-left* :prefix)))
                               (format nil "left=~s/~s backspace=~s/~s"
                                       (getf *after-left* :caret) (getf *after-left* :prefix)
                                       (getf snap :caret) (getf snap :prefix)))
                        (check "标题块首退格：不删除任何字符（标题和后文都在）"
                               (let ((text (getf snap :text)))
                                 (and (equal text text-before)
                                      (search "Section Alpha" text)
                                      (search "After heading." text)))
                               (format nil "len ~d -> ~d" (length text-before)
                                       (length (getf snap :text))))))))))))
           ;; 3. 对照：正文中间的退格仍然删一个字符
           (run-command frame 'eikonal.editor.base::com-probe-bh-control-setup)
           (cond
             (*error*
              (check "正文对照光标不报错" nil (princ-to-string *error*)))
             ((not (equal (getf *result* :ok) t))
              (check "正文对照放好光标" nil (format nil "result=~s" *result*)))
             (t
              (run-command frame 'eikonal.editor.surface::com-document-editor-backspace :expect nil)
              (run-command frame 'eikonal.editor.base::com-probe-bh-snapshot)
              (cond
                (*error*
                 (check "正文退格不报错" nil (princ-to-string *error*)))
                ((null *result*)
                 (check "正文退格后拿到结果" nil "timeout"))
                (t
                 (let ((text (getf *result* :text))
                       (before-text (getf *before-control* :text)))
                   (check "对照：正文中间退格仍然删掉一个字符"
                          (and (= (length text) (1- (length before-text)))
                               (not (equal text before-text)))
                          (format nil "len ~d -> ~d" (length before-text) (length text)))))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (ignore-errors (sb-debug:print-backtrace :count 18))))

(format t "~&@@@ BS-HEADING-START：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 140 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BS-HEADING-START-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BS-HEADING-START-FAILED~%") (uiop:quit 1)))
