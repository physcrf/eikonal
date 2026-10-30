;;; 审计：改一行不要重排**整篇**。
;;;
;;; 背景（2026-10-09）：`INVALIDATE-LAYOUT` 原来会把从改动行往下的**已测布局全部丢掉**
;;; （`metric-table` 里的条目直接 remhash），于是下一次重画时 `BOUNDING-RECTANGLE*`
;;; （`UPDATE-VIEW` 每次都走它去设滚动尺寸）就把改动行之后的每一行**重新测量**一遍 ——
;;; 每行每个 item 一次字体查询。实测：在文件顶部打字，100 行 55ms、400 行 217ms、
;;; 1600 行 865ms **每一次按键**。而布局的缓存本来就是按「这一行的内容 / 装饰 / 折行宽度」
;;; 做键的，内容没变的行完全可以复用，只需要把累计的「行顶」重算一遍。
;;;
;;; 现在把「只丢累计的 tops/heights/widths」（INVALIDATE-LAYOUT-TOPS，编辑走这条）与
;;; 「连测好的布局一起丢」（INVALIDATE-LAYOUT，改**字体**的扩展走这条）分成两个入口。
;;;
;;; 这条审计不问时间（时间会飘），只认**布局对象的同一性**：
;;;   * 改第 0 行之后，第 0 行的布局是**新造的**（真的重测了）；
;;;   * 远处的第 20 行还是**原来那个对象**（EQ，复用，没重测）；
;;;   * 行数与行顶仍然对；
;;;   * 换字体（text-style-function → NIL）再 INVALIDATE-LAYOUT，那一行**必须**重测
;;;     （字体不在键里，这条入口的职责就是丢掉测得的结果）。
;;;
;;;   sbcl --non-interactive --load check-layout-cache.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defparameter *lines* 40)

(defun make-buffer ()
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer))
         ;; 每行都不一样，且一样长：命中「这一行变了」的键只会命中第 0 行。
         (text (with-output-to-string (out)
                 (loop for i from 0 below *lines*
                       do (format out "~2,'0d-line-abcdefghijklmno"
                                  i)
                          (unless (= i (1- *lines*)) (terpri out))))))
    (with-input-from-string (in text)
      (eikonal.base:fill-buffer-from-stream cursor in))
    buffer))

