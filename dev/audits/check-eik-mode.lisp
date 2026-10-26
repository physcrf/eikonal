;;; 审计：eik-mode / eik-document —— `.eik` 以 document tree 为内容真相。
;;;
;;;   * `.eik` → eik-mode；页面 ↔ 节点 codec 保住字符串、`:LINE` 与行内对象；
;;;   * 打开 → 编辑 → 保存 → 重开不丢对象；
;;;   * 块页面 v2（`MAKE-BLOCK-PAGE`）可序列化/反序列化，v1 flat 页面照读；
;;;   * 只读 header 进 session 的只读门，编辑被拒绝；
;;;   * eik-mode 的能力包括 inline object / object.edit / 五种块。
;;;
;;;   sbcl --non-interactive --load check-eik-mode.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defparameter *dir*
  (merge-pathnames (format nil "eikonal-eik-mode-~d/" (get-universal-time))
                   (uiop:temporary-directory)))

(ensure-directories-exist *dir*)

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun r (start end)
  (eikonal.document:make-document-range start end))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun node-kinds (document)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:document-nodes document)))

(defun read-file (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (read-sequence text in)
      text)))

(defun not-allowed-condition (thunk)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.base:document-operation-not-allowed (condition) condition)))

(defun make-formula ()
  (eikonal.math:make-math-formula '(= x 1) :style :inline))

;;; ---------------------------------------------------------------------------
;;; 1. 文件类型与能力
;;; ---------------------------------------------------------------------------

(check "eik-mode 已登记" (not (null (eikonal.base:find-mode "eik-mode"))))
(check ".eik 自动选 eik-mode"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit-page.eik")
           eikonal.base:eik-mode))
(check ".eik 是 document 文件"
       (eikonal.base:document-file-p #p"/tmp/eikonal-audit-page.eik"))

(let ((capabilities
        (eikonal.base:mode-document-capabilities eikonal.base:eik-mode)))
  (dolist (capability '(:text.edit :inline.link :inline.image :inline.object
                        :object.edit :block.heading :block.list :block.quote
                        :block.code :block.table :block.edit :selection :copy))
    (check (format nil "eik-mode 能力含 ~a" capability)
           (member capability capabilities)))
  (check "eik-mode 允许 :EDIT-OBJECT"
         (eikonal.base:mode-allows-operation-p
          eikonal.base:eik-mode :edit-object
          :node (eikonal.document:make-inline-object (make-formula))))
  (check "eik-mode 允许 :SET-HEADING"
         (eikonal.base:mode-allows-operation-p
          eikonal.base:eik-mode :set-heading))
  (check "eik-mode 允许 :INSERT-TABLE"
         (eikonal.base:mode-allows-operation-p
          eikonal.base:eik-mode :insert-table)))

;;; ---------------------------------------------------------------------------
;;; 2. flat 页面 ↔ 节点，对象原样保住
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "flat.eik" *dir*))
       (link (eikonal.document:make-link "link" "https://example.com"))
       (formula (make-formula))
       (page (eikonal.base:document "hello" :line link formula))
       (document (eikonal.base:eik-document-from-page page :path path))
       (source (eikonal.base:mode-serialize-document
                eikonal.base:eik-mode document))
       (back (eikonal.base:mode-parse-document
              eikonal.base:eik-mode source :path path)))
  (check "flat 页面写出 eikonal-version 2"
         (search "eikonal-version: 2" source))
  (check "flat 页面节点是 text/line-break/object/object"
         (equal (node-kinds document)
                '(:text :line-break :inline-object :inline-object))
         (format nil "~s" (node-kinds document)))
  (check "flat 重开后节点形状不变"
         (equal (node-kinds back)
                '(:text :line-break :inline-object :inline-object)))
  (check "链接对象往返"
         (eq (eikonal.document:document-object-kind
              (eikonal.document:node-object
               (eikonal.document:document-node-at back 2)))
             :link))
  (check "公式对象往返"
         (eq (eikonal.document:document-object-kind
              (eikonal.document:node-object
               (eikonal.document:document-node-at back 3)))
             :math-formula))
  (check "flat 页面形式往返相等"
         (equal (eikonal.base:eik-document-form document)
                (eikonal.base:eik-document-form back)))
  (eikonal.base:eik-document-save document)
  (let ((loaded (eikonal.base:eik-document-load path)))
    (check "保存后文件存在" (probe-file path))
    (check "保存后 load 不丢对象"
           (equal (node-kinds loaded)
                  '(:text :line-break :inline-object :inline-object)))
    (check "保存后 modified 为假"
           (not (eikonal.base:eik-document-modified-p loaded)))
    (check "load 记下路径"
           (equal (namestring path)
                  (namestring (eikonal.base:eik-document-path loaded))))))

;;; ---------------------------------------------------------------------------
;;; 3. tree session：文本编辑 / undo / redo
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.base:make-eik-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.base:make-document-session
                 document :mode eikonal.base:eik-mode :backend :tree)))
  (check "eik-mode session 用 :TREE backend"
         (eq (eikonal.base:session-backend session) :tree))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 1) (p 0 1))
                             :nodes "X")
  (check "tree session 插入写回 eik-document"
         (string= (plain document) "aXbc"))
  (check "eik-document undo 还原"
         (and (eikonal.base:session-undo session)
              (string= (plain document) "abc")))
  (check "eik-document redo 重放"
         (and (eikonal.base:session-redo session)
              (string= (plain document) "aXbc"))))

