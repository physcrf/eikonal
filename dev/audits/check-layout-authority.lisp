;;; 审计：布局从 document 节点来，不从 Cluffer 行来（目标 A / P3）。
;;;
;;;   sbcl --non-interactive --load check-layout-authority.lisp
;;;
;;; 静态验：
;;;   * typesetting 只依赖 eikonal.document，不依赖 cluffer；
;;;   * 编辑面与只读 document 窗口都调 TYPESET-DOCUMENT；
;;;   * code/ 里没有旧的 LAYOUT-DOCUMENT / DRAW-DOCUMENT 调用；
;;;   * line view 走只读 session（它是 source view，不是第二个编辑器）。
;;;
;;; 行为级（Q1-A1 升级候选第 1 条，2026-11-05）：静态检查只能证明「字符串出现
;;; 过」，证明不了布局真的从节点来。这一段真的排一份 document，断言：
;;;   * 每个文本盒的节点下标指向真实的 TEXT-RUN，且盒文本是那个节点的子串；
;;;   * 交换两个节点的文本，盒的顺序跟着换（布局从节点读，不是从缓冲区行读）；
;;;   * 增删节点会改变行数；行内对象产生对象盒并记住节点下标；
;;;   * 改文档（revision 前进）后重新 typeset 得到新布局（缓存按 revision 失效）。
;;;
;;; 软换行（Cluffer 每行一个 line-break 节点）仍是已知的粒度问题，不在本审计里假装
;;; 解决；见 document-contract.md §6。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defparameter *root* (truename (merge-pathnames "../.." *load-truename*)))

(defun file-text (path)
  (with-open-file (stream path :external-format :utf-8)
    (with-output-to-string (out)
      (loop for line = (read-line stream nil nil)
            while line
            do (write-string line out)
               (terpri out)))))

(defun file-contains-p (path needle)
  (search needle (file-text path)))

