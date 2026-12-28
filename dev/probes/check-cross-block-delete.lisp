;;; check-cross-block-delete.lisp --- 跨块删除：同容器端点、跨块选区、同类文字块合并。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cross-block-delete.lisp
;;;
;;; 用户 2026-12-28：光标处的编辑/删除仍然失败、乱跳。审查发现三条底层口径不一致：
;;;
;;;   1. 块内 run 文本到行内对象/换行前的合法缝隙，tree 会话层仍按「端点必须是
;;;      文字」拒绝；document 层的同一范围其实能删。
;;;   2. 跨顶层块选区删除没有计划：%TREE-BLOCK-EDIT 直接报「跨块编辑未支持」。
;;;   3. 顶层删除后，没有删任何标题时 `loop minimize` 返回 0，把后面的标题误降级。
;;;
;;; 契约：
;;;   * 同一容器内的 offset 范围交给 document 层；
;;;   * 跨块删除整块删除 + 首尾残余；
;;;   * 首尾都是同类可合并文字块（:PARAGRAPH / :LIST-ITEM）时合并，否则保留边界；
;;;   * 删除没有标题的顶层节点不得改后面标题的 :LEVEL；
;;;   * 合并后首尾注解仍存活，被删内容的注解消失；整个删除一次撤销。
;;;
;;; 这是模型层探针；真实按键窗口验证仍按项目约定另记 L3。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(eikonal.base:define-mode probe-cross-block-delete-mode
    (:description "Probe cross-block delete" :lighter "CBD"))

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-cross-block-delete-mode))
  '(:text.edit :selection :copy :block.edit :block.heading
    :block.heading.numbered :block.list :block.table
    :inline.object :object.edit))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun text (string)
  (eikonal.document:make-text-run string))

(defun para (&rest nodes)
  (eikonal.document:make-block :paragraph (copy-list nodes)))

(defun heading (string level)
  (eikonal.document:make-block
   :heading (list (text string)) :attributes (list :level level)))

(defun cell (string)
  (eikonal.document:make-block :table-cell (list (text string))))

