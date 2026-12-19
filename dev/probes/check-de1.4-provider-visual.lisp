;;; check-de1.4-provider-visual.lisp -- DE1.4 real-frame provider sample.
;;;
;;;   SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE=0 \
;;;     sbcl --non-interactive --disable-debugger \
;;;       --load dev/probes/check-de1.4-provider-visual.lisp
;;;
;;; Opens a page containing theorem/lemma/definition/proof, thematic-index
;;; markers/block and glossary entries; checks the frame renders the expected
;;; node kinds and captures a screenshot for author visual confirmation.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de1.4-provider-visual/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(asdf:load-asd (merge-pathnames "../../code/eikon/eikonal.theorem.asd"
                                *load-truename*))
(asdf:load-asd (merge-pathnames "../../code/eikon/eikonal.thematic-index.asd"
                                *load-truename*))
(asdf:load-asd (merge-pathnames "../../code/eikon/eikonal.glossary.asd"
                                *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.theorem" :silent t)
  (ql:quickload "eikonal.thematic-index" :silent t)
  (ql:quickload "eikonal.glossary" :silent t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de1.4-provider-visual-~d.eikon" (random 1000000)))
(defparameter *shot*
  (namestring (merge-pathnames ".scratch/de1.4-provider-visual.ppm"
                               (uiop:getcwd))))
(with-open-file (out *document-path* :direction :output
                     :if-exists :supersede :if-does-not-exist :create
                     :external-format :utf-8)
  (write-string
   "(preamble :version 1 :requires (\"eikonal.theorem\" \"eikonal.thematic-index\" \"eikonal.glossary\") :style :generic)
(document
 (theorem (list \"Theorem body\") :title \"Main theorem\" :label \"thm/a\")
 (lemma (list \"Lemma body\") :label \"lem/a\")
 (definition-block (list \"Definition body\") :label \"def/a\")
 (proof (list \"Proof body\"))
 (block :paragraph (list \"See \" (index-term \"Zeta\") \" and \" (index-term \"Alpha\") \".\"))
 (thematic-index)
 (glossary (list
   (glossary-entry \"Alpha\" (list \"First definition\"))
   (glossary-entry \"Beta\" (list \"Second definition\")))))"
   out))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun layout-text (layout)
  (let ((pieces '()))
    (labels ((walk (box)
               (cond
                 ((typep box 'eikonal.typesetting:text-box)
                  (push (eikonal.typesetting:text-box-string box) pieces))
                 ((typep box 'eikonal.typesetting:block-box)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:line-box)
                  (dolist (child (eikonal.typesetting:line-box-boxes box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:hbox)
                  (dolist (child (eikonal.typesetting:hbox-children box))
                    (walk child)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            do (walk line)))
    (apply #'concatenate 'string (nreverse pieces))))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *missing* -1)
(defvar *node-count* -1)
(defvar *node-kinds* nil)
(defvar *index-terms* nil)
(defvar *layout-text* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de1.4-provider-visual :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.editor.api:session-document session))
               (nodes (and document
                           (coerce (eikonal.document:document-nodes document) 'list))))
          (clrhash eikonal.math.typesetting::*missing-math-glyph-warned*)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (setf cl-user::*missing*
                (hash-table-count
                 eikonal.math.typesetting::*missing-math-glyph-warned*))
          (setf cl-user::*node-count*
                (and document (eikonal.document:document-node-count document)))
          (setf cl-user::*node-kinds*
                (mapcar (lambda (node)
                          (if (typep node 'eikonal.document:block)
                              (eikonal.document:node-block-kind node)
                              (eikonal.document:node-kind node)))
                        nodes))
          (setf cl-user::*layout-text*
                (cl-user::layout-text
                 (eikonal.editor.surface:document-surface-pane-layout pane)))
          (let ((index (find :thematic-index nodes
                             :key (lambda (node)
                                    (and (typep node 'eikonal.document:block)
                                         (eikonal.document:node-block-kind node))))))
            (setf cl-user::*index-terms*
                  (and index
                       (mapcar #'eikonal.document:node-plain-text
                               (coerce (eikonal.document:node-children index)
                                       'list)))))
          (eikonal.editor.platform::frame-screenshot
           frame :path cl-user::*shot*)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal de1.4 provider visual probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de1.4-provider-visual))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "provider 样张没有报错" nil (princ-to-string *error*))
           (progn
             (check "provider 样张页面节点数"
                    (eql *node-count* 7)
                    (format nil "nodes=~s" *node-count*))
             (check "provider 样张顶层 kind 顺序"
                    (equal *node-kinds*
                           '(:theorem :lemma :definition :proof
                             :paragraph :thematic-index :glossary))
                    (format nil "kinds=~s" *node-kinds*))
             (check "provider 样张生成主题索引条目"
                    (equal *index-terms* '("Alpha" "Zeta"))
                    (format nil "terms=~s" *index-terms*))
             (check "provider 样张定理/证明前缀进入实框版面"
                    (and (search "Theorem 1.  Main theorem" *layout-text*)
                         (search "Lemma 1." *layout-text*)
                         (search "Definition 1." *layout-text*)
                         (search "Proof." *layout-text*))
                    *layout-text*)
             (check "provider 样张没有缺字"
                    (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "provider 样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE1.4-PROVIDER-VISUAL：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE1.4-PROVIDER-VISUAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE1.4-PROVIDER-VISUAL-FAILED~%") (uiop:quit 1)))