(defun has-legacy-layout-call-p (path)
  "真正的旧布局调用；排除同名的 SLOT 定义（`(layout-document :initform ...)`）。"
  (with-open-file (stream path :external-format :utf-8)
    (loop for line = (read-line stream nil nil)
          while line
          for code = (subseq line 0 (or (position #\; line) (length line)))
          thereis (and (not (search ":initform" code))
                       (or (search "(layout-document " code)
                           (search "(draw-document " code)
                           (search "(eikonal.editor.base::layout-document " code)
                           (search "(eikonal.editor.base::draw-document " code))))))

(let* ((asd (merge-pathnames "code/typesetting/eikonal.typesetting.asd" *root*))
       (surface (merge-pathnames "code/gui/clim-esa/document-surface-layout.lisp" *root*))
       (window (merge-pathnames "code/gui/clim-esa/document-window.lisp" *root*))
       (engine (merge-pathnames "code/typesetting/engine-document.lisp" *root*))
       (main (merge-pathnames "code/gui/clim-esa/main-surface.lisp" *root*))
       (legacy
         (loop for path in (directory (merge-pathnames "code/**/*.lisp" *root*))
               when (has-legacy-layout-call-p path)
                 collect (enough-namestring path *root*))))
  (check "typesetting 依赖 eikonal.document"
         (file-contains-p asd "eikonal.document"))
  (check "typesetting 不依赖 cluffer"
         (not (file-contains-p asd "cluffer")))
  (check "编辑面用 typeset-document"
         (file-contains-p surface "(eikonal.typesetting:typeset-document"))
  (check "document 窗口用 typeset-document"
         (file-contains-p window "(eikonal.typesetting:typeset-document"))
  (check "typesetting 从 document 取节点"
         (file-contains-p engine "document-nodes"))
  (check "没有旧 layout-document / draw-document 调用"
         (null legacy)
         (format nil "~{~a~^, ~}" legacy))
  (check "line view 走只读 session"
         (file-contains-p main "make-read-only-session")))


;;; ---------------------------------------------------------------------------
;;; 行为级：布局真的从 document 节点来
;;; ---------------------------------------------------------------------------

(defclass audit-inline-object (eikonal.document:inline-object) ()
  (:documentation "审计专用的行内对象：只提供一个固定 8×8 的规则盒。"))

(defmethod eikonal.typesetting:typeset-node ((node audit-inline-object) context)
  (declare (ignore context))
  (eikonal.typesetting:make-rule :width 8.0 :height 8.0 :depth 2.0))

(defun audit-metrics ()
  (eikonal.typesetting:make-fixed-metrics))

(defun typeset-document* (document &key (width 400))
  (eikonal.typesetting:typeset-document document (audit-metrics) :width width))

(defun line-boxes (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout) collect line))

(defun line-boxes-of (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        append (eikonal.typesetting:line-box-boxes line)))

(defun text-boxes (layout)
  (remove-if-not #'eikonal.typesetting:text-box-p (line-boxes-of layout)))

(defun object-boxes (layout)
  (remove-if #'eikonal.typesetting:text-box-p (line-boxes-of layout)))

(defun node-at (document index)
  (ignore-errors (eikonal.document:document-node-at document index)))

(defun box-node (box)
  "盒对应的 document 节点下标：文字盒有自己的槽，对象盒用基类的 %NODE-INDEX。"
  (if (eikonal.typesetting:text-box-p box)
      (eikonal.typesetting:text-box-node-index box)
      (eikonal.typesetting:box-node-index box)))

(defun check-boxes-come-from-nodes ()
  "两个不同的 text-run 各排一行：盒的节点下标必须各指各的。
（一个 text-run 的文档测不出「下标全部写成同一个」这类错。）"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "alpha")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "second"))))
         (boxes (text-boxes (typeset-document* document))))
    (check "每个文本盒的节点下标都指向 document 里真实的 TEXT-RUN"
           (every (lambda (box)
                    (let ((node (node-at document (box-node box))))
                      (and node (eq (eikonal.document:node-kind node) :text))))
                  boxes)
           (format nil "~s" (mapcar #'box-node boxes)))
    (check "盒文本是那个节点文本的子串（下标不会全体指向同一个节点）"
           (every (lambda (box)
                    (let ((node (node-at document (box-node box))))
                      (and node
                           (search (eikonal.typesetting:text-box-string box)
                                   (eikonal.document:node-text node)))))
                  boxes)
           (format nil "~s" (mapcar (lambda (box)
                                      (list (eikonal.typesetting:text-box-string box)
                                            (box-node box)))
                                    boxes)))))

(defun check-swapped-nodes ()
  (let* ((before (typeset-document*
                  (eikonal.document:make-simple-document
                   :nodes (list (eikonal.document:make-text-run "first")
                                (eikonal.document:make-line-break)
                                (eikonal.document:make-text-run "second")))))
         (after (typeset-document*
                 (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "second")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "first")))))
         (before-text (mapcar #'eikonal.typesetting:text-box-string
                              (text-boxes before)))
         (after-text (mapcar #'eikonal.typesetting:text-box-string
                             (text-boxes after))))
    (check "交换节点文本后盒顺序跟着换（不是从缓冲区行读）"
           (and (equal before-text '("first" "second"))
                (equal after-text '("second" "first")))
           (format nil "~s -> ~s" before-text after-text))))

(defun check-insert-changes-layout ()
  (let* ((document (eikonal.document:make-text-document "one line"))
         (one-line (line-boxes (typeset-document* document))))
    (eikonal.document:document-insert
     document (eikonal.document:document-end-position document)
     (list (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "second line")))
    (let ((two-lines (line-boxes (typeset-document* document))))
      (check "插入 LINE-BREAK 后行数从 1 变 2"
             (and (= 1 (length one-line)) (= 2 (length two-lines)))
             (format nil "~d -> ~d" (length one-line) (length two-lines)))
      (check "改文档后 revision 前进，重新排版拿到新文本"
             (and (plusp (eikonal.document:document-revision document))
                  (member "second"
                          (mapcar #'eikonal.typesetting:text-box-string
                                  (text-boxes (typeset-document* document)))
                          :test #'string=)))
      (check "第二行比第一行低（行 y 由排版算）"
             (< (eikonal.typesetting:line-box-y (first two-lines))
                (eikonal.typesetting:line-box-y (second two-lines)))))))

(defun check-inline-object-box ()
  (let* ((object (make-instance 'audit-inline-object))
         (document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 object
                                 (eikonal.document:make-text-run "b"))))
         (objects (object-boxes (typeset-document* document))))
    (check "行内对象产生一个对象盒，节点下标指向那个 INLINE-OBJECT"
           (and (= 1 (length objects))
                (eql 1 (eikonal.typesetting:box-node-index (first objects)))
                (eq :inline-object
                    (eikonal.document:node-kind
                     (node-at document
                              (eikonal.typesetting:box-node-index
                               (first objects))))))
           (format nil "~d 个对象盒" (length objects)))))

(defun check-layout-cache-and-rows ()
  (let* ((document (eikonal.document:make-text-document "alpha beta gamma"))
         (metrics (audit-metrics))
         (layout (eikonal.typesetting:typeset-document document metrics :width 60))
         (again (eikonal.typesetting:typeset-document document metrics :width 60))
         (wider (eikonal.typesetting:typeset-document document metrics :width 400)))
    (check "同文档同宽度命中 layout 缓存" (eq layout again))
    (check "改宽度会重建布局，且宽行宽下行数更少"
           (and (not (eq layout wider))
                (< (length (line-boxes wider)) (length (line-boxes layout))))
           (format nil "~d < ~d" (length (line-boxes wider))
                   (length (line-boxes layout))))
    (check "行高由固定度量给出（相邻行 y 差 14px），行 y 递增"
           (let* ((ys (mapcar #'eikonal.typesetting:line-box-y (line-boxes layout)))
                  (steps (mapcar #'- (rest ys) ys)))
             (and (equal ys (sort (copy-list ys) #'<))
                  (every (lambda (step) (< (abs (- step 14.0)) 0.001)) steps)))
           (format nil "~s" (mapcar #'eikonal.typesetting:line-box-y
                                   (line-boxes layout))))))

(check-boxes-come-from-nodes)
(check-swapped-nodes)
(check-insert-changes-layout)
(check-inline-object-box)
(check-layout-cache-and-rows)

(unless (report-audit :label "布局权威检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ LAYOUT-AUTHORITY-OK~%")
(finish-output)
