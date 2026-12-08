;;; check-heading-ramp.lisp --- T2 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-heading-ramp.lisp
;;;
;;; The document ramp is 1.50/1.30/1.15 and the chat ramp is 1.15/1.08/1.04;
;;; both are selected by :MESSAGE.  This checks the actual text styles the
;;; typesetter will use, not just the token table.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun heading-style (level &key message)
  (eikonal.typesetting.clim::text-attributes-text-style
   (append (list :heading-level level)
           (when message '(:message 0)))
   (eikonal.typesetting.clim::make-render-context
    :text-style (eikonal.clim:make-text-style :fix :roman 20))
   nil))

(defun size (level &key message)
  (eikonal.clim:text-style-size (heading-style level :message message)))

(check "doc H1 ratio 1.50" (= 30 (size 1)))
(check "doc H2 ratio 1.30" (= 26 (size 2)))
(check "doc H3 ratio 1.15" (= 23 (size 3)))
(check "doc H1 > H2 > H3 > body" (> (size 1) (size 2) (size 3) 20))
(check "chat H1 stays 1.15" (= 23 (size 1 :message t)))
(check "chat H2 stays 1.08" (= 22 (size 2 :message t)))
(check "chat is smaller than doc at H1" (< (size 1 :message t) (size 1)))
(check "chat H1 > chat H2 > body" (> (size 1 :message t) (size 2 :message t) 20))

;;; --- V0: the layout side, not just the style token table --------------------
;;;
;;; The old probe only compared text-style sizes.  A heading ramp can be right
;;; while line boxes overlap; these checks typeset a real markdown document on a
;;; raster stream and look at the boxes and the paragraph spacing.

(defun probe-document ()
  (eikonal.markdown:make-markdown-tree-document
   (format nil "# 一级~%## 二级~%### 三级~%~%正文第一段。~%~%正文第二段。")))

(defun heading-nodes (document)
  (loop for index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document index)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :heading))
          collect node))

(eikonal.clim.extensions:with-output-to-drawing-stream
    (stream :raster :pattern :width 600 :height 400)
  (let* ((document (probe-document))
         (nodes (heading-nodes document))
         (eikonal.editor.surface:*document-surface-style-stream* stream)
         (eikonal.editor.surface:*document-surface-style-base-context*
           (eikonal.typesetting.clim::make-render-context
            :text-style (eikonal.clim:make-text-style :fix :roman 20)))
         (eikonal.editor.base::*font-size* 20)
         (metrics (eikonal.editor.base:make-clim-metrics stream))
         (layout (eikonal.typesetting:typeset-document
                  document metrics :width 500
                  :style-context #'eikonal.editor.surface:document-surface-style-context
                  :paragraph-style
                  #'eikonal.editor.surface:document-surface-default-paragraph-style))
         (lines (coerce (eikonal.typesetting:layout-lines layout) 'list)))
    (check "doc-heading typesets three heading blocks"
           (= 3 (length nodes))
           (format nil "~d" (length nodes)))
    (check "heading line boxes do not overlap"
           (loop for (line next) on lines
                 while next
                 always (<= (+ (eikonal.typesetting:line-box-y line)
                               (eikonal.typesetting:box-height line))
                            (eikonal.typesetting:line-box-y next)))
           (format nil "~s"
                   (mapcar (lambda (line)
                             (list (eikonal.typesetting:line-box-y line)
                                   (eikonal.typesetting:box-height line)))
                           lines)))
    (let ((styles (mapcar (lambda (node)
                            (eikonal.editor.surface:document-surface-default-paragraph-style
                             (list node) 500))
                          nodes)))
      (check "heading blocks ask for before/after space"
             (every (lambda (style)
                      (and (plusp (or (getf style :before) 0))
                           (plusp (or (getf style :after) 0))))
                    styles)
             (format nil "~s" styles)))
    (check "the three heading lines are separated in y"
           (let ((head-lines (subseq lines 0 3)))
             (loop for (line next) on head-lines
                   while next
                   always (> (- (eikonal.typesetting:line-box-y next)
                                (+ (eikonal.typesetting:line-box-y line)
                                   (eikonal.typesetting:box-height line)))
                             0)))
           (format nil "~s"
                   (mapcar (lambda (line)
                             (eikonal.typesetting:line-box-y line))
                           (subseq lines 0 3))))))

(finish "HEADING-RAMP")
