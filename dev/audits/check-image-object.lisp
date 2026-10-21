;;; 图片对象的审计：不依赖 bitmap reader（缺图时也应能存/读/度量）。
;;;
;;;   sbcl --non-interactive --load check-image-object.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.image" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (image (eikonal.image:make-image "missing.png" :alt "alt text")))
  (eikonal.editor.base:insert-document buffer (list "see " image))
  (check "图片是缓冲区的单个 item"
         (not (null (find-if (lambda (item)
                               (typep item 'eikonal.image:image-object))
                             (coerce (eikonal.cluffer:items
                                      (eikonal.cluffer:find-line buffer 0))
                                     'list)))))
  (multiple-value-bind (width height)
      (eikonal.editor.base:inline-object-metrics image nil)
    (check "缺图时给占位尺寸"
           (and (= 160 width) (= 100 height))
           (format nil "~dx~d" width height)))
  (let* ((text (with-output-to-string (stream)
                 (eikonal.base:write-document-to-stream buffer stream)))
         (back (with-input-from-string (stream text)
                 (eikonal.base:load-document-from-stream stream)))
         (element (find-if (lambda (item)
                             (typep item 'eikonal.image:image-object))
                           (eikonal.base:document-elements back))))
    (check "写进 .eik 再读回仍是 image-object" (not (null element)))
    (check "相对来源原样保留"
           (and element
                (string= "missing.png"
                         (eikonal.image:image-object-source element))))
    (check "alt 保留"
           (and element
                (string= "alt text" (eikonal.image:image-object-alt element))))
    (check "对象缓冲区里可以改纯字符段"
           (let ((buffer (eikonal.base:make-empty-standard-buffer)))
             (eikonal.editor.base:insert-document
              buffer (list "see " image " tail"))
             (and (string= "see #<IMAGE-OBJECT \"missing.png\" \"alt text\"> end"
                           (eikonal.editor.base::apply-editor-text-edit
                            buffer "tail" "end"))
                  (= 1 (loop for line-number from 0
                                below (eikonal.cluffer:line-count buffer)
                              sum (count-if
                                   (lambda (item) (not (characterp item)))
                                   (coerce (eikonal.cluffer:items
                                            (eikonal.cluffer:find-line buffer line-number))
                                           'list)))))))
    (check "改 alt 只改对象字段，文档形式跟着变"
           (let ((object (eikonal.image:make-image "x.png" :alt "old")))
             (let ((before (eikonal.base:document-form (list object))))
               (setf (eikonal.image:image-object-alt object) "new")
               (let ((after (eikonal.base:document-form (list object))))
                 (and (not (equal before after))
                      (search "new" (princ-to-string after)))))))
    (check "候选路径解析缓存"
           (let ((path #p"/tmp/eikonal-audit-candidate.png"))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence #(1 2 3) out))
             (let ((object (eikonal.image:make-image
                            (list "missing.png" "/tmp/eikonal-audit-candidate.png"))))
               (prog1 (string= "/tmp/eikonal-audit-candidate.png"
                               (namestring (eikonal.image:image-object-candidate-path object)))
                 (eikonal.image:refresh-image-object object)
                 (delete-file path)))))
    (check "候选路径跨对象共享"
           (let ((path #p"/tmp/eikonal-audit-shared.png"))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence #(1 2 3) out))
             (let ((a (eikonal.image:make-image
                       (list "missing.png" "/tmp/eikonal-audit-shared.png")))
                   (b (eikonal.image:make-image
                       (list "missing.png" "/tmp/eikonal-audit-shared.png"))))
               (prog1 (equal (namestring (eikonal.image:image-object-candidate-path a))
                             (namestring (eikonal.image:image-object-candidate-path b)))
                 (delete-file path)))))
    (check "候选路径列表 round-trip"
           (let* ((object (eikonal.image:make-image
                           '("missing-a.png" "missing-b.png") :alt "x"))
                  (buffer (eikonal.base:make-empty-standard-buffer)))
             (eikonal.editor.base:insert-document buffer (list object))
             (let* ((text (with-output-to-string (stream)
                            (eikonal.base:write-document-to-stream buffer stream)))
                    (back (with-input-from-string (stream text)
                            (eikonal.base:load-document-from-stream stream)))
                    (element (find-if (lambda (item)
                                        (typep item 'eikonal.image:image-object))
                                      (eikonal.base:document-elements back))))
               (and element
                    (equal '("missing-a.png" "missing-b.png")
                           (eikonal.image:image-object-source element))))))
    (check "光标在图片前也能被找到"
           (let* ((object (eikonal.image:make-image "x.png" :alt "a"))
                  (buffer (eikonal.base:make-empty-standard-buffer)))
             (eikonal.editor.base:insert-document buffer (list "x " object))
             (eikonal.text.editing:move-cursor-to-line
              (eikonal.text.editing:point buffer) 0 2)
             (eq object (eikonal.image:image-object-at-point buffer))))
    (check "光标处图片能被找到"
           (let* ((object (eikonal.image:make-image "x.png" :alt "a"))
                  (buffer (eikonal.base:make-empty-standard-buffer)))
             (eikonal.editor.base:insert-document buffer (list "see " object))
             (eq object (eikonal.image:image-object-at-point buffer))))
    (check "刷新图片清掉解码失败缓存"
           (let ((object (eikonal.image:make-image "missing.png")))
             (eikonal.editor.base:inline-object-metrics object nil)
             (and (eikonal.image::%pattern-tried-p object)
                  (progn (eikonal.image:refresh-image-object object)
                         (not (eikonal.image::%pattern-tried-p object))))))
    (check "嵌入字节来源 round-trip"
           (let* ((bytes (vector 1 2 3 4))
                  (object (eikonal.image:make-image-from-bytes bytes :format :png))
                  (source (eikonal.base:make-empty-standard-buffer)))
             (eikonal.editor.base:insert-document source (list object))
             (let* ((text (with-output-to-string (stream)
                            (eikonal.base:write-document-to-stream source stream)))
                    (back (with-input-from-string (stream text)
                            (eikonal.base:load-document-from-stream stream)))
                    (element (find-if (lambda (item)
                                        (typep item 'eikonal.image:image-object))
                                      (eikonal.base:document-elements back))))
               (and element
                    (eikonal.image:image-object-bytes-p element)
                    (equalp bytes (eikonal.image:image-object-source element))
                    (eq :png (eikonal.image:image-object-format element))))))
    (check "解析路径按文档目录解成绝对路径"
           (and element
                (uiop:absolute-pathname-p
                 (eikonal.image::%resolved-source element))))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%@@@ DONE~%" *checks* *failures*)
(finish-output)
