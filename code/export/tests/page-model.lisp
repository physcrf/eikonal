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
           (eq page (first (exp::select-pages (list (exp:make-page) page) 2)))))
  ;; 多页几何：页区间连续、不超出内容高、每行只落在一页
  (let* ((document (make-test-document :paragraphs 60))
         (pages (exp::measure-pages document :page-size :a4))
         (layout (exp:page-layout (first pages)))
         (epsilon 0.01))
    (check "多页：页数 > 1" (> (length pages) 1))
    (check "每页高度不超过内容高"
           (every (lambda (page)
                    (<= (- (exp:page-y1 page) (exp:page-y0 page))
                        (+ (exp:page-content-height page) epsilon)))
                  pages))
    (check "页区间不重叠（前页 y1 ≤ 后页 y0）"
           (loop for (first-page second-page) on pages
                 while second-page
                 always (<= (exp:page-y1 first-page)
                            (+ (exp:page-y0 second-page) epsilon))))
    (check "每行只落在一页里"
           (loop for line across (eikonal.typesetting:layout-lines layout)
                 for y = (eikonal.typesetting:line-box-y line)
                 always (= 1 (count-if (lambda (page)
                                         (and (>= y (exp:page-y0 page))
                                              (< y (exp:page-y1 page))))
                                       pages))))
    (check "末页底边 = 最后一行底边"
           (let* ((lines (eikonal.typesetting:layout-lines layout))
                  (last-line (aref lines (1- (length lines))))
                  (bottom (+ (eikonal.typesetting:line-box-y last-line)
                             (eikonal.typesetting:box-height last-line))))
             (<= (abs (- (exp:page-y1 (car (last pages))) bottom))
                 epsilon)))
    (check "所有行都落在某页里"
           (loop for line across (eikonal.typesetting:layout-lines layout)
                 for y = (eikonal.typesetting:line-box-y line)
                 always (some (lambda (page)
                                (and (>= y (exp:page-y0 page))
                                     (< y (exp:page-y1 page))))
                              pages)))))
