;;; DD1.2 drawing-data watch: sweep on content changes, error recovery,
;;; manual source-cache clearing and no document mutation.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load (merge-pathnames "test-support.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image"))

(defparameter *dir* (merge-pathnames "eikonal-drawing-watch-test/"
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

(defun watch-source (path &key (format :csv))
  (format nil "(drawing :width 40 :height 40
     (data :id :p :path ~s :format ~s
           :options (:header t :types ((\"x\" :number))))
     (for-each (row (rows :p))
       (circle :cx (expr (cell row \"x\")) :cy 1 :r 1)))"
          path format))

(defun make-watch-object (path &key (format :csv))
  (let ((*default-pathname-defaults* *dir*))
    (eikonal.image:make-drawing (watch-source path :format format))))

(defvar *counting-watch-calls* 0)
(defun counting-watch-reader (text options)
  (incf *counting-watch-calls*)
  (funcall (eikonal.image:find-drawing-data-reader :csv) text options))

;;; ---------------------------------------------------------------------------
;;; Sweep: only the drawing that depends on a changed file is invalidated
;;; ---------------------------------------------------------------------------

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(write-file "watch-a.csv" (format nil "x~%1~%"))
(write-file "watch-b.csv" (format nil "x~%2~%"))
(let* ((a (make-watch-object "watch-a.csv"))
       (b (make-watch-object "watch-b.csv")))
  (eikonal.image:image-object-pattern a)
  (eikonal.image:image-object-pattern b)
  (let ((ka (eikonal.image::%cache-key a))
        (kb (eikonal.image::%cache-key b)))
    (check "两个数据绘图初始有 pattern 键"
           (and ka kb))
    (write-file "watch-a.csv" (format nil "x~%30~%"))
    (let ((count (eikonal.image:sweep-drawing-data)))
      (check "内容变化后 sweep 失效依赖该文件的绘图"
             (and (plusp count)
                  (null (eikonal.image::%cache-key a)))
             (format nil "count=~s" count))
      (check "未依赖该文件的绘图保持 pattern 键"
             (eq (eikonal.image::%cache-key b) kb))
      (eikonal.image:image-object-pattern a)
      (check "重新绘制后读取新数据并改变数据指纹"
             (let ((new-key (eikonal.image::%cache-key a)))
               (and new-key
                    (not (equal (nth 4 new-key) (nth 4 ka)))))))))

;;; ---------------------------------------------------------------------------
;;; Stamp-only change must not invalidate (hash unchanged)
;;; ---------------------------------------------------------------------------

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(write-file "watch-same.csv" (format nil "x~%5~%"))
(let ((object (make-watch-object "watch-same.csv")))
  (eikonal.image:image-object-pattern object)
  (let ((key (eikonal.image::%cache-key object)))
    (sleep 1.1)
    (write-file "watch-same.csv" (format nil "x~%5~%"))
    (let ((count (eikonal.image:sweep-drawing-data)))
      (check "stamp 变化但内容不变时 sweep 不失效绘图"
             (and (zerop count)
                  (eq (eikonal.image::%cache-key object) key))
             (format nil "count=~s" count)))))

;;; ---------------------------------------------------------------------------
;;; Missing -> valid -> deleted -> restored
;;; ---------------------------------------------------------------------------

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(let ((missing (merge-pathnames "watch-missing.csv" *dir*)))
  (when (probe-file missing) (delete-file missing))
  (let ((object (make-watch-object "watch-missing.csv")))
    (eikonal.image:image-object-pattern object)
    (check "缺数据文件初始为数据错误占位"
           (and (null (eikonal.image::%cache-key object))
                (search "数据"
                        (or (eikonal.image:image-object-failure-reason object)
                            ""))))
    (write-file "watch-missing.csv" (format nil "x~%8~%"))
    (let ((count (eikonal.image:sweep-drawing-data)))
      (check "数据文件出现后 sweep 失效错误占位"
             (plusp count)
             (format nil "count=~s" count)))
    (eikonal.image:image-object-pattern object)
    (let ((reason (eikonal.image:image-object-failure-reason object)))
      (check "数据文件出现后重新绘制不再报数据错误"
             (and (or (null reason)
                      (not (search "数据" reason)))
                  (or (not (eikonal.image::svg-tool-available-p))
                      (eikonal.image:image-object-pattern object))))
      (delete-file missing)
      (let ((count (eikonal.image:sweep-drawing-data)))
        (check "数据文件删除后 sweep 失效绘图"
               (plusp count)
               (format nil "count=~s" count)))
      (eikonal.image:image-object-pattern object)
      (check "数据文件删除后显示数据错误占位"
             (search "数据"
                     (or (eikonal.image:image-object-failure-reason object)
                         "")))
      (write-file "watch-missing.csv" (format nil "x~%9~%"))
      (let ((count (eikonal.image:sweep-drawing-data)))
        (check "数据文件恢复后 sweep 再次失效并恢复"
               (plusp count)
               (format nil "count=~s" count)))
      (eikonal.image:image-object-pattern object)
      (check "数据文件恢复后重新绘制恢复"
             (let ((reason (eikonal.image:image-object-failure-reason object)))
               (or (null reason)
                   (not (search "数据" reason))))))))

;;; ---------------------------------------------------------------------------
;;; Manual reload drops only this source's file/data cache
;;; ---------------------------------------------------------------------------

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(write-file "watch-forced.csv" (format nil "x~%1~%"))
(eikonal.image:register-drawing-data-reader :counting-watch
                                            #'counting-watch-reader)
(unwind-protect
     (let ((source (watch-source "watch-forced.csv" :format :counting-watch)))
       (setf *counting-watch-calls* 0)
       (eikonal.image:drawing->svg source :base-directory *dir*)
       (eikonal.image:drawing->svg source :base-directory *dir*)
       (check "手动重载前缓存命中不重跑 reader"
              (= *counting-watch-calls* 1)
              (format nil "count=~d" *counting-watch-calls*))
       (eikonal.image::clear-drawing-data-cache-for-source source *dir*)
       (eikonal.image:drawing->svg source :base-directory *dir*)
       (check "手动重载清掉该 source 的缓存并强制重读"
              (= *counting-watch-calls* 2)
              (format nil "count=~d" *counting-watch-calls*)))
  (eikonal.image:unregister-drawing-data-reader :counting-watch))

;;; ---------------------------------------------------------------------------
;;; Data refresh does not touch the document
;;; ---------------------------------------------------------------------------

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(write-file "watch-doc.csv" (format nil "x~%1~%"))
(let* ((object (make-watch-object "watch-doc.csv"))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-inline-object object))))
       (revision (eikonal.document:document-revision document))
       (modified (eikonal.base:tree-document-modified-p document)))
  (eikonal.image:image-object-pattern object)
  (write-file "watch-doc.csv" (format nil "x~%7~%"))
  (eikonal.image:sweep-drawing-data)
  (check "数据刷新不修改文档 revision 与修改标记"
         (and (= revision (eikonal.document:document-revision document))
              (eq modified (eikonal.base:tree-document-modified-p document)))))

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)

(format t "~&@@@ DRAWING-DATA-WATCH：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
