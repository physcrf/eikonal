;;; 审计：typeset 性能门禁（只抓数量级回退，不追精确毫秒）。
;;;
;; 阈值按 2026-10-30 本机数字的 10 倍量级给：首次 20k 行 146ms、改一行 18ms、
;;; 5000 注解 11ms。复现历史回退（20k 行键入 2.7s、O(n²) 前缀量宽）会直接失败。
;;;
;;; 聊天那一节 2026-10-30 改成真的加载 eikonal.markdown 后实测 ~900ms（800 条 × 60 词
;;; 中文 Markdown）：此前阈值 800ms 之所以一直绿，是因为没有 markdown 时退化路径把正文
;;; 渲染成空串（bug 已修）。阈值按「~2 倍实测 + 留抖动」给 2000ms，回退到秒级仍会失败。
;;;
;;;   sbcl --non-interactive --load check-layout-perf.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  ;; 聊天那一节要真的走 Markdown 解析（否则退化路径只给纯文本，测的不是生产形状）。
  (ql:quickload "eikonal.markdown" :silent t))

(defun check-ms (label start limit)
  (let ((ms (* 1000.0 (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second))))
    (check (format nil "~a < ~ams" label limit)
           (< ms limit)
           (format nil "~,1f ms" ms))))

(defun make-line-document (line-count)
  (eikonal.document:make-text-document
   (with-output-to-string (out)
     (loop for i below line-count
           do (format out "line ~d with some words~%" i)))))

;;; ---------------------------------------------------------------------------
;;; 1. 20k 行：首次、缓存、改一行
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics)))
  (eikonal.typesetting:layout-cache-clear)
  (let ((start (get-internal-real-time)))
    (let ((layout (eikonal.typesetting:typeset-document
                   document metrics :width 800)))
      (check-ms "20000 行首次排版" start 2000)
      ;; 20000 行每行都以换行结尾，文档末尾还有一个空行（文本模型 20001 行）；
      ;; 2026-11-16 起排版层不再吃掉空行，行数与文档一致。
      (check "20000 行排出的行数正确（含末尾空行）"
             (= 20001 (length (eikonal.typesetting:layout-lines layout))))
      ;; 光标格查找按节点定位行区间，别在每次重画时从头扫 20k 行。
      (let ((range (eikonal.typesetting:layout-line-range-for-node layout 20000)))
        (check "节点 20000 的行区间覆盖第 10000 行"
               (and range
                    (<= (car range) 10000)
                    (> (cdr range) 10000))))))
  (let ((start (get-internal-real-time)))
    (dotimes (i 100)
      (declare (ignore i))
      (eikonal.typesetting:typeset-document document metrics :width 800))
    (check-ms "20000 行缓存命中 100 次" start 200))
  (let ((start (get-internal-real-time)))
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position 1 0)
     (list (eikonal.document:make-text-run "X")))
    (eikonal.typesetting:typeset-document document metrics :width 800)
    (check-ms "20000 行改一行" start 400)))

;;; ---------------------------------------------------------------------------
;;; 2. 查询：caret 与视口各 1000 次
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800))
       (position (eikonal.document:make-document-position 10000 0)))
  (let ((start (get-internal-real-time)))
    (dotimes (i 1000)
      (declare (ignore i))
      (eikonal.typesetting:layout-caret layout position))
    (check-ms "caret 查询 1000 次" start 200))
  (let ((start (get-internal-real-time)))
    (dotimes (i 1000)
      (declare (ignore i))
      (eikonal.typesetting:layout-boxes-in layout 1400 1540))
    (check-ms "视口查询 1000 次" start 200)))

;;; ---------------------------------------------------------------------------
;;; 3. 注解：5000 条
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 5000)))
  (loop for i below 5000
        do (eikonal.document:document-add-annotation
            document
            (eikonal.document:make-annotation
             (eikonal.document:make-document-position (* 2 i) 0)
             (eikonal.document:make-document-position (* 2 i) 1)
             (list :ink :red))))
  (let ((metrics (eikonal.typesetting:make-fixed-metrics))
        (start (get-internal-real-time)))
    (eikonal.typesetting:layout-cache-clear)
    (eikonal.typesetting:typeset-document document metrics :width 800)
    (check-ms "5000 条注解排版" start 1500)))