;;; ---------------------------------------------------------------------------
;;; 4. 块页面 v2
;;; ---------------------------------------------------------------------------

(let* ((heading
         (eikonal.document:make-block
          :heading
          (list (eikonal.document:make-text-run "Title"))
          :attributes '(:level 1)))
       (item (eikonal.document:make-block
              :list
              (list (eikonal.document:make-text-run "one")
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run "two"))))
       (document (eikonal.base:make-eik-document
                  :nodes (list heading item
                               (eikonal.document:make-text-run "body"))))
       (source (eikonal.base:mode-serialize-document
                eikonal.base:eik-mode document))
       (back (eikonal.base:mode-parse-document
              eikonal.base:eik-mode source)))
  (check "块页面写出 MAKE-BLOCK-PAGE"
         (and (search "make-block-page" source)
              (search ":heading" source)))
  (check "块页面节点形状"
         (equal (node-kinds document) '(:block :block :text)))
  (check "块重开后节点形状不变"
         (equal (node-kinds back) '(:block :block :text)))
  (let ((first (eikonal.document:document-node-at back 0))
        (second (eikonal.document:document-node-at back 1)))
    (check "标题块 kind 往返"
           (eq (eikonal.document:node-block-kind first) :heading))
    (check "标题块属性往返"
           (equal (eikonal.document:node-attributes first) '(:level 1)))
    (check "标题块子节点往返"
           (string= (eikonal.document:node-plain-text first) "Title"))
    (check "列表块 kind 往返"
           (eq (eikonal.document:node-block-kind second) :list))
    (check "列表块子文本往返"
           (string= (eikonal.document:node-plain-text second)
                    (format nil "one~%two"))))
  (check "块页面形式往返相等"
         (equal (eikonal.base:eik-document-form document)
                (eikonal.base:eik-document-form back))))

;;; ---------------------------------------------------------------------------
;;; 5. 只读 header
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "read-only.eik" *dir*))
       (document (eikonal.base:make-eik-document
                  :nodes (list (eikonal.document:make-text-run "locked"))
                  :read-only t))
       (session (eikonal.base:make-document-session
                 document :mode eikonal.base:eik-mode :backend :tree
                 :read-only t)))
  (eikonal.base:eik-document-save document path)
  (check "只读 header 写进文件"
         (search "eikonal-read-only: t" (read-file path)))
  (let ((loaded (eikonal.base:eik-document-load path)))
    (check "只读 header 读回来"
           (eikonal.base:eik-document-read-only-p loaded))
    (check "只读 document 的 session 也被标成只读"
           (eikonal.base:session-read-only-p
            (eikonal.base:make-document-session
             loaded :mode eikonal.base:eik-mode :backend :tree
             :read-only (eikonal.base:eik-document-read-only-p loaded)))))
  (let ((condition
          (not-allowed-condition
           (lambda ()
             (eikonal.base:session-edit session :insert-text
                                        :range (r (p 0 0) (p 0 0))
                                        :nodes "X")))))
    (check "只读 session 的编辑被拒绝" (not (null condition)))
    (check "只读拒绝的能力是 :DOCUMENT.READ-ONLY"
           (eq (eikonal.base:document-operation-not-allowed-capability condition)
               :document.read-only))
    (check "只读拒绝后正文不变" (string= (plain document) "locked"))))

;;; ---------------------------------------------------------------------------
;;; 6. codec 的 v1 兼容（没有 version 行、flat 页面）
;;; ---------------------------------------------------------------------------

(let* ((v1 (format nil "(eikonal.base:document \"v1\" :line \"page\")~%"))
       (document (eikonal.base:mode-parse-document
                  eikonal.base:eik-mode v1)))
  (check "v1 flat 页面照读"
         (and (string= (plain document) (format nil "v1~%page"))
              (equal (node-kinds document) '(:text :line-break :text)))))

;;; ---------------------------------------------------------------------------
;;; 7. `.eik` 打开到 document surface、对象点击、保存
;;; ---------------------------------------------------------------------------

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(let* ((path (merge-pathnames "surface.eik" *dir*))
       (formula (make-formula))
       (page (eikonal.base:document "a" formula "b"))
       (document (eikonal.base:eik-document-from-page page :path path)))
  (eikonal.base:eik-document-save document)
  (let* ((opened (eikonal.editor.base::open-path (namestring path)))
         (cache eikonal.editor.base::*eik-document-frames*)
         (frame (cdr (assoc path cache :test #'equal))))
    (check "open-path 返回文件对象"
           (and (typep opened 'eikonal.base:editor-object)
                (equal (namestring path)
                       (namestring (eikonal.base:object-path opened)))))
    (check ".eik 打开后登记了 document surface frame"
           (not (null frame)))
    (wait-until (lambda ()
                  (let ((pane (and frame
                                   (eikonal.editor.base:document-surface-pane-of-frame
                                    frame))))
                    (and pane
                         (eikonal.editor.base:document-surface-session pane)
                         (plusp (eikonal.editor.base:document-surface-content-height
                                 pane))))))
    (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame frame))
           (session (eikonal.editor.base:document-surface-session pane))
           (surface-document (eikonal.base:session-document session)))
      (check ".eik surface 的 backend 是 :TREE"
             (eq (eikonal.base:session-backend session) :tree))
      (check ".eik surface 的 mode 是 eik-mode"
             (eq (eikonal.base:session-mode session) eikonal.base:eik-mode))
      ;; 文本编辑 + C-x C-s 保存。
      (eikonal.base:session-edit
       session :insert-text
       :range (r (eikonal.document:document-end-position surface-document)
                 (eikonal.document:document-end-position surface-document))
       :nodes "Z")
      (let ((eikonal.clim:*application-frame* frame))
        (eikonal.editor.base::com-document-editor-save))
      (let ((text (read-file path)))
        (check "document surface 的保存命令写回正文"
               (search "Z" text)
               (format nil "~s" text)))
      ;; 对象点击：用**加载后**的 formula 对象，不是写盘前那个。
      (let* ((node (eikonal.document:document-node-at surface-document 1))
             (loaded-formula (eikonal.document:node-object node))
             (layout (eikonal.editor.base:document-surface-layout pane))
             (box (find-if
                   (lambda (box)
                     (eq (eikonal.editor.base:document-layout-box-kind box)
                         :object))
                   (eikonal.editor.base:document-layout-boxes layout))))
        (check ".eik 对象节点是公式"
               (eq (eikonal.document:document-object-kind loaded-formula)
                   :math-formula))
        (check ".eik surface 有对象框" (not (null box)))
        (when box
          (let* ((scroll
                   (eikonal.base:view-state-scroll
                    (eikonal.base:session-view-state session)))
                 (x (+ (eikonal.editor.base:document-layout-box-x box) 5))
                 (y (+ (eikonal.editor.base:document-layout-box-y box) 5
                       (- eikonal.editor.base::+document-surface-inset+ scroll))))
            (check "点击 .eik 对象被 surface 消费"
                   (eikonal.editor.base:document-surface-click pane x y))
            (check "点击 .eik 公式进入结构编辑器"
                   (eikonal.math:formula-editor-active-p loaded-formula))
            (let ((eikonal.clim:*application-frame* frame))
              (eikonal.editor.base::com-document-editor-insert #\2))
            (check "eik surface 里键入字符交给公式"
                   (eikonal.math:formula-editor-active-p loaded-formula)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "eik-mode 检查")
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(if (zerop *failures*)
    (progn (format t "~&@@@ EIK-MODE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EIK-MODE-FAILED~%") (uiop:quit 1)))
