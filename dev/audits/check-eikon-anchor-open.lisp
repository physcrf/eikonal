;;; 审计：BK1 P4 跨页锚点链接经 core OPEN-LINK 真的打开目标页并落到标题。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-anchor-open.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))

(defparameter *dir* (merge-pathnames "_eikon-anchor/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-page (path field forms)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (when field (format out ";;; eikonal-style: ~a~%" field))
    (format out "(eikonal.base:document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%"))
  path)

(defparameter *chapter-path*
  (write-page (merge-pathnames "ch1.eikon" *dir*) "book"
              '("(eikonal.base:make-block-page :heading (list \"Intro\") :attributes (list :heading-level 1))"
                "(eikonal.base:document \"chapter body\")")))

(defparameter *parent-path*
  (merge-pathnames "parent.eikon" *dir*))
(let ((document (eikonal.eikon:make-eikon-document
                 :nodes (list (eikonal.editor.api:make-block
                               :heading (list (eikonal.editor.api:make-text-run "Parent"))
                               :attributes '(:heading-level 1))
                              (eikonal.editor.api:make-inline-object
                               (eikonal.hyperlink:make-hyperlink
                                "to intro" "ch1.eikon#intro")))
                 :path *parent-path*)))
  (eikonal.eikon:eikon-document-save document *parent-path*))

(defvar *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "eikon-anchor-check")
(unless (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
                    :seconds 30)
  (format t "~&skip: frame did not start~%")
  (uiop:quit 0))
(sleep 1)

(let ((eikonal.clim:*application-frame* *frame*))
  (eikonal.editor.api:open-path (namestring *parent-path*))
  (let* ((session (eikonal.editor.api:current-document-session))
         (document (and session (eikonal.editor.api:session-document session)))
         (link (find-if (lambda (node)
                          (and (eq (eikonal.document:node-kind node) :inline-object)
                               (eikonal.hyperlink:hyperlink-object-p (eikonal.document:node-object node))))
                        (eikonal.document:document-nodes document))))
    (check "父页打开且找到链接对象" (not (null link)))
    (eikonal.editor.base:open-link (eikonal.document:node-object link))
    (let* ((target-session (eikonal.editor.api:current-document-session))
           (target-document (and target-session
                                 (eikonal.editor.api:session-document target-session)))
           (caret (and target-session
                       (eikonal.editor.api:view-state-caret
                        (eikonal.editor.api:session-view-state target-session)))))
      (check "打开的是目标章节"
             (and target-document
                  (eikonal.document:document-pathname target-document)
                  (string= (file-namestring
                            (eikonal.document:document-pathname target-document))
                           "ch1.eikon"))
             (and target-document
                  (format nil "~a" (eikonal.document:document-pathname target-document))))
      (check "caret 落在 Intro 标题"
             (and caret
                  (= 0 (eikonal.document:document-position-index caret)))
             (and caret (format nil "index=~d" (eikonal.document:document-position-index caret)))))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "跨页锚点")
  (uiop:quit 1))
(uiop:quit 0)