;;; ---------------------------------------------------------------------------
;;; 4. 120 条聊天消息形状的块文档
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (loop for i below 120
                               collect (eikonal.document:make-block
                                        :message
                                        (list (eikonal.document:make-text-run
                                               (format nil "message ~d" i)))))))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (start (get-internal-real-time)))
  (eikonal.typesetting:layout-cache-clear)
  (eikonal.typesetting:typeset-document document metrics :width 800)
  (check-ms "120 条聊天消息排版" start 500))

;;; ---------------------------------------------------------------------------
;;; 5. 绘制只走视口：20k 行画 700px 高的一段
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800)))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 900 :height 700)
    (let ((start (get-internal-real-time)))
      (eikonal.editor.base:paint-typeset-layout
       layout stream :x 12 :y 12 :clip-y0 5000 :clip-y1 5700)
      (check-ms "20k 行只画视口" start 200))))

;;; ---------------------------------------------------------------------------
;;; 6. 聊天长会话：800 条消息的 document + 首次排版
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (paragraph (format nil "~{~a ~}"
                          (loop repeat 60
                                collect "这是一段用于测量长会话布局的中文正文。"))))
  (loop for i below 800
        do (eikonal.chat:chat-append-message
            session
            (if (evenp i) :user :assistant)
            (if (evenp i) paragraph
                (format nil "**回答 ~d**~%~a" i paragraph))
            :kind :text :final-p (oddp i)))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 900 :height 700)
    (let ((document nil)
          (metrics (eikonal.editor.base:make-clim-metrics stream))
          (start (get-internal-real-time)))
      (setf document (eikonal.chat:chat-session-document session))
      (eikonal.typesetting:layout-cache-clear)
      (eikonal.typesetting:typeset-document document metrics :width 860)
      (check-ms "800 条聊天消息首次排版（CLIM 度量）" start 2000))))

;;; ---------------------------------------------------------------------------
;;; 7. 含行内公式（行内对象）的文档：作断点单元 + 改一条公式的增量排版
;;; ---------------------------------------------------------------------------
;;;
;;; 真公式要 eikonal.math；这里用同形状的替身（宽高可变的行内对象），验的是引擎
;;; 对「行内对象」的处理，与 K1c 的门禁同一件事。

(defclass audit-formula-object ()
  ((width :initarg :width :initform 40 :accessor audit-formula-width)))

(defmethod eikonal.editor.base:inline-object-p ((object audit-formula-object))
  (declare (ignore object))
  t)

(defmethod eikonal.editor.base:inline-object-metrics
    ((object audit-formula-object) stream)
  (declare (ignore stream))
  (values (audit-formula-width object) 12 4))

(defmethod eikonal.editor.base:draw-inline-object
    ((object audit-formula-object) stream x y ascent)
  (declare (ignore ascent))
  (eikonal.clim:draw-rectangle* stream x (- y 12) (+ x (audit-formula-width object)) y
                                :filled t :ink eikonal.clim:+black+))