(defun table-row (&rest strings)
  (eikonal.document:make-block :table-row (mapcar #'cell strings)))

(defun table (&rest rows)
  (eikonal.document:make-block :table (mapcar (lambda (row) (apply #'table-row row)) rows)))

(defun item (&rest nodes)
  (eikonal.document:make-block :list-item (copy-list nodes)))

(defun pos (path offset)
  (eikonal.document:make-document-position-path
   (coerce path 'vector) offset))

(defun range (start end)
  (eikonal.document:make-document-range start end))

(defun probe-mode ()
  (eikonal.base:find-mode 'probe-cross-block-delete-mode))

(defun make-session (document)
  (eikonal.base:make-document-session
   document :backend :tree :mode (probe-mode)))

(defun shape (document)
  "顶层节点形状：(块种类 标题级别 文本) / (节点种类 文本)。"
  (loop for index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document index)
        collect (if (eq (eikonal.document:node-kind node) :block)
                    (list :block
                          (eikonal.document:node-block-kind node)
                          (getf (eikonal.document:node-attributes node) :level)
                          (eikonal.document:node-plain-text node))
                    (list (eikonal.document:node-kind node)
                          (eikonal.document:node-plain-text node)))))

(defun caret-path (session)
  (let ((caret (eikonal.base:view-state-caret
                (eikonal.base:session-view-state session))))
    (and caret
         (list (coerce (eikonal.document:document-position-path caret) 'list)
               (eikonal.document:document-position-offset caret)))))

(defun plain (document)
  (eikonal.document:document-plain-text document))

;;; ---------------------------------------------------------------------------
;;; 1. 同一容器：端点落在行内对象前的合法缝隙
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha beta ")
                             (eikonal.document:make-inline-object :obj)
                             (text " gamma")))))
       (session (make-session document))
       (start (pos #(0 0) 6))
       (end (pos #(0 1) 0)))
  (check "块内文字到行内对象前的范围不再被文字端点规则拒绝"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :delete-text :range (range start end))
               t)
           (error () nil)))
  (check "删后保留对象、前后文字相接"
         (and (search "alpha  gamma" (plain document))
              (let ((node (eikonal.document:document-node-at document 0)))
                (find :inline-object (eikonal.document:node-children node)
                      :key #'eikonal.document:node-kind)))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 2. 跨块选区：同类段落合并
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (para (text "beta"))
                       (para (text "gamma")))))
       (session (make-session document))
       (before (shape document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(2 0) 3)))
  (check "跨块选区删掉中间段后首尾段落合并"
         (equal (shape document) '((:block :paragraph nil "alma")))
         (format nil "shape=~s" (shape document)))
  (check "合并后的光标在拼接处"
         (equal (list (coerce (eikonal.document:document-position-path
                               (eikonal.base:view-state-caret
                                (eikonal.base:session-view-state session)))
                              'list)
                      (eikonal.document:document-position-offset
                       (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state session))))
                '((0 1) 0))
         (format nil "caret=~s"
                 (eikonal.base:view-state-caret
                  (eikonal.base:session-view-state session))))
  (check "整次合并删除是一次撤销"
         (and (eikonal.base:session-undo session)
              (equal (shape document) before))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 3. 首尾不同类：保留块边界，只删选区内容
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (heading "Alpha" 1)
                       (para (text "beta"))
                       (heading "Gamma" 1))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(2 0) 3)))
  (check "标题首尾不合并，中间段落删除"
         (equal (shape document)
                '((:block :heading 1 "Al")
                  (:block :heading 1 "ma")))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 4. 选区一端正好落在块尾/块首时仍合并
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha")) (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 1) 0) (pos #(1 0) 2)))
  (check "从上一段末尾删到下一段中间：前段整体并入"
         (equal (shape document) '((:block :paragraph nil "alphata")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha")) (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(1 0) 0)))
  (check "删到下一段开头：后段整体并入"
         (equal (shape document) '((:block :paragraph nil "albeta")))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 5. 空块也算被选中的整块
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (para)
                       (para (text "gamma")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(2 0) 3)))
  (check "选区中间的空段落被删掉"
         (equal (shape document) '((:block :paragraph nil "alma")))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 6. 合并时注解按孩子下标一起搬，被删内容的注解消失
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha")) (para (text "beta")))))
       (session (make-session document)))
  (dolist (spec '((#(0 0) 0 2 :a-prefix)
                  (#(0 0) 2 5 :a-deleted)
                  (#(1 0) 0 2 :b-deleted)
                  (#(1 0) 2 4 :b-suffix)))
    (destructuring-bind (path from to label) spec
      (eikonal.document:document-add-annotation
       document
       (eikonal.document:make-annotation
        (pos path from) (pos path to) (list :audit label)))))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(1 0) 2)))
  (let ((labels (mapcar (lambda (annotation)
                          (getf (eikonal.document:annotation-attributes annotation)
                                :audit))
                        (eikonal.document:document-annotations document))))
    (check "合并后首尾注解存活、删除段注解消失"
           (and (member :a-prefix labels)
                (member :b-suffix labels)
                (not (member :a-deleted labels))
                (not (member :b-deleted labels)))
           (format nil "labels=~s" labels))))

;;; ---------------------------------------------------------------------------
;;; 7. 块边界合并入口：段落对段落可合并，标题对段落不行
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha")) (para (text "beta")))))
       (session (make-session document))
       (backward (eikonal.base:document-block-merge-boundary-range
                  document (pos #(1 0) 0) :backward))
       (forward (eikonal.base:document-block-merge-boundary-range
                 document (pos #(0 1) 0) :forward)))
  (check "段落块边界给出可合并范围"
         (and backward forward)
         (format nil "backward=~s forward=~s" backward forward))
  (when backward
    (eikonal.base:session-edit session :delete-text :range backward)
    (check "边界合并删掉块边界、合成一段"
           (equal (shape document) '((:block :paragraph nil "alphabeta")))
           (format nil "shape=~s" (shape document)))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (heading "H" 1) (para (text "body"))))))
  (check "标题与段落边界不冒充可合并块"
         (and (null (eikonal.base:document-block-merge-boundary-range
                     document (pos #(1 0) 0) :backward))
              (null (eikonal.base:document-block-merge-boundary-range
                     document (pos #(0 1) 0) :forward)))))

;;; ---------------------------------------------------------------------------
;;; 8. 删除没有标题的顶层节点不改后面标题级别
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "one"))
                       (para (text "two"))
                       (heading "H" 2))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(1) 0) (pos #(2) 0)))
  (check "删掉中间普通段落后，后面的标题级别保持不变"
         (equal (shape document)
                '((:block :paragraph nil "one")
                  (:block :heading 2 "H")))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 9. 表格边界：跨块删除保留表格结构，只删被选中的格内文字
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (table '("one" "two"))
                       (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(1 0 0 0) 1) (pos #(2 0) 2)))
  (check "表格起点到后一段：表格前格保留前缀、后格内容清掉"
         (equal (shape document)
                '((:block :paragraph nil "alpha")
                  (:block :table nil "o")
                  (:block :paragraph nil "ta")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (table '("one" "two"))
                       (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(1 0 0 0) 1)))
  (check "前一段到表格前格：表格前格保留后缀"
         (equal (shape document)
                '((:block :paragraph nil "al")
                  (:block :table nil "netwo")
                  (:block :paragraph nil "beta")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (table '("one" "two")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0 0 1) 0) (pos #(0 0 1 0) 1)))
  (check "表格起点在格尾：保留前格整字，只删后格被选中的文字"
         (equal (shape document) '((:block :table nil "onewo")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (table '("one" "two")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 0 0 0) 1) (pos #(0 0 1 1) 0)))
  (check "同一表格删到末格尾隙：末格文字也算被删掉"
         (equal (shape document) '((:block :table nil "o")))
         (format nil "shape=~s" (shape document))))

;;; ---------------------------------------------------------------------------
;;; 10. 带嵌套块的列表项：首尾残余逐层收口，不靠树块编辑的「扁平块」限制
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (item (text "one")
                             (para (text "two"))
                             (para (text "three")))
                       (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(1 0) 1) (pos #(2 0) 2)))
  (check "从列表项外层文字删到后一段：保留外层前缀、删掉后面嵌套块"
         (equal (shape document)
                '((:block :paragraph nil "alpha")
                  (:block :list-item nil "o")
                  (:block :paragraph nil "ta")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (item (text "one")
                             (para (text "two"))
                             (para (text "three")))
                       (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 2) (pos #(1 1 0) 1)))
  (check "从前一段删到列表项内嵌块：删掉外层前段、保留内嵌块后缀"
         (equal (shape document)
                '((:block :paragraph nil "al")
                  (:block :list-item nil "wothree")
                  (:block :paragraph nil "beta")))
         (format nil "shape=~s" (shape document))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (para (text "alpha"))
                       (item (text "one")
                             (para (text "two"))
                             (para (text "three")))
                       (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(1 0) 1) (pos #(1 1 0) 1)))
  (check "同一个列表项内跨子容器：首尾残余保留，中间子块删掉"
         (equal (shape document)
                '((:block :paragraph nil "alpha")
                  (:block :list-item nil "owothree")
                  (:block :paragraph nil "beta")))
         (format nil "shape=~s" (shape document)))
  (check "同一个列表项内删完，光标停在块边界而不是钻进嵌套块"
         (equal (caret-path session) '((1 1) 0))
         (format nil "caret=~s" (caret-path session))))

;; 直接孩子 → 内嵌块，且中间还夹着一个整块。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (item (text "one")
                             (para (text "mid"))
                             (para (text "two"))))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 0) 1) (pos #(0 2 0) 1)))
  (check "列表项内直接孩子到内嵌块：中间整块一起删掉"
         (equal (shape document) '((:block :list-item nil "owo")))
         (format nil "shape=~s" (shape document))))

;; 内嵌块 → 后面的直接文字孩子。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (item (text "one")
                             (para (text "two"))
                             (text "tail")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 1 0) 1) (pos #(0 2) 1)))
  (check "列表项内嵌块到直接孩子：起点块留前缀、终点孩子留后缀"
         (equal (shape document) '((:block :list-item nil "onetail")))
         (format nil "shape=~s" (shape document))))

;; 两端都在不同内嵌块，中间还有一整块。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (item (text "one")
                             (para (text "two"))
                             (para (text "mid"))
                             (para (text "three"))))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text :range (range (pos #(0 1 0) 1) (pos #(0 3 0) 2)))
  (check "列表项内两个内嵌块之间：中间块删除、两端块留残余"
         (equal (shape document) '((:block :list-item nil "onetree")))
         (format nil "shape=~s" (shape document))))

(format t "~&@@@ 跨块删除：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[CROSS-BLOCK-DELETE-FAILED~;CROSS-BLOCK-DELETE-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
