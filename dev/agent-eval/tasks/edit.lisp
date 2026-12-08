;;; tasks/edit.lisp --- AE1 edit group.
(in-package #:eikonal.agent-eval)

(defparameter *edit-source* "(in-package :cl-user)

;; keep this comment outside ALPHA
(defun alpha (x)
  (+ x 1))

(defun beta () :beta)

(defun gamma () :gamma)
")

(defun edit-outline ()
  (tool-call :lisp-source-outline (list :path (namestring *current-file*))))

(add-task
 (make-task
  :name "source-form" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-form.lisp" *edit-source*))))
  :call (lambda ()
          (tool-call :lisp-source-form
                     (list :path (namestring *current-file*) :name "alpha")))
  :expect (lambda (row)
            (if (search "(defun alpha (x)" (or (getf row :text) ""))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "source-dry-run" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-dry.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((outline (edit-outline))
                 (revision (getf outline :revision))
                 (before (buffer-text *current-file*))
                 (preview (tool-call :lisp-source-replace-form
                                     (list :path (namestring *current-file*)
                                           :name "gamma"
                                           :revision revision
                                           :new-text "(defun gamma () :preview)"
                                           :dry-run t))))
            (list :revision revision :preview preview
                  :before before :after (buffer-text *current-file*))))
  :expect (lambda (r)
            (let ((preview (getf r :preview)))
              (if (and (getf preview :dry-run)
                       (= (getf r :revision) (getf preview :revision))
                       (equal (getf r :before) (getf r :after))
                       (plusp (length (or (getf preview :diff) ""))))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))

(add-task
 (make-task
  :name "source-replace-defun" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-replace.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((original (read-file *current-file*))
                 (outline (edit-outline))
                 (revision (getf outline :revision))
                 (gamma (form-by-name outline "gamma"))
                 (start (getf gamma :start))
                 (end (getf gamma :end))
                 (new-text "(defun gamma () :changed)")
                 (expected (concatenate 'string
                                        (subseq original 0 start)
                                        new-text
                                        (subseq original end)))
                 (result (tool-call :lisp-source-replace-form
                                    (list :path (namestring *current-file*)
                                          :name "gamma"
                                          :revision revision
                                          :new-text new-text))))
            (list :result result :revision revision :expected expected
                  :text (buffer-text *current-file*)
                  :disk (read-file *current-file*)
                  :original original)))
  :expect (lambda (r)
            (let ((result (getf r :result)))
              (if (and (eq (getf result :status) :ok)
                       (= (getf result :revision-after) (1+ (getf r :revision)))
                       (= (getf result :undo-count) 1)
                       (equal (getf r :text) (getf r :expected))
                       (equal (getf r :disk) (getf r :original)))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))

(add-task
 (make-task
  :name "source-stale-revision" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-stale.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((outline (edit-outline))
                 (stale (1- (getf outline :revision)))
                 (before (buffer-text *current-file*))
                 (code (handler-case
                           (progn
                             (tool-call :lisp-source-replace-form
                                        (list :path (namestring *current-file*)
                                              :name "alpha" :revision stale
                                              :new-text "(defun alpha () :stale)"))
                             nil)
                         (eikonal.editor.platform:editor-edit-error (condition)
                           (eikonal.editor.platform:editor-edit-error-code condition)))))
            (list :code code :before before :after (buffer-text *current-file*))))
  :expect (lambda (r)
            (if (and (equal (getf r :code) "DOCUMENT_CHANGED")
                     (equal (getf r :before) (getf r :after)))
                (values t nil)
                (values nil (format nil "~s" r))))))

(add-task
 (make-task
  :name "source-undo-restores" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-undo.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((outline (edit-outline))
                 (revision (getf outline :revision))
                 (before (buffer-text *current-file*)))
            (tool-call :lisp-source-replace-form
                       (list :path (namestring *current-file*)
                             :name "alpha" :revision revision
                             :new-text "(defun alpha () :replaced)"))
            (let ((changed (buffer-text *current-file*)))
              (incf *tool-calls*)       ; the undo entry itself
              (on-frame (lambda () (doc:document-undo (document-for *current-file*))))
              (list :before before :changed changed
                    :after (buffer-text *current-file*)))))
  :expect (lambda (r)
            (if (and (not (equal (getf r :before) (getf r :changed)))
                     (equal (getf r :before) (getf r :after)))
                (values t nil)
                (values nil (format nil "~s" r))))))

(add-task
 (make-task
  :name "replaced-form-compiles" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-compile.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((outline (edit-outline))
                 (revision (getf outline :revision)))
            (tool-call :lisp-source-replace-form
                       (list :path (namestring *current-file*)
                             :name "gamma" :revision revision
                             :new-text "(defun gamma () :compiled)"))
            (incf *tool-calls*)         ; compile diagnostics
            (let ((path (merge-pathnames "compiled-edit.lisp" *state*)))
              (with-open-file (out path :direction :output :if-exists :supersede
                                        :external-format :utf-8)
                (write-string (buffer-text *current-file*) out))
              (eikonal.editor.platform:eval-compile-file path))))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (not (getf row :warnings-p))
                     (not (getf row :failure-p)))
                (values t nil)
                (values nil (format nil "~s" (getf row :warnings)))))))

(add-task
 (make-task
  :name "editor-edit-baseline" :group :edit :needs :editor
  :setup (list (lambda ()
                 (setf *current-file* (prepare-file "edit-baseline.lisp" *edit-source*))))
  :call (lambda ()
          (let* ((document (document-for *current-file*))
                 (revision (doc:document-revision document)))
            (incf *tool-calls*)         ; revision read (editor-buffers/document)
            (incf *tool-calls*)         ; edit call
            (let ((result (on-frame
                           (lambda ()
                             (eikonal.editor.platform:editor-edit-in-frame
                              document revision
                              (list (list :op :replace_text
                                          :old "(defun gamma () :gamma)"
                                          :new "(defun gamma () :changed)"))
                              *frame*)))))
              (list :result result :text (buffer-text *current-file*)))))
  :expect (lambda (r)
            (let ((result (getf r :result)))
              (if (and (getf result :revision-after)
                       (search "(defun gamma () :changed)" (getf r :text)))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))
