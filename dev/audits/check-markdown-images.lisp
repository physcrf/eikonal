;;; 审计：Markdown 本地图片默认对象化（M2 / I5 第 1 步）。
;;;
;;;   sbcl --non-interactive --load check-markdown-images.lisp
;;;
;;; 不碰网络：本地 1x1 PNG 由字节字面量写出，eikonal.image 解码后应变成行内对象。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.image" :silent t))

(defparameter +red-png+
  (make-array 69 :element-type '(unsigned-byte 8)
              :initial-contents
              '(137 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82 0 0 0 1 0 0 0 1
                8 2 0 0 0 144 119 83 222 0 0 0 12 73 68 65 84 120 156 99
                248 207 192 0 0 3 1 1 0 201 254 146 239 0 0 0 0 73 69 78
                68 174 66 96 130)))

(let ((path (merge-pathnames "eikonal-markdown-image.png"
                             (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (with-open-file (out path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :element-type '(unsigned-byte 8))
           (write-sequence +red-png+ out))
         (flet ((image-nodes (source)
                  (let* ((document (eikonal.markdown:make-markdown-document source))
                         (nodes (eikonal.document:document-nodes document)))
                    (remove-if-not
                     (lambda (node)
                       (and (typep node 'eikonal.document:inline-object)
                            (eikonal.editor.base:inline-object-p
                             (eikonal.document:node-object node))))
                     nodes))))
           (let ((nodes (image-nodes (format nil "before ![red](~a) after" path))))
             (check "本地图片变成行内对象" (= 1 (length nodes))
                    (format nil "~d" (length nodes)))
             (when nodes
               (check "对象类型是 image-object"
                      (typep (eikonal.document:node-object (first nodes))
                             'eikonal.image:image-object)
                      (format nil "~s" (type-of (eikonal.document:node-object
                                                 (first nodes)))))))
           (check "http 图片仍是文本（不联网）"
                  (null (image-nodes "![x](https://example.com/a.png)")))
           (check "不存在的本地路径仍是文本"
                  (null (image-nodes "![x](/nonexistent/a.png)")))))
    (ignore-errors (delete-file path))))

(unless (report-audit :label "Markdown 图片检查") (uiop:quit 1))
(format t "~&@@@ MARKDOWN-IMAGES-OK~%")
(finish-output)
