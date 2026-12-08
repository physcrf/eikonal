;;; check-source-forms.lisp --- SF1 manual probe (not part of make test).
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-source-forms.lisp
;;;
;;; Covers SF1's exit criteria:
;;;   1. comments/strings/#| |#/#;/#+ fixtures index with correct spans/names and
;;;      no form is evaluated;
;;;   2. replacing one defun leaves every byte outside the span intact and the
;;;      result compiles with zero warnings;
;;;   3. dry-run changes neither revision nor file;
;;;   4. a stale revision is refused and nothing is written;
;;;   5. one undo restores the pre-replacement text;
;;;   6. an unopened file is opened first, never written to disk;
;;;   7. a form after the first unreadable form is refused (SOURCE_UNREADABLE).
;;;
;;; Exits 0 with `@@@ SOURCE-FORMS-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* (merge-pathnames "../../"
                                      (uiop:pathname-directory-pathname
                                       *load-truename*)))
(defparameter *state* (merge-pathnames "_eikonal-fasl/sf1-probe-state/" *root*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal sf1 probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 15))
(defun query (op args)
  (on-frame (lambda ()
              (eikonal.editor.platform:platform-query op args *frame*))))

(defun file-text (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (loop for character = (read-char in nil nil)
            while character
            do (write-char character out)))))

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out))
  (sb-posix:chmod (namestring path) #o644)
  path)

(defun failed-code (thunk)
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.editor.platform:editor-edit-error (condition)
      (eikonal.editor.platform:editor-edit-error-code condition))
    (error (condition)
      (format nil "~a" condition))))

(defparameter *forms-source*
  "(in-package :cl-user)

;; keep this comment: it belongs to the file, not to ALPHA
(defun alpha (x)
  \"alpha doc\"
  (+ x 1))

#| a block comment before *BETA* |#
(defparameter *beta* '(1 2))

; tail comment before GAMMA
(defun gamma () :gamma)

#+eikonal (error \"SF1-PROBE-EVALUATED\")
#-eikonal (defun conditional-only () :absent)
")

(defparameter *forms-path* (write-file (merge-pathnames "forms.lisp" *state*)
                                       *forms-source*))
(defparameter *unreadable-path*
  (write-file (merge-pathnames "unreadable.lisp" *state*)
              "(in-package :cl-user)
(defun before-unreadable () :ok)
(defun broken (
"))

(defparameter *text* nil)

(defun buffer-text ()
  (on-frame (lambda ()
              (eikonal.document:document-plain-text
               (eikonal.editor.platform:editor-edit-target
                (namestring *forms-path*) *frame*)))))
(defun target ()
  (on-frame (lambda ()
              (eikonal.editor.platform:editor-edit-target
               (namestring *forms-path*) *frame*))))



(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors
                                            (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)

       ;; --- 6a: the file is not open before the first query -----------------
       (check "6 替换前文件未打开" (null (target)))

       ;; --- 1: outline, comments, no eval ----------------------------------
       (let* ((row (query :lisp-source-outline
                          (list :path (namestring *forms-path*))))
              (forms (getf row :forms)))
         (setf *text* *forms-source*)
         (check "1 outline 成功" (= (length forms) 5)
                (format nil "~s" row))
         (check "1 读到预期 5 个顶层 form" (= (length forms) 5)
                (format nil "~s" (mapcar (lambda (form) (getf form :name)) forms)))
         (let ((feature-p (and (member :eikonal *features*) t)))
           (check "1 name/kind/package 正确"
                  (and (equal (mapcar (lambda (form) (getf form :name)) forms)
                              (if feature-p
                                  '("CL-USER" "ALPHA" "*BETA*" "GAMMA" NIL)
                                  '("CL-USER" "ALPHA" "*BETA*" "GAMMA"
                                    "CONDITIONAL-ONLY")))
                       (equal (mapcar (lambda (form) (getf form :kind)) forms)
                              (if feature-p
                                  '(:in-package :defun :defparameter :defun :error)
                                  '(:in-package :defun :defparameter :defun :defun))))))
         (let ((alpha (second forms)))
           (check "1 ALPHA 区间不含前置注释"
                  (string= (subseq *text* (getf alpha :start) (getf alpha :end))
                           "(defun alpha (x)
  \"alpha doc\"
  (+ x 1))"))
           (check "1 行号从 1 开始"
                  (and (= (getf alpha :start-line) 4)
                       (= (getf alpha :end-line) 6))))
         (check "1 #| |# 注释外置"
                (string= (subseq *text* (getf (third forms) :start)
                                 (getf (third forms) :end))
                         "(defparameter *beta* '(1 2))"))
         (let ((span (subseq *text* (getf (fifth forms) :start)
                             (getf (fifth forms) :end))))
           (check "1 条件读按本 image 的 features"
                  (if (member :eikonal *features*)
                      (search "(error \"SF1-PROBE-EVALUATED\")" span)
                      (search "(defun conditional-only () :absent)" span))
                  (format nil "span=~s" span))))

       ;; --- 1b: no evaluation ----------------------------------------------
       (let* ((row (eikonal.editor.platform:eval-compile-file *forms-path*))
              (definitions (getf row :definitions)))
         (check "1 outline/compile 没有求值 (error ...) 形式"
                (eq (getf row :status) :ok)
                (format nil "~s" row))
         (check "1 编译诊断与 outline 共享定义表"
                (and (find "ALPHA" definitions :key (lambda (item) (getf item :name))
                           :test #'string=)
                     (find "*BETA*" definitions :key (lambda (item) (getf item :name))
                           :test #'string=))))

       ;; --- 2/6: replace an unopened file's defun --------------------------
       (let* ((row (query :lisp-source-outline
                          (list :path (namestring *forms-path*))))
              (stamp (getf row :revision))
              (gamma (find "GAMMA" (getf row :forms)
                           :key (lambda (form) (getf form :name))
                           :test #'string=))
              (start (getf gamma :start))
              (end (getf gamma :end))
              (new-text "(defun gamma () :changed)")
              (expected (concatenate 'string
                                     (subseq *text* 0 start)
                                     new-text
                                     (subseq *text* end)))
              (disk-before (file-text *forms-path*)))
         (check "6a 未打开时 revision 是文件 stamp" (integerp stamp))
         (let ((result (query :lisp-source-replace-form
                              (list :path (namestring *forms-path*)
                                    :name "gamma"
                                    :revision stamp
                                    :new-text new-text))))
           (check "2 未打开的文件替换成功"
                  (and (eq (getf result :status) :ok)
                       (= (getf result :revision-after)
                          (1+ (getf result :revision-before))))
                  (format nil "~s" result)))
         (check "2 缓冲区已打开但不是磁盘写入"
                (and (target)
                     (string= (file-text *forms-path*) disk-before)))
         (check "2 目标区间外逐字节不变"
                (string= (buffer-text) expected))
         (let* ((temp (merge-pathnames "compiled.lisp" *state*))
                (row (progn (write-file temp (buffer-text))
                            (eikonal.editor.platform:eval-compile-file temp))))
           (check "2 替换结果编译 0 warning"
                  (and (eq (getf row :status) :ok)
                       (not (getf row :warnings-p))
                       (not (getf row :failure-p)))
                  (format nil "~s" (getf row :warnings)))))

       ;; --- 3: dry-run ------------------------------------------------------
       (let* ((row (query :lisp-source-outline
                          (list :path (namestring *forms-path*))))
              (revision (getf row :revision))
              (text-before (buffer-text))
              (disk-before (file-text *forms-path*))
              (preview (query :lisp-source-replace-form
                              (list :path (namestring *forms-path*)
                                    :name "alpha"
                                    :revision revision
                                    :new-text "(defun alpha () :preview)"
                                    :dry-run t))))
         (check "3 dry-run 返回 diff 与旧/新文本"
                (and (getf preview :dry-run)
                     (search "defun alpha" (getf preview :old-text))
                     (search "defun alpha () :preview" (getf preview :new-text))
                     (plusp (length (or (getf preview :diff) "")))))
         (check "3 dry-run 不改 revision" (= revision (getf preview :revision)))
         (check "3 dry-run 不改缓冲区/文件"
                (and (string= (buffer-text) text-before)
                     (string= (file-text *forms-path*) disk-before))))

       ;; --- 4: stale revision ----------------------------------------------
       (let* ((row (query :lisp-source-outline
                          (list :path (namestring *forms-path*))))
              (stale (1- (getf row :revision)))
              (text-before (buffer-text))
              (code (failed-code
                     (lambda ()
                       (query :lisp-source-replace-form
                              (list :path (namestring *forms-path*)
                                    :name "alpha" :revision stale
                                    :new-text "(defun alpha () :stale)"))))))
         (check "4 过期 revision 被拒绝（DOCUMENT_CHANGED）"
                (equal code "DOCUMENT_CHANGED") (format nil "~a" code))
         (check "4 拒绝后没有写入" (string= (buffer-text) text-before)))

       ;; --- 5: one undo -----------------------------------------------------
       (let* ((row (query :lisp-source-outline
                          (list :path (namestring *forms-path*))))
              (revision (getf row :revision))
              (text-before (buffer-text)))
         (query :lisp-source-replace-form
                (list :path (namestring *forms-path*)
                      :name "alpha" :revision revision
                      :new-text "(defun alpha () :replaced)"))
         (check "5 替换确实改了文本"
                (not (string= (buffer-text) text-before)))
         (on-frame (lambda () (eikonal.document:document-undo (target))))
         (check "5 一次 undo 复原到替换前" (string= (buffer-text) text-before)))

       ;; --- 7: unreadable form ---------------------------------------------
       (let* ((row (query :lisp-source-outline
                         (list :path (namestring *unreadable-path*))))
              (code (failed-code
                     (lambda ()
                       (query :lisp-source-replace-form
                              (list :path (namestring *unreadable-path*)
                                    :name "after-unreadable"
                                    :revision (getf row :revision)
                                    :new-text "(defun after-unreadable () :no)"))))))
         (check "7 outline 报告 unreadable-at"
                (and (integerp (getf row :unreadable-at))
                     (= (length (getf row :forms)) 2))
                (format nil "~s" row))
         (check "7 未读完之后的替换被拒绝（SOURCE_UNREADABLE）"
                (equal code "SOURCE_UNREADABLE") (format nil "~a" code))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors
      (eikonal.clim:disown-frame (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SOURCE-FORMS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SOURCE-FORMS-FAILED~%") (uiop:quit 1)))
