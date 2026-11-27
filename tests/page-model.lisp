;;;; 页面模型审计：尺寸、边距、文件名、页号范围。
(in-package #:eikonal.export.tests)

(defun page-model-tests ()
  (format t "~&--- page model ---%")
  (multiple-value-bind (width height) (exp:page-size :a4)
    (check-equal "A4 宽" width 595)
    (check-equal "A4 高" height 842))
  (multiple-value-bind (width height) (exp:page-size "a5")
    (check-equal "字符串纸张名" (list width height) '(420 595)))
  (multiple-value-bind (width height) (exp:page-size '(300 400))
    (check-equal "自定义尺寸" (list width height) '(300 400)))
  (check "未知纸张报 export-error"
         (handler-case (progn (exp:page-size :no-such-paper) nil)
           (exp:export-error () t)))
  (let ((page (exp:make-page :width 595 :height 842
                             :margins '(56 56 56 56))))
    (check-equal "内容宽 = 页宽 - 左右边距" (exp:page-content-width page) 483)
    (check-equal "内容高 = 页高 - 上下边距" (exp:page-content-height page) 730)
    (check-equal "内容左上角" (list (exp:page-content-x page) (exp:page-content-y page))
                 '(56 56)))
  (check "非法边距报 export-error"
         (handler-case (progn (exp:make-page :margins '(1 2 3)) nil)
           (exp:export-error () t)))
  (check-equal "页码补零到总页数宽度"
               (file-namestring
                (exp:export-page-filename *test-directory* "page" 3 "png" 120))
               "page-003.png")
  (check-equal "一位数页码"
               (file-namestring
                (exp:export-page-filename *test-directory* "page" 1 "png" 9))
               "page-1.png")
  (check "页号越界报 export-page-range-error"
         (handler-case
             (progn (exp::select-pages (list (exp:make-page)) 2) nil)
           (exp:export-page-range-error (condition)
             (and (= 2 (exp:export-page-index condition))
                  (= 1 (exp:export-page-count condition))))))
  (check "单页选择返回该页"
         (let ((page (exp:make-page :index 2)))
           (eq page (first (exp::select-pages (list (exp:make-page) page) 2))))))
