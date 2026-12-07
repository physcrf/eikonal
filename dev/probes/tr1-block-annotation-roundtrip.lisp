;;; TR1 轨迹二（headless 切片）：块内跨 run 注解 → 保存 → 重开 → 清掉 → 重开。
;;;
;;;   sbcl --non-interactive --load dev/probes/tr1-block-annotation-roundtrip.lisp
;;;
;;; 这不是门禁，也不替代 make test：它回答「块内注解经 .eikon 往返之后，
;;; 文本、注解范围、块结构是否都还在」，失败时打印第一处差异。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(asdf:load-asd (merge-pathnames "../../eikonal.eikon/eikonal.eikon.asd"
                                (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[ — ~a~]~%" (if ok "通过" "失败") name detail))

(defparameter *dir* (merge-pathnames "eikonal-tr1-block/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "block.eikon" *dir*))

(defun position-key (position)
  (list (coerce (eikonal.document:document-position-path position) 'list)
        (eikonal.document:document-position-offset position)))

(defun save (document)
  (with-open-file (out *path* :direction :output :if-exists :supersede
                             :if-does-not-exist :create
                             :external-format :utf-8)
    (eikonal.eikon:write-eikon-document-to-stream document out)))

(defun reload ()
  (let ((eikonal.eikon:*eikon-auto-load-includes* nil))
    (eikonal.eikon:eikon-document-load *path*)))

;; setup: blockquote with two runs; bold spans from the first run into the second.
(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-block
                                :blockquote
                                (list (eikonal.document:make-text-run "ab")
                                      (eikonal.document:make-text-run "cd"))))
                  :path *path*))
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position-path #(0 0) 0)
                    (eikonal.document:make-document-position-path #(0 1) 2)
                    (list :text-style :strong))))
  (eikonal.document:document-add-annotation document annotation)
  (save document)
  (let ((loaded (reload)))
    (check "重开后文本不变"
           (string= "abcd" (eikonal.document:document-plain-text loaded)))
    (let ((block (eikonal.document:document-node-at loaded 0)))
      (check "块结构不变（blockquote + 两个 run）"
             (and (eq :blockquote (eikonal.document:node-block-kind block))
                  (= 2 (length (eikonal.document:node-children block))))))
    (let ((restored (first (eikonal.document:document-annotations loaded))))
      (check "跨 run 注解范围往返"
             (and (equal '((0 0) 0) (position-key (eikonal.document:annotation-start restored)))
                  (equal '((0 1) 2) (position-key (eikonal.document:annotation-end restored)))
                  (equal '(:text-style :strong)
                         (eikonal.document:annotation-attributes restored)))))
    ;; 清掉注解再存/重开：文本与块结构应当不变，注解为零。
    (eikonal.document:document-clear-annotations loaded)
    (save loaded)
    (let ((cleared (reload)))
      (check "清注解后文本与块结构不变"
             (and (string= "abcd" (eikonal.document:document-plain-text cleared))
                  (eq :blockquote
                      (eikonal.document:node-block-kind
                       (eikonal.document:document-node-at cleared 0)))))
      (check "清注解后页面没有注解"
             (null (eikonal.document:document-annotations cleared))))))

(format t "~&@@@ TR1 块内注解：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