(defun make-formula-paragraph (index &optional (width 40))
  "一段「正文 + 公式 + 正文」：公式是行内对象节点。"
  (list (eikonal.document:make-text-run (format nil "paragraph ~d before " index))
        (eikonal.document:make-inline-object
         (make-instance 'audit-formula-object :width width))
        (eikonal.document:make-text-run "after the formula")
        (eikonal.document:make-line-break)))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 900 :height 700)
  (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
    ;; 断点单元：一行只放得下 120px，正文 + 公式 + 正文必须能断在公式两侧。
    (let* ((document (eikonal.document:make-simple-document
                      :nodes (make-formula-paragraph 0 300)))
           (layout (eikonal.typesetting:typeset-document document metrics :width 120)))
      (check "行内公式是断点单元（窄宽度下断成多行）"
             (>= (length (eikonal.typesetting:layout-lines layout)) 2)
             (format nil "~d 行" (length (eikonal.typesetting:layout-lines layout)))))
    ;; 增量：2000 段各带一条公式，改其中一条后只重排受影响的那一段。
    (let* ((document (eikonal.document:make-simple-document
                      :nodes (loop for i below 2000
                                   append (make-formula-paragraph i))))
           (start (get-internal-real-time)))
      (eikonal.typesetting:layout-cache-clear)
      (eikonal.typesetting:typeset-document document metrics :width 800)
      (check-ms "2000 段含公式首次排版" start 3000)
      (let* ((index (+ (* 4 1000) 1))  ; 第 1000 段的公式节点
             (range (eikonal.document:make-document-range
                     (eikonal.document:make-document-position index 0)
                     (eikonal.document:make-document-position (1+ index) 0)))
             (start (get-internal-real-time)))
        (eikonal.document:document-replace
         document range
         (list (eikonal.document:make-inline-object
                (make-instance 'audit-formula-object :width 120))))
        (let ((layout (eikonal.typesetting:typeset-document
                       document metrics :width 800)))
          (check-ms "改一条公式后重排" start 800)
          (check "改公式后段落数不变"
                 (= 2001 (length (eikonal.typesetting:layout-lines layout)))))))))

;;; ---------------------------------------------------------------------------
;;; K1c-2b：对象自带子盒（公式的子式盒带路径）
;;; ---------------------------------------------------------------------------

(defclass audit-subbox-object (audit-formula-object) ())

(defmethod eikonal.editor.base:inline-object-typeset-box
    ((object audit-subbox-object) &key stream width)
  (declare (ignore object stream width))
  (eikonal.typesetting:hbox-from-boxes
   (list (eikonal.typesetting:make-box :width 20 :height 10 :depth 2 :source '(0))
         (eikonal.typesetting:make-box :width 20 :height 10 :depth 2 :source '(1)))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "x=")
                               (eikonal.document:make-inline-object
                                (make-instance 'audit-subbox-object :width 40))
                               (eikonal.document:make-text-run "y"))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 800))
       (box (loop for line across (eikonal.typesetting:layout-lines layout)
                  thereis (find-if (lambda (box)
                                     (typep box 'eikonal.editor.base::typeset-object-box))
                                   (eikonal.typesetting:line-box-boxes line)))))
  (check "行内对象盒带 OBJECT" (not (null (eikonal.editor.base::typeset-object-box-object box))))
  (let ((children (eikonal.editor.base::typeset-object-box-children box)))
    (check "子盒数量与 provider 一致" (= 2 (length children))
           (format nil "~d" (length children)))
    (check "子盒带 SOURCE 路径"
           (equal (mapcar #'eikonal.typesetting:box-source children) '((0) (1))))
    (check "整盒几何不变（宽 40，子盒各 20）"
           (and (= 40 (eikonal.typesetting:box-width box))
                (every (lambda (child) (= 20 (eikonal.typesetting:box-width child)))
                       children)))))

;;; 子盒的通用命中原语（扩展可复用，不必自己算几何）。
(let ((object (make-instance 'audit-subbox-object :width 40)))
  (check "inline-object-sub-boxes 返回两个子盒"
         (= 2 (length (eikonal.editor.base:inline-object-sub-boxes object))))
  (check "命中第一个子盒 → SOURCE (0)"
         (equal '(0) (eikonal.editor.base:inline-object-sub-box-source-at
                      object 10 5)))
  (check "命中第二个子盒 → SOURCE (1)"
         (equal '(1) (eikonal.editor.base:inline-object-sub-box-source-at
                      object 30 5)))
  (check "落在子盒外 → NIL"
         (null (eikonal.editor.base:inline-object-sub-box-source-at
                object 5 100))))

(unless (report-audit :label "layout 性能检查") (uiop:quit 1))
(format t "@@@ LAYOUT-PERF-OK~%")
(finish-output)