(defun make-view (stream buffer wrap-width)
  (let* ((syntax-view (make-instance 'eikonal.editor.base:line-cache-view :buffer buffer))
         (clim-view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    (setf (eikonal.editor.base:view-wrap-width clim-view) wrap-width)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun layout-of (record stream line-number)
  "LINE-NUMBER 的布局对象。**不碰前缀**：直接拿它在前缀里的那条内容（CONTENTS-OF-LINE
会 `ADJUST-FOR-RENDERING` 把前缀缩到那一行，布局的实测值会跟着被截掉 —— 那是分析器的
正常行为，但会把这里要观察的「复用」搅掉）。"
  (eikonal.editor.fundamental-view::line-layout-for
   record stream line-number
   (eikonal.editor.fundamental-view::contents-of-line record line-number)))

(defun layouts (record stream)
  "每一行的布局对象，按行号存成一个向量（量之前先把前缀铺到末尾，之后不再动它）。"
  (eikonal.editor.fundamental-view::adjust-for-rendering record (1- *lines*))
  (let ((table (make-array *lines* :initial-element nil))
        (prefix (eikonal.editor.base:line-prefix record)))
    (loop for entry in prefix
          for n = (1- (eikonal.editor.base:list-size entry))
          when (< n *lines*)
            do (setf (aref table n)
                     (eikonal.editor.fundamental-view::line-layout-for
                      record stream n (eikonal.editor.base:line-contents entry))))
    table))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 600 :height 400)
  (let* ((buffer (make-buffer))
         (clim-view (make-view stream buffer 580))
         (syntax-view (eikonal.editor.base:eikonal.view clim-view))
         (record (eikonal.editor.base:output-history clim-view))
         (cursor (eikonal.text.editing:point buffer)))
    ;; 先把整篇测一遍（模拟「开着文件、看过整篇」）
    (eikonal.clim:bounding-rectangle* record)
    (let ((before (layouts record stream))
          (before-count (eikonal.editor.fundamental-view::metric-count record)))
      (check "整篇都测过了" (= before-count *lines*) (format nil "~a" before-count))
      ;; 在第 0 行行首插一个字 —— 这正是「在文件顶部打字」
      (eikonal.cluffer:detach-cursor cursor)
      (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 0) 0)
      (eikonal.cluffer:insert-item cursor #\x)
      (eikonal.base:update-view-from-analyzer syntax-view record)
      (eikonal.clim:bounding-rectangle* record)
      (let* ((after (layouts record stream))
             (after-count (eikonal.editor.fundamental-view::metric-count record))
             (remeasured (loop for n from 0 below *lines*
                               unless (eq (aref before n) (aref after n))
                                 collect n)))
        (check "改完行数没变（整篇仍然测到底）"
               (= after-count *lines*) (format nil "~a" after-count))
        (check "恰好只有第 0 行被重新测量（内容没变的行复用）"
               (equal remeasured '(0))
               (format nil "重测的行 = ~s（共 ~a 行）" remeasured *lines*))
        (check "远处的第 20 行还是同一个布局对象（EQ）"
               (eq (aref before 20) (aref after 20)))
        (check "第 0 行的布局是新造的（真重测了）"
               (not (eq (aref before 0) (aref after 0))))
        ;; 行顶仍然对：第 k 行顶 = 前 k 行行高之和
        (let ((tops-ok t))
          (loop for n from 1 below *lines*
                for expected = (loop for k from 0 below n
                                     sum (eikonal.editor.base:view-line-height clim-view k))
                unless (< (abs (- (eikonal.editor.base:view-line-top clim-view n)
                                  expected))
                          1e-6)
                  do (setf tops-ok nil))
          (check "行顶仍然按各自行高累加" tops-ok))))
    (check "metric-live 记住整篇行数"
           (= (eikonal.editor.fundamental-view::metric-live record) *lines*)
           (format nil "~a" (eikonal.editor.fundamental-view::metric-live record)))
    ;; 缩短缓冲区：只有这时才扫表清理陈旧行。
    (eikonal.cluffer:join-line
     (eikonal.cluffer:find-line buffer (- *lines* 2)))
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (eikonal.editor.fundamental-view::invalidate-layout-tops record 0)
    (check "缩短后 metric-live 跟着变小"
           (= (eikonal.editor.fundamental-view::metric-live record)
              (1- *lines*))
           (format nil "~a" (eikonal.editor.fundamental-view::metric-live record)))
    (check "缩短后该行的陈旧测量被清掉"
           (null (gethash (1- *lines*)
                          (eikonal.editor.fundamental-view::metric-table record))))
    ;; 换字体那条入口：字体不在键里，必须靠 INVALIDATE-LAYOUT 丢掉测得的结果。
    (setf (eikonal.editor.fundamental-view:text-style-function clim-view)
          (lambda (line-number contents)
            (declare (ignore line-number contents))
            (eikonal.clim:make-text-style :fix :roman 40)))
    (eikonal.editor.fundamental-view:invalidate-layout record)
    (let* ((big (layout-of record stream 5))
           (big-height (eikonal.editor.fundamental-view::line-layout-height big)))
      (setf (eikonal.editor.fundamental-view:text-style-function clim-view) nil)
      (eikonal.editor.fundamental-view:invalidate-layout record)
      (let* ((small (layout-of record stream 5))
             (small-height (eikonal.editor.fundamental-view::line-layout-height small)))
        (check "换字体后 INVALIDATE-LAYOUT 真的重测（新对象、行高回到默认）"
               (and (not (eq big small)) (< small-height big-height))
               (format nil "40号 ~a vs 默认 ~a" big-height small-height))))))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
