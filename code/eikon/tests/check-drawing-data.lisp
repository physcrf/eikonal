;;; DD1.1 drawing data sources: declarations, CSV/TSV readers, expressions,
;;; for-each expansion, relative path base, cache and errors.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *bootstrap*
  (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load *bootstrap*)
(load (merge-pathnames "test-support.lisp" *tests-directory*))
(unless (probe-file (merge-pathnames "eikonal.image.asd" *root*))
  (error "找不到 eikonal.image.asd"))
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.generic.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic"))

(defparameter *dir* (merge-pathnames "eikonal-drawing-data-test/"
                                      (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (name text)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (write-string text out))
    path))

(defun expect-drawing-error (name thunk)
  (check name
         (handler-case (progn (funcall thunk) nil)
           (eikonal.image:drawing-error () t)
           (error () nil))))

(defun svg-check (name source &key base-directory)
  (check name
         (handler-case
             (let ((svg (eikonal.image:drawing->svg source
                                                    :base-directory base-directory)))
               (if (search "<svg" svg) t
                   (progn (format t "~&  no svg: ~s~%" svg) nil)))
           (error (condition)
             (format t "~&  unexpected error: ~a~%" condition)
             nil))))

(eikonal.image:clear-drawing-data-cache)

;;; ---------------------------------------------------------------------------
;;; CSV/TSV readers
;;; ---------------------------------------------------------------------------

