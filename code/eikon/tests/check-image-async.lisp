;;; eikonal.image I5 第 2 步：异步解码。
;;;
;;;   sbcl --non-interactive --load tests/check-image-async.lisp
;;;
;;; 用 1x1 PNG 字节字面量写临时文件：尺寸从文件头就能读出来（不用解码），异步对象
;;; 第一次度量因此不阻塞；线程解完把状态置 :DONE 并（有编辑器时）请求重画。
(cl:in-package #:cl-user)
(require :asdf)
(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load (merge-pathnames "test-support.lisp" *tests-directory*))
;; bootstrap 默认把编译产物写进 ../eikonal/_eikonal-fasl/；本仓库独立构建，改落自己的。
(let ((fasl (merge-pathnames "_eikonal-fasl/" *root*)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration)))
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image"))


(defparameter +red-png+
  (make-array 69 :element-type '(unsigned-byte 8)
              :initial-contents
              '(137 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82 0 0 0 1 0 0 0 1
                8 2 0 0 0 144 119 83 222 0 0 0 12 73 68 65 84 120 156 99
                248 207 192 0 0 3 1 1 0 201 254 146 239 0 0 0 0 73 69 78
                68 174 66 96 130)))

(let ((path (merge-pathnames "eikonal-image-async.png"
                             (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (with-open-file (out path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :element-type '(unsigned-byte 8))
           (write-sequence +red-png+ out))
         (let ((object (eikonal.image:make-image path :async t)))
           (check "异步对象标记为 async"
                  (eikonal.image:image-object-async-p object))
           (multiple-value-bind (width height descent)
               (eikonal.editor.api:inline-object-metrics object nil)
             (check "异步对象度量走文件头、不解码"
                    (and (= width 1) (= height 1) (= descent 0))
                    (format nil "~dx~d" width height)))
           (check "解码前状态是 idle"
                  (eq (eikonal.image:image-object-decode-state object) :idle))
           (eikonal.image:image-object-start-async-decode object)
           (check "启动后状态是 running 或已完成"
                  (member (eikonal.image:image-object-decode-state object)
                          '(:running :done)))
           (check "等待后解码完成"
                  (eq (eikonal.image:image-object-wait object :timeout 20) :done))
           (check "解码后拿到 pattern"
                  (not (null (eikonal.image:image-object-pattern object)))))
         (let ((sync (eikonal.image:make-image path)))
           (check "同步对象默认非异步"
                  (not (eikonal.image:image-object-async-p sync)))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (delete-file path))))

(report-audit :label "图片异步解码检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
