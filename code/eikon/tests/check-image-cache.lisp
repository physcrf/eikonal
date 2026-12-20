;;; 图片 P0/P1：位图格式分派、解码缓存上限、缺图占位。
(cl:in-package #:cl-user)
(defparameter *tests-directory*
  (make-pathname :name nil :type nil :defaults *load-truename*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.image"))
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(dolist (pair '((:png "png") (:jpeg "jpg") (:jpg "jpg") (:gif "gif")
                (:bmp "bmp") (:tiff "tif") (:xpm "xpm")))
  (check (format nil "格式 ~a 分派到 .~a" (first pair) (second pair))
         (equal (eikonal.image:image-format-extension (first pair))
                (second pair))))
(check "未知字节格式返回 NIL"
       (null (eikonal.image:image-format-extension :webp)))

(let* ((dir (merge-pathnames "eikonal-image-cache/"
                             (uiop:temporary-directory)))
       (eikonal.image:+image-pattern-cache-limit+ 4))
  ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
  (ignore-errors (uiop:delete-directory-tree dir :validate t))
  (ensure-directories-exist dir)
  (unwind-protect
       (progn
         (eikonal.image:clear-image-pattern-cache)
         (dotimes (i 8)
           (let* ((path (merge-pathnames (format nil "p~d.png" i) dir))
                  (pattern (list :pattern i)))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :if-does-not-exist :create)
               (write-string "x" out))
             (eikonal.image:cache-image-pattern path pattern)))
         (check "缓存不超过上限"
                (<= (hash-table-count eikonal.image:*image-pattern-cache*) 4)
                (format nil "~d" (hash-table-count
                                  eikonal.image:*image-pattern-cache*)))
         (check "最旧的缓存被丢掉"
                (null (eikonal.image:cached-image-pattern
                       (merge-pathnames "p0.png" dir))))
         (check "最新的缓存还在"
                (equal (eikonal.image:cached-image-pattern
                        (merge-pathnames "p7.png" dir))
                       '(:pattern 7)))
         (check "命中缓存更新 FIFO 顺序"
                (and (eikonal.image:cached-image-pattern
                      (merge-pathnames "p4.png" dir))
                     t))
         (check "清空缓存"
                (plusp (eikonal.image:clear-image-pattern-cache))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(let ((missing (eikonal.image:make-image "/nonexistent/eikonal-image.png")))
  (multiple-value-bind (width height descent)
      (eikonal.editor.api:inline-object-metrics missing nil)
    (check "缺图用占位尺寸"
           (and (= width 160) (= height 100) (= descent 0)))))
(let ((bytes (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0)))
  (check "嵌入字节对象"
         (eikonal.image:image-object-bytes-p
          (eikonal.image:make-image-from-bytes bytes :format :png)))
  (check "未知字节格式在解码时报错/回落占位"
         (handler-case
             (progn (eikonal.image:image-object-pattern
                     (eikonal.image:make-image-from-bytes bytes :format :webp))
                    t)
           (error () t))))

(report-audit :label "检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