(let* ((reader (eikonal.image:find-drawing-data-reader :csv))
       (data (funcall reader
                      (format nil "x,y~%1,2~%3,4~%")
                      '(:header t :types (("x" :number) ("y" :number)))))
       (rows (eikonal.image:drawing-data-rows data)))
  (check "CSV reader 已登记"
         (and reader (functionp reader)))
  (check "CSV 表头与两行数据"
         (and (equal (eikonal.image:drawing-data-columns data) '("x" "y"))
              (= (length rows) 2))
         (format nil "columns=~s rows=~s"
                 (eikonal.image:drawing-data-columns data) (length rows)))
  (check "CSV 类型转换与字段查找"
         (and (= 1 (eikonal.image:drawing-data-cell (first rows) "x"))
              (= 2 (eikonal.image:drawing-data-cell (first rows) "y"))
              (= 4 (eikonal.image:drawing-data-cell (second rows) :Y))
              (= 3 (eikonal.image:drawing-data-cell (second rows) 0)))))

(let* ((reader (eikonal.image:find-drawing-data-reader :tsv))
       (data (funcall reader
                      (format nil "a~Cb~%1~C2~%" #\Tab #\Tab)
                      '(:header t)))
       (row (first (eikonal.image:drawing-data-rows data))))
  (check "TSV reader 支持制表符"
         (and (equal (eikonal.image:drawing-data-columns data) '("a" "b"))
              (equal (eikonal.image:drawing-data-cell row "b") "2"))))

(let* ((reader (eikonal.image:find-drawing-data-reader :csv))
       (data (funcall reader
                      (format nil "label,value~%\"a,b\",\"line1~%line2\"~%")
                      '(:header t)))
       (row (first (eikonal.image:drawing-data-rows data))))
  (check "CSV 支持引号、逗号与引号内换行"
         (and (equal (eikonal.image:drawing-data-cell row "label") "a,b")
              (equal (eikonal.image:drawing-data-cell row "value")
                     (format nil "line1~%line2")))))

(let* ((reader (eikonal.image:find-drawing-data-reader :csv))
       (data (funcall reader (format nil "1,2~%3,4~%") '(:header nil)))
       (row (first (eikonal.image:drawing-data-rows data))))
  (check "CSV 无表头时用列下标名"
         (and (equal (eikonal.image:drawing-data-columns data) '("0" "1"))
              (equal (eikonal.image:drawing-data-cell row "1") "2"))))

(expect-drawing-error "CSV 类型转换失败报 drawing-error"
                      (lambda ()
                        (funcall (eikonal.image:find-drawing-data-reader :csv)
                                 (format nil "x~%abc~%")
                                 '(:header t :types (("x" :number))))))
(expect-drawing-error "CSV 表头重复报 drawing-error"
                      (lambda ()
                        (funcall (eikonal.image:find-drawing-data-reader :csv)
                                 (format nil "x,x~%1,2~%")
                                 '(:header t))))
(expect-drawing-error "CSV 列数不一致报 drawing-error"
                      (lambda ()
                        (funcall (eikonal.image:find-drawing-data-reader :csv)
                                 (format nil "x,y~%1~%")
                                 '(:header t))))

;;; ---------------------------------------------------------------------------
;;; Template parse without data I/O; expansion with real data
;;; ---------------------------------------------------------------------------

(defparameter *missing-source*
  "(drawing :width 120 :height 90
     (data :id :missing :path \"missing.csv\" :format :csv
           :options (:header t :types ((\"x\" :number))))
     (circle :cx 10 :cy 10 :r 2))")

(let ((template (eikonal.image:parse-drawing *missing-source*)))
  (check "parse-drawing 不读数据文件并保留声明"
         (and (= (length (getf template :data)) 1)
              (eikonal.image::drawing-data-declaration-p
               (first (getf template :data)))
              (equal (eikonal.image::drawing-data-declaration-id
                      (first (getf template :data)))
                     :missing)))
  (check "intrinsic size 不读数据文件"
         (let ((object (let ((*default-pathname-defaults* *dir*))
                         (eikonal.image:make-drawing *missing-source*))))
           (multiple-value-bind (width height)
               (eikonal.image::drawing-object-intrinsic-size object)
             (and (= width 120) (= height 90)
                  (equal (eikonal.image:image-object-data-directory object) *dir*))))))

(let ((object (let ((*default-pathname-defaults* *dir*))
                (eikonal.image:make-drawing *missing-source*))))
  (check "缺数据文件在 pattern 处成为错误占位"
         (and (null (eikonal.image:image-object-pattern object))
              (search "数据"
                      (or (eikonal.image:image-object-failure-reason object) ""))))
  (check "drawing->svg 在数据缺失时报错"
         (handler-case (progn (eikonal.image:drawing->svg
                               *missing-source* :base-directory *dir*)
                              nil)
           (eikonal.image:drawing-error () t))))

(defparameter *points-source*
  "(drawing :width 200 :height 150
     (data :id :points :path \"points.csv\" :format :csv
           :options (:header t :types ((\"x\" :number) (\"y\" :number))))
     (for-each (row (rows :points))
       (circle :cx (expr (* 10 (cell row \"x\")))
               :cy (expr (* 10 (cell row \"y\")))
               :r (expr (if (> (cell row \"x\") 1) 3 2))
               :fill \"#123456\")
       (text :x 5 :y 5 :text (expr (cell row \"label\")) :font-size 12))
     (polyline :points (expr (xy-points (rows :points) \"x\" \"y\"))
               :fill :none :stroke \"black\"))")
(write-file "points.csv"
            (format nil "x,y,label~%1,2,A~%3,4,B~%"))

(let ((svg (eikonal.image:drawing->svg *points-source*
                                       :base-directory *dir*)))
  (check "for-each/expr 把数据行展开成普通形状"
         (and (search "<circle cx=\"10\" cy=\"20\" r=\"2\"" svg)
              (search "<circle cx=\"30\" cy=\"40\" r=\"3\"" svg)
              (search "<polyline points=\"1 2 3 4\"" svg))
         svg)
  (check "数据文本映射到 text 内容"
         (and (search ">A</text>" svg)
              (search ">B</text>" svg)))
  (check "数据画布尺寸仍来自模板"
         (let ((svg (eikonal.image:drawing->svg
                     (format nil "(drawing :width 77 :height 33 ~
                                    (data :id :p :path \"points.csv\" :format :csv ~
                                          :options (:header t ~
                                                    :types ((\"x\" :number) (\"y\" :number)))) ~
                                    (circle :cx 1 :cy 1 :r 1))")
                     :base-directory *dir*)))
           (search "width=\"77\" height=\"33\"" svg))))

(svg-check "数据请求使用 base-directory 而不是进程 cwd"
           *points-source* :base-directory *dir*)

(let* ((template (eikonal.image:parse-drawing *points-source*))
       (fp1 (nth-value 1 (eikonal.image::%drawing-expand-template template *dir*))))
  (check "展开返回包含数据内容的数据指纹"
         (and (listp fp1) (plusp (length fp1)))
         (format nil "fingerprint=~s" fp1))
  (write-file "points.csv" (format nil "x,y,label~%9,8,X~%"))
  (let* ((fp2 (nth-value 1 (eikonal.image::%drawing-expand-template template *dir*))))
    (check "数据内容变化改变数据指纹"
           (not (equal fp1 fp2))
           (format nil "before=~s after=~s" fp1 fp2)))
  (write-file "points.csv" (format nil "x,y,label~%1,2,A~%3,4,B~%"))
  (when (eikonal.image::svg-tool-available-p)
    (let* ((object (let ((*default-pathname-defaults* *dir*))
                     (eikonal.image:make-drawing *points-source*))))
      (eikonal.image:image-object-pattern object)
      (let ((key (eikonal.image::%cache-key object)))
        (check "pattern 缓存键包含数据指纹"
               (and (listp key) (nth 4 key))
               (format nil "key=~s" key))))))

;;; ---------------------------------------------------------------------------
;;; Post-expansion validation and expression safety
;;; ---------------------------------------------------------------------------

(expect-drawing-error "展开后仍执行形状校验（负半径）"
                      (lambda ()
                        (eikonal.image:drawing->svg
                         "(drawing :width 20 :height 20
                            (data :id :p :path \"points.csv\" :format :csv
                                  :options (:header t :types ((\"x\" :number) (\"y\" :number))))
                            (for-each (row (rows :p))
                              (circle :cx 1 :cy 1 :r (expr (- (cell row \"x\") 5)))))"
                         :base-directory *dir*)))

(expect-drawing-error "未知数据表达式函数在模板阶段拒绝"
                      (lambda ()
                        (eikonal.image:parse-drawing
                         "(drawing :width 20 :height 20
                            (data :id :p :path \"points.csv\" :format :csv)
                            (circle :cx (expr (system \"echo\")) :cy 1 :r 1))")))
(expect-drawing-error "未绑定表达式变量在模板阶段拒绝"
                      (lambda ()
                        (eikonal.image:parse-drawing
                         "(drawing :width 20 :height 20
                            (circle :cx (expr (cell row \"x\")) :cy 1 :r 1))")))
(expect-drawing-error "未知数据 id 在展开阶段拒绝"
                      (lambda ()
                        (eikonal.image:drawing->svg
                         "(drawing :width 20 :height 20
                            (polyline :points (expr (xy-points (rows :nope) \"x\" \"y\")) :fill :none :stroke \"black\"))"
                         :base-directory *dir*)))
(expect-drawing-error "未知数据列在展开阶段拒绝"
                      (lambda ()
                        (eikonal.image:drawing->svg
                         "(drawing :width 20 :height 20
                            (data :id :p :path \"points.csv\" :format :csv
                                  :options (:header t :types ((\"x\" :number) (\"y\" :number))))
                            (for-each (row (rows :p))
                              (circle :cx 1 :cy 1 :r (expr (cell row \"nope\")))))"
                         :base-directory *dir*)))
(expect-drawing-error "远程 URL 数据路径在模板阶段拒绝"
                      (lambda ()
                        (eikonal.image:parse-drawing
                         "(drawing :width 20 :height 20
                            (data :id :p :path \"https://example.com/a.csv\" :format :csv))")))

(let ((big (with-output-to-string (out)
             (write-string "x" out)
             (terpri out)
             (loop repeat 501 do (format out "1~%")))))
  (write-file "big.csv" big)
  (expect-drawing-error "展开后的形状数上限生效"
                        (lambda ()
                          (eikonal.image:drawing->svg
                           "(drawing :width 20 :height 20
                              (data :id :p :path \"big.csv\" :format :csv
                                    :options (:header t :types ((\"x\" :number))))
                              (for-each (row (rows :p))
                                (circle :cx 1 :cy 1 :r 1)))"
                           :base-directory *dir*))))

;;; ---------------------------------------------------------------------------
;;; Data cache: one read per unchanged file, content hash governs reuse
;;; ---------------------------------------------------------------------------

(defvar *counting-test-calls* 0)

(defun counting-test-reader (text options)
  (incf *counting-test-calls*)
  (funcall (eikonal.image:find-drawing-data-reader :csv) text options))

(let ((source "(drawing :width 100 :height 100
                      (data :id :p :path \"counted.csv\" :format :counting-test
                            :options (:header t :types ((\"x\" :number))))
                      (for-each (row (rows :p))
                        (circle :cx (expr (cell row \"x\")) :cy 1 :r 1)))"))
  (eikonal.image:register-drawing-data-reader :counting-test
                                              #'counting-test-reader)
  (unwind-protect
       (progn
         (write-file "counted.csv" (format nil "x~%1~%2~%"))
         (eikonal.image:clear-drawing-data-cache)
         (setf *counting-test-calls* 0)
         (eikonal.image:drawing->svg source :base-directory *dir*)
         (eikonal.image:drawing->svg source :base-directory *dir*)
         (check "连续绘制复用未变数据（reader 只调用一次）"
                (= *counting-test-calls* 1)
                (format nil "count=~d" *counting-test-calls*))
         (sleep 1.1)
         (write-file "counted.csv" (format nil "x~%1~%2~%"))
         (eikonal.image:drawing->svg source :base-directory *dir*)
         (check "mtime 变但内容相同时不重新解析"
                (= *counting-test-calls* 1)
                (format nil "count=~d" *counting-test-calls*))
         (sleep 1.1)
         (write-file "counted.csv" (format nil "x~%3~%4~%"))
         (eikonal.image:drawing->svg source :base-directory *dir*)
         (check "内容变化后重新解析数据"
                (= *counting-test-calls* 2)
                (format nil "count=~d" *counting-test-calls*))
         (let ((second "(drawing :width 50 :height 50
                              (data :id :p :path \"counted.csv\" :format :counting-test
                                    :options (:header t :types ((\"x\" :number))))
                              (circle :cx 2 :cy 2 :r 1))"))
           (eikonal.image:drawing->svg second :base-directory *dir*)
           (check "同一数据被另一绘图共享缓存"
                  (= *counting-test-calls* 2)
                  (format nil "count=~d" *counting-test-calls*))))
    (eikonal.image:unregister-drawing-data-reader :counting-test)))

(defun page-source (body)
  (format nil "(preamble :version 1 :requires (\"eikonal.image\") :style :generic)~%(document~%  ~a)~%"
          body))

(let* ((drawing-form (format nil "(drawing ~s)" *points-source*))
       (page (write-file "page.eikon" (page-source drawing-form)))
       (document (eikonal.eikon:eikon-document-load page))
       (object (find-if (lambda (object)
                          (typep object 'eikonal.image:image-object))
                        (eikonal.document:document-objects document))))
  (check "页面载入的绘图按页面目录解析数据"
         (and object
              (equal (eikonal.image:image-object-data-directory object) *dir*))
         (format nil "object=~s dir=~s"
                 object (and object
                             (eikonal.image:image-object-data-directory object))))
  (when (eikonal.image::svg-tool-available-p)
    (check "页面载入的绘图能用页面目录渲染数据"
           (and (eikonal.image:image-object-pattern object)
                (= 200 (eikonal.clim:pattern-width
                        (eikonal.image:image-object-pattern object)))))))

(let* ((child-dir (merge-pathnames "child/" *dir*))
       (child-page (merge-pathnames "child.eikon" child-dir))
       (root-page (merge-pathnames "root.eikon" *dir*)))
  (ensure-directories-exist child-page)
  (write-file "child/points.csv"
              (format nil "x,y,label~%1,2,A~%3,4,B~%"))
  (write-file "child/child.eikon"
              (page-source (format nil "(drawing ~s)" *points-source*)))
  (write-file "root.eikon"
              (page-source
               (format nil "(block :include '() :attributes (list :path ~s))"
                       "child/child.eikon")))
  (let* ((document (eikonal.eikon:eikon-document-load root-page))
         (object (find-if (lambda (object)
                            (typep object 'eikonal.image:image-object))
                          (eikonal.document:document-objects document))))
    (check "include 子页的数据路径按子页目录解析"
           (and object
                (equal (eikonal.image:image-object-data-directory object)
                       child-dir))
           (format nil "dir=~s expected=~s"
                   (and object
                        (eikonal.image:image-object-data-directory object))
                   child-dir))))

(format t "~&@@@ DRAWING-DATA：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
