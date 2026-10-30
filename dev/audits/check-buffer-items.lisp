;;; 审计 6：缓冲区能不能放非字符 item，渲染层能不能画。
;;;   sbcl --non-interactive --load check-buffer-items.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (cursor (eikonal.text.editing:point buffer)))
  ;; 先放字符，再放一个非字符 item
  (dolist (item (list #\H #\i 42))
    (handler-case (eikonal.cluffer:insert-item cursor item)
      (error (c) (format t "~&@@@ insert-item ~s 失败: ~a~%" item (type-of c)))))
  (format t "~&@@@ 行内容 = ~s~%"
          (eikonal.cluffer:items (eikonal.cluffer:find-line buffer 0)))
  (format t "~&@@@ 元素类型 = ~s~%"
          (array-element-type (eikonal.cluffer:items (eikonal.cluffer:find-line buffer 0))))

  (let* ((view (make-instance 'eikonal.editor.base:line-cache-view
                              :buffer buffer))
         (analyzer (eikonal.base:analyzer view)))
    ;; 分析器（不涉及绘制）能不能处理
    (handler-case
        (progn
          (eikonal.base:update-view-from-analyzer view analyzer)
          (format t "~&@@@ fundamental 分析器: OK~%")
          (let* ((entry (first (eikonal.editor.base:line-prefix analyzer)))
                 (contents (eikonal.editor.base:line-contents entry)))
            (format t "~&@@@ 分析器里的 contents = ~s~%" contents)
            ;; 渲染层做的第一件事（view/fundamental/view.lisp:82）
            (format t "~&@@@ 渲染层的 (coerce contents 'string) -> ~a~%"
                    (handler-case (progn (coerce contents 'string) :ok)
                      (error (c) (list :error (type-of c)))))))
      (error (c) (format t "~&@@@ fundamental 分析器失败: ~a ~a~%" (type-of c) c)))))

(format t "~&@@@ DONE~%")
(finish-output)
;; 这条审计只有打印、没有断言；显式成功退出，满足审计契约。
(uiop:quit 0)
