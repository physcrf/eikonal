;;;; eikonal.export 审计：极小的 check 框架（不依赖 eikonal 的 dev/audits）。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.export.tests
  (:use #:common-lisp)
  (:local-nicknames
   (#:exp #:eikonal.export))
  (:export
   #:run-export-tests
   #:check
   #:check-equal
   #:*checks*
   #:*failures*
   #:*test-directory*
   #:test-pathname
   #:make-test-document
   #:png-dimensions
   #:svg-well-formed-p))

(in-package #:eikonal.export.tests)

(defparameter *checks* 0)
(defparameter *failures* 0)

(defparameter *test-directory*
  (merge-pathnames "eikonal-export-tests/" (uiop:temporary-directory)))

(defun test-pathname (name)
  (ensure-directories-exist *test-directory*)
  (merge-pathnames name *test-directory*))

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun check-equal (name actual expected)
  (check name (equal actual expected)
         (unless (equal actual expected)
           (format nil "得到 ~s，期望 ~s" actual expected))))

(defun make-test-document (&key (paragraphs 0))
  "一个含标题、富文本段落与可选长正文的 document。"
  (let ((nodes
          (list
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "EX1 export test"))
            :attributes '(:level 1))
           (eikonal.document:make-block
            :paragraph
            (list (eikonal.document:make-text-run "A paragraph with ")
                  (eikonal.document:make-text-run "bold" :attributes '(:bold t))
                  (eikonal.document:make-text-run " and ")
                  (eikonal.document:make-text-run "italic" :attributes '(:italic t))
                  (eikonal.document:make-text-run " and ")
                  (eikonal.document:make-text-run "code" :attributes '(:code t))
                  (eikonal.document:make-text-run "."))))))
    (setf nodes
          (append nodes
                  (loop for i from 1 to paragraphs
                        collect (eikonal.document:make-block
                                 :paragraph
                                 (list (eikonal.document:make-text-run
                                        (format nil "Paragraph ~d: the quick brown fox jumps over the lazy dog. ~a"
                                                i (make-string 40 :initial-element #\x))))))))
    (eikonal.document:make-simple-document :nodes nodes)))

(defun png-dimensions (pathname)
  "从 IHDR 读 PNG 的 (values 宽 高)，不依赖图像库。"
  (with-open-file (stream pathname :direction :input
                                   :element-type '(unsigned-byte 8))
    (let ((signature (make-array 8 :element-type '(unsigned-byte 8)))
          (length-bytes (make-array 4 :element-type '(unsigned-byte 8)))
          (type-bytes (make-array 4 :element-type '(unsigned-byte 8)))
          (width-bytes (make-array 4 :element-type '(unsigned-byte 8)))
          (height-bytes (make-array 4 :element-type '(unsigned-byte 8))))
      (read-sequence signature stream)
      (unless (equalp signature #(137 80 78 71 13 10 26 10))
        (error "~a 不是 PNG" pathname))
      (read-sequence length-bytes stream)
      (read-sequence type-bytes stream)
      (unless (string= (map 'string #'code-char type-bytes) "IHDR")
        (error "~a 的第一个块不是 IHDR" pathname))
      (read-sequence width-bytes stream)
      (read-sequence height-bytes stream)
      (labels ((be32 (bytes)
                 (loop for byte across bytes
                       for value = byte then (+ (* value 256) byte)
                       finally (return value))))
        (values (be32 width-bytes) (be32 height-bytes))))))

(defun svg-well-formed-p (text)
  "极简 SVGs 结构检查：一个 <svg> 根、开闭标签数量配平、没有裸 &。"
  (and (search "<svg " text)
       (search "</svg>" text)
       (= (count-substring "<text " text) (count-substring "</text>" text))
       (null (search "& " text))
       (null (search "/%>" text))))

(defun count-substring (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

(defun run-export-tests ()
  (setf *checks* 0 *failures* 0)
  (format t "~&=== eikonal.export tests ===~%")
  (page-model-tests)
  (png-tests)
  (svg-tests)
  (outline-parity-tests)
  (golden-tests)
  (dependency-tests)
  (format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
  (when (zerop *failures*)
    (format t "~&@@@ EXPORT-OK~%"))
  (zerop *failures*))
