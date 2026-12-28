;;; eikon 的用户命令：插入对象、块、打开/编辑、另存为与导入。
;;;
;;; 所有插入都走 `API:SESSION-EDIT` 的 `:INSERT-OBJECT` / `:INSERT-BLOCK`，
;;; 由 mode 能力与节点能力两道门决定允许与否；公式对象只通过 math 包的公共函数使用。
(cl:in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 上下文
;;; ---------------------------------------------------------------------------

(defun eikon-session ()
  "当前 document session；没有就报一条用户能看懂的错误。"
  (or (api:current-document-session)
      (error "当前窗口不是 document surface，eikon 命令需要一个编辑 surface。")))

(defun eikon-document ()
  (let ((document (api:session-document (eikon-session))))
    (unless (typep document 'base:tree-document)
      (error "当前 surface 不是 tree document。"))
    document))

(defun eikon-caret-range (session)
  (let ((caret (api:view-state-caret (api:session-view-state session))))
    (api:make-document-range caret caret)))

(defun eikon-insert-node (node &optional session)
  "把 NODE 插到当前光标处（替换选区），返回 NODE。"
  (let* ((session (or session (eikon-session)))
         (operation (if (eq (api:node-kind node) :block)
                        :insert-block
                        :insert-object)))
    (api:session-edit session operation
                      :range (eikon-caret-range session)
                      :nodes (list node))
    (api:refresh-current-pane clim:*application-frame*)
    node))

(defun eikon-read-line (prompt &optional default)
  (clim:accept 'string :prompt prompt :default (or default "")))

(defun eikon-current-object ()
  (let* ((session (eikon-session))
         (caret (api:view-state-caret (api:session-view-state session)))
         (document (api:session-document session)))
    (or (api:session-object-at session caret)
        ;; A footnote/formula inside a block has a tree position deeper than
        ;; the root node; SESSION-OBJECT-AT only looks at the root.
        (eikon-inline-object-at-position document caret))))

;;; ---------------------------------------------------------------------------
;;; 对象
;;; ---------------------------------------------------------------------------

(api:define-user-command (eikon-insert-link
                          :name "Insert a link"
                          :command-table api:global-table) ()
  "插入一个链接对象：先问 label，再问 URL。"
  (handler-case
      (let* ((label (eikon-read-line "Link label" ""))
             (url (eikon-read-line "Link URL" "")))
        (when (zerop (length url))
          (error "URL 是空的。"))
        (eikon-insert-node
         (api:make-inline-object (eikonal.hyperlink:make-hyperlink label url)))
        (mini:display-message "已插入链接：~a" url))
    (error (condition)
      (mini:display-message "没有插入链接：~a" condition))))

;;; ---------------------------------------------------------------------------
;;; XR1 X2：引用命令
;;; ---------------------------------------------------------------------------

(defun eikon-current-cross-reference-index ()
  (eikon-cross-reference-index (api:session-document (eikon-session))))

(defun eikon-cross-reference-entry-at-point ()
  "The index entry the current object (a cross-reference) points at, or NIL."
  ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
  (let ((object (ignore-errors (eikon-current-object))))
    (and (typep object 'cross-reference)
         (cross-reference-index-entry object
                                :index (eikon-current-cross-reference-index)))))

(defun eikon-goto-cross-reference-object (object)
  "Move the caret to OBJECT's target, when it resolves.  Returns T on success."
  (let* ((session (eikon-session))
         (entry (cross-reference-index-entry object :index (eikon-current-cross-reference-index)))
         (document (api:session-document session)))
    (if (null entry)
        (progn
          (mini:display-message "引用未解析：~a" (cross-reference-label object))
          nil)
        (progn
          (base:session-set-caret
           session
           (base:document-block-start-position
            document
            (api:make-document-position-path
             (cross-reference-entry-path entry) 0)))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "跳到 ~a"
                                (cross-reference-display-label
                                 ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
                                 entry (ignore-errors
                                         (eikon-document-style document))
                                 document))
          t))))

(api:define-user-command (eikon-insert-cross-reference
                          :name "Insert a cross-reference"
                          :command-table api:global-table) ()
  "Insert a cross-reference to any index target (C-c C-x).

The selector lists every cross-referenceable target, including unlabeled formulas,
figures, headings, tables and code blocks; choosing one materializes an
AUTO/<kind>-N label before inserting, so the cross-reference survives save/reload."
  (handler-case
      (let* ((document (eikon-document))
             (index (eikon-cross-reference-index document))
             (entries (cross-reference-index-entries index)))
        (when (null entries)
          (error "文档里没有可引用的目标。"))
        (let* ((input (eikon-read-line
                       (format nil "Cross-reference (label, or 1-~d)" (length entries))
                       (or (cross-reference-entry-label (first entries)) "")))
               (number (parse-integer input :junk-allowed t))
               (entry (cond
                        ((and number (<= 1 number (length entries)))
                         (nth (1- number) entries))
                        (t (cross-reference-entry-by-label index input)))))
          (unless entry
            (error "没有这个目标：~a" input))
          (multiple-value-bind (label target)
              (cross-reference-materialize-target-label document entry)
            (unless label
              (error "这个目标类型还不能物化 label：~a"
                     (cross-reference-entry-kind entry)))
            (eikon-insert-node
             (api:make-inline-object
              (if target
                  (make-cross-reference target :label label)
                  (make-cross-reference label))))
            (mini:display-message "已插入引用：~a"
                                  (cross-reference-display-label
                                   ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
                                   entry (ignore-errors
                                           (eikon-document-style document))
                                   document)))))
    (error (condition)
      (mini:display-message "没有插入引用：~a" condition))))
(api:define-user-command (eikon-goto-cross-reference
                          :name "Go to the cross-reference target"
                          :command-table api:global-table) ()
  "Jump from the cross-reference at point to its target."
  ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
  (let ((object (ignore-errors (eikon-current-object))))
    (if (typep object 'cross-reference)
        (eikon-goto-cross-reference-object object)
        (mini:display-message "光标处不是引用。"))))

(api:define-user-command (eikon-describe-cross-reference
                          :name "Describe the cross-reference at point"
                          :command-table api:global-table) ()
  "Show the target kind, number, label and path of the cross-reference at point."
  ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
  (let* ((object (ignore-errors (eikon-current-object)))
         (entry (and (typep object 'cross-reference)
                     (cross-reference-index-entry object
                                            :index (eikon-current-cross-reference-index)))))
    (cond
      ((not (typep object 'cross-reference))
       (mini:display-message "光标处不是引用。"))
      ((null entry)
       (mini:display-message "引用悬空：~a" (cross-reference-label object)))
      (t
       (mini:display-message
        "~a：kind=~a number=~a label=~a path=~s"
        (cross-reference-display-text object)
        (cross-reference-entry-kind entry)
        (cross-reference-entry-number entry)
        (cross-reference-entry-label entry)
        (cross-reference-entry-path entry))))))

(api:define-user-command (eikon-citation-report
                          :name "Citation problems report"
                          :command-table api:global-table) ()
  "Report missing bibliography keys/databases and citation counts."
  (handler-case
      (let* ((document (eikon-document))
             (index (eikon-cross-reference-index document))
             (unresolved (cross-reference-index-unresolved index))
             (missing (remove-if-not (lambda (entry)
                                       (eq (getf entry :reason) :missing-key))
                                     unresolved))
             (no-database (remove-if-not (lambda (entry)
                                           (eq (getf entry :reason) :no-database))
                                         unresolved)))
        (mini:display-message
         "文献报告：引用 key ~d 个；缺 key ~d；缺库 ~d~@[（~{~a~^, ~}）~]"
         (length (cross-reference-index-citation-order index))
         (length missing) (length no-database)
         (mapcar (lambda (entry) (getf entry :key)) missing)))
    (error (condition)
      (mini:display-message "文献报告失败：~a" condition))))

(api:define-user-command (eikon-goto-bibliography-entry
                          :name "Go to the bibliography entry"
                          :command-table api:global-table) ()
  "Jump to the :bibliography block; without one, open the ebib entry."
  (handler-case
      (let* ((document (eikon-document))
             (blocks (coerce (eikonal.document:document-nodes document) 'list))
             (bibliography (position-if
                            (lambda (node)
                              (and (typep node 'eikonal.document:block)
                                   (eq (eikonal.document:node-block-kind node)
                                       :bibliography)))
                            blocks)))
        (if bibliography
            (progn
              (let ((session (eikon-session)))
                (base:session-set-caret
                 session
                 (base:document-block-start-position
                  document
                  (api:make-document-position-path (vector bibliography) 0))))
              (api:refresh-current-pane clim:*application-frame*)
              (mini:display-message "跳到参考文献块。"))
            (mini:display-message "没有 :bibliography 块；用 M-x ebib 打开条目。")))
    (error (condition)
      (mini:display-message "跳参考文献失败：~a" condition))))

(api:define-user-command (eikon-rename-cross-reference-label
                          :name "Rename a cross-reference label"
                          :command-table api:global-table) ()
  "Rename a target label and update every cross-reference's remembered label.

Runtime identities are unchanged.  Formula labels are updated in place; a
top-level block is swapped with its new :label attribute."
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (index (eikon-cross-reference-index document))
             (old (cross-reference-normalize-label (eikon-read-line "Label to rename" "")))
             (entry (and old (cross-reference-entry-by-label index old))))
        (unless entry
          (error "没有这个 label：~a" old))
        (let* ((new (cross-reference-normalize-label (eikon-read-line "New label" old)))
               (target (cross-reference-entry-object entry))
               (identity (eikonal.document:document-object-identity target)))
          (unless new (error "新 label 不能为空。"))
          (let ((refs (loop for object in (eikon-all-document-objects
                                            document :type 'cross-reference)
                            when (eql (cross-reference-identity object) identity)
                              collect object)))
            (cond
              ((and target
                    (eikonal.document:document-object-reference-kind target))
               (let ((old-label (eikonal.document:document-object-label target))
                     (old-ref-labels (mapcar #'cross-reference-label refs)))
                 (setf (eikonal.document:document-object-label target) new)
                 (dolist (object refs) (setf (cross-reference-label object) new))
                 (api:note-document-object-edit
                  document
                  (lambda ()
                    (setf (eikonal.document:document-object-label target) old-label)
                    (loop for object in refs
                          for label in old-ref-labels
                          do (setf (cross-reference-label object) label)))
                  (lambda ()
                    (setf (eikonal.document:document-object-label target) new)
                    (dolist (object refs) (setf (cross-reference-label object) new))))
                 (base:tree-document-mark-modified document)))
              (t
               (when (cross-reference-entry-body-target-p entry document)
                 (error "正文内块目标的 label 改名暂不支持：~a" old))
               (let* ((old-ref-labels (mapcar #'cross-reference-label refs))
                      (old-ref-identities (mapcar #'cross-reference-identity refs))
                      (new-node
                        (eikonal.document:node-with-attributes
                         target (list* :label new
                                       (eikonal.document:node-attributes target)))))
                 (%replace-node-at-path
                  document (cross-reference-entry-path entry) new-node)
                 (let ((new-identity
                         (eikonal.document:document-object-identity new-node)))
                   (dolist (object refs)
                     (setf (cross-reference-label object) new
                           (cross-reference-identity object) new-identity))
                   (api:note-document-object-edit
                    document
                    (lambda ()
                      (loop for object in refs
                            for label in old-ref-labels
                            for identity in old-ref-identities
                            do (setf (cross-reference-label object) label
                                     (cross-reference-identity object) identity)))
                    (lambda ()
                      (dolist (object refs)
                        (setf (cross-reference-label object) new
                              (cross-reference-identity object) new-identity))))))
               (base:tree-document-mark-modified document))))
          (cross-reference-index-clear-cache document)
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "已改 label：~a -> ~a" old new)))
    (error (condition)
      (mini:display-message "没有改 label：~a" condition))))

(api:define-user-command (eikon-who-cross-references
                          :name "Who cross-references the object at point"
                          :command-table api:global-table) ()
  "Count cross-references to the object/node at point by identity (not text search)."
  (let* ((document (api:session-document (eikon-session)))
         (caret (api:view-state-caret (api:session-view-state (eikon-session))))
         ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
         (object (ignore-errors (api:session-object-at (eikon-session) caret)))
         (target (or object
                     (let ((path (eikonal.document:document-position-path caret)))
                       (and (plusp (length path))
                            (eikonal.document:document-node-at-path document path)))))
         (identity (and target
                        (eikonal.document:document-object-identity target)))
         (labels '()))
    (when identity
      (dolist (cross-reference (eikon-all-document-objects
                          document :type 'cross-reference))
        (when (eql (cross-reference-identity cross-reference) identity)
          (push (or (cross-reference-label cross-reference) "?") labels))))
    (mini:display-message "被引用 ~d 次~@[（~{~a~^, ~}）~]"
                          (length labels) labels)))

(api:define-user-command (eikon-insert-generated-list
                          :name "Insert a generated list block"
                          :command-table api:global-table) ()
  "Insert :list-of-figures / :list-of-tables / :label-index."
  (handler-case
      (let ((name (cross-reference-normalize-label
                   (eikon-read-line "List kind (list-of-figures/list-of-tables/label-index)"
                                    "list-of-figures"))))
        (let ((kind (find name '("list-of-figures" "list-of-tables" "label-index")
                          :test #'string-equal)))
          (unless kind (error "未知列表：~a" name))
          (eikon-insert-node
           (api:make-block (intern (string-upcase kind) :keyword) '()))
          (eikon-update-generated-blocks (api:session-document (eikon-session)))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "已插入列表：~a" kind)))
    (error (condition)
      (mini:display-message "没有插入列表：~a" condition))))

(api:define-user-command (eikon-cross-reference-report
                          :name "Report cross-reference problems"
                          :command-table api:global-table) ()
  "List duplicate labels, unloaded chapters and dangling cross-references."
  (let* ((document (api:session-document (eikon-session)))
         (index (eikon-cross-reference-index document))
         (duplicates (cross-reference-index-duplicates index))
         (unloaded (cross-reference-index-unloaded index))
         (dangling '()))
    (dolist (object (eikon-all-document-objects
                     document :type 'cross-reference))
      (unless (cross-reference-index-entry object :index index)
        (push (or (cross-reference-label object) "?") dangling)))
    (mini:display-message
     "引用报告：重复 label ~d，未加载章 ~d，悬空 ~d~@[（~{~a~^, ~}）~]"
     (length duplicates) (length unloaded) (length dangling) dangling)))

(api:define-user-command (eikon-insert-document
                          :name "Insert an embedded document cross-reference"
                          :command-table api:global-table) ()
  "插入一个嵌入文档引用（只读、按引用保存）；C-c C-o 打开。"
  (handler-case
      (let* ((path (eikon-read-line "Document path" ""))
             (title (eikon-read-line "Title (optional)" "")))
        (when (zerop (length path))
          (error "路径是空的。"))
        (eikon-insert-node
         (api:make-inline-object
          (make-embedded-document
           :path path :title (if (zerop (length title)) nil title))))
        (mini:display-message "已插入文档引用：~a" path))
    (error (condition)
      (mini:display-message "没有插入文档引用：~a" condition))))

;;; ---------------------------------------------------------------------------
;;; 打开 / 编辑
;;; ---------------------------------------------------------------------------

(api:define-user-command (eikon-refresh-generated-blocks
                          :name "Refresh generated blocks"
                          :command-table api:global-table) ()
  "按当前 style/页头重算 :toc 与 :title-page 的显示内容（不写进文件）。"
  (handler-case
      (let* ((document (eikon-document))
             (count (eikon-update-generated-blocks document)))
        (api:refresh-current-pane clim:*application-frame*)
        (mini:display-message "更新了 ~d 个生成块。" count))
    (error (condition)
      (mini:display-message "更新生成块失败：~a" condition))))

(defun eikon-insert-toc-block (document session &key depth)
  "Insert a top-level :TOC declaration into DOCUMENT via SESSION.

Returns (VALUES BLOCK INSERTED-P).  An existing top-level TOC is returned with
INSERTED-P NIL (the caller refreshes it instead of adding a duplicate).  The
block goes after a leading :TITLE-PAGE, otherwise first; DEPTH defaults to the
style's TOC depth."
  (let* ((style (eikon-document-style document))
         (depth (max 1 (min 6 (or depth
                                  (getf (eikon-style-toc style) :depth)
                                  3))))
         (nodes (coerce (eikonal.document:document-nodes document) 'list))
         (existing
           (loop for node in nodes
                 for index from 0
                 when (and (eikon-generated-block-p node)
                           (eq (eikonal.document:node-block-kind node) :toc))
                   return (values node index))))
    (if existing
        (values existing nil)
        (let* ((after-title
                 (and nodes
                      (typep (first nodes) 'eikonal.document:block)
                      (eq (eikonal.document:node-block-kind (first nodes))
                          :title-page)))
               (index (if after-title 1 0))
               (position (eikonal.document:make-document-position index 0))
               (block (api:make-block :toc '()
                                      :attributes (list :depth depth))))
          (api:session-edit session :insert-block
                            :range (eikonal.document:make-document-range
                                    position position)
                            :nodes (list block))
          (values block t)))))

(api:define-user-command (eikon-insert-toc
                          :name "Insert a table of contents"
                          :command-table api:global-table
                          :safety :write :approval :never
                          :undo-group t :agent-callable :yes) ()
  "在当前 `.eikon` 文档顶部插入可点击的 `:toc` 生成块。

已有目录时不重复插入，只重算并提示；深度取当前 style 的 `:toc :depth`（generic 3、
book 2），标题/编号仍由生成块按标题骨架派生，保存只写声明。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (style (eikon-document-style document))
             (depth (max 1 (min 6 (or (getf (eikon-style-toc style) :depth) 3)))))
        (multiple-value-bind (block inserted)
            (eikon-insert-toc-block document session :depth depth)
          (declare (ignore block))
          (eikon-update-generated-blocks document)
          (api:refresh-current-pane clim:*application-frame*)
          (if inserted
              (mini:display-message
               "已插入目录（深度 ~d）；标题变化后可 M-x eikon-refresh-generated-blocks 重算。"
               depth)
              (mini:display-message "目录已存在（深度 ~d），已刷新。" depth))))
    (error (condition)
      (mini:display-message "没有插入目录：~a" condition))))

(api:define-user-command (eikon-switch-style
                          :name "Switch eikon style"
                          :command-table api:global-table) ()
  "切换当前页的 style：只换解释、不重写树；目标表达不了现有层级就报错不改。"
  (handler-case
      (let* ((document (eikon-document))
             (current (or (eikon-document-style-name document) "generic"))
             (input (api:read-minibuffer-line
                     (clim:frame-standard-input clim:*application-frame*)
                     "Style：" :default current
                     :completions (list-eikon-styles))))
        (when (and input (plusp (length (string-trim '(#\Space #\Tab) input))))
          (eikon-document-set-style
           document (string-trim '(#\Space #\Tab) input))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "style 已切到 ~a。"
                                (eikon-document-style-name document))))
    (error (condition)
      (mini:display-message "切换 style 失败：~a" condition))))

(defun eikon-new-book-document (path title author bibliography)
  "按“新建书”的规则造一个 book document：标题/作者在页头字段，标题页块只留声明。"
  (let ((fields (remove nil
                        (list (cons "style" "book")
                              (unless (zerop (length title))
                                (cons "title" title))
                              (unless (zerop (length author))
                                (cons "author" author))
                              (unless (zerop (length bibliography))
                                (cons "bibliography" bibliography))))))
    (make-eikon-document
     :nodes (list (api:make-block :title-page '())
                  (api:make-block :toc '()
                                  :attributes (list :depth 2)))
     :path path
     :fields fields
     :style (find-eikon-style "book")
     :style-name "book")))

(api:define-user-command (eikon-new-book
                          :name "New book"
                          :command-table api:global-table) ()
  "新建一个 book style 的 `.eikon`：标题页 + TOC 声明（内容打开时生成）。"
  (handler-case
      (let* ((path (eikon-read-line "New book path" "book.eikon"))
             (title (eikon-read-line "Title" ""))
             (author (eikon-read-line "Author" ""))
             (bibliography (eikon-read-line "Bibliography (.bib, optional)" "")))
        (when (zerop (length path))
          (error "路径是空的。"))
        (let* ((full (merge-pathnames (uiop:parse-native-namestring path)
                                      *default-pathname-defaults*))
               (document (eikon-new-book-document full title author bibliography)))
          (eikon-document-save document full)
          (api:open-path (namestring full))
          (mini:display-message "新书：~a" (namestring full))))
    (error (condition)
      (mini:display-message "新建书失败：~a" condition))))

(api:define-user-command (eikon-insert-include
                          :name "Insert include block"
                          :command-table api:global-table) ()
  "插入一个 `:include` 块（只存路径；M-x eikon-load-include-blocks 载入正文）。"
  (handler-case
      (let* ((path (eikon-read-line "Include path（相对当前文件）" ""))
             (title (eikon-read-line "Title (optional)" "")))
        (when (zerop (length path))
          (error "路径是空的。"))
        (let ((block (api:make-block
                      :include '()
                      :attributes (list :path path
                                        :title (unless (zerop (length title))
                                                 title)))))
          (eikon-insert-node (eikon-prepare-include-node block))
          (mini:display-message "已插入 include：~a（M-x eikon-load-include-blocks 载入）"
                                path)))
    (error (condition)
      (mini:display-message "没有插入 include：~a" condition))))

(api:define-user-command (eikon-load-include-blocks
                          :name "Load include blocks"
                          :command-table api:global-table) ()
  "加载当前页所有未加载的 include（递归；循环/缺文件变块级占位）。"
  (handler-case
      (let* ((document (eikon-document))
             ;; 显式“加载 include 块”就是强制加载：不受预算变量影响。
             (eikonal.eikon::*eikon-include-load-budget* nil)
             (eikonal.eikon::*eikon-include-loaded-bytes* 0)
             (count (eikon-load-includes document)))
        (api:refresh-current-pane clim:*application-frame*)
        (mini:display-message "已加载 ~d 个 include。" count))
    (error (condition)
      (mini:display-message "加载 include 失败：~a" condition))))

(api:define-user-command (eikon-unload-chapter
                          :name "Unload chapter"
                          :command-table api:global-table) ()
  "把一章已加载的 include 退回未加载声明（有未保存改动会拒绝）。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (chapters (remove-if-not
                        (lambda (chapter)
                          (let ((node (nth (getf chapter :index)
                                           (coerce (eikonal.document:document-nodes
                                                    document)
                                                   'list))))
                            (and node (eq (eikon-include-status node) :loaded))))
                        (eikon-chapters document))))
        (if (null chapters)
            (mini:display-message "当前书没有已加载的 include 章。")
            (let* ((titles (mapcar (lambda (chapter) (getf chapter :title)) chapters))
                   (input (api:read-minibuffer-line
                           (clim:frame-standard-input clim:*application-frame*)
                           "Unload chapter：" :completions titles))
                   (chapter (and input
                                 (find input chapters
                                       :key (lambda (chapter)
                                              (getf chapter :title))
                                       :test #'string-equal))))
              (when chapter
                (let* ((index (getf chapter :index))
                       (nodes (coerce (eikonal.document:document-nodes document)
                                      'list))
                       (block (nth index nodes)))
                  (eikon-unload-include document block)
                  ;; caret 原来在章内就收回章声明起点，避免指向已删除的 children。
                  (let* ((state (api:session-view-state session))
                         (caret (api:view-state-caret state))
                         (path (eikonal.document:document-position-path caret)))
                    (when (and (plusp (length path)) (= index (aref path 0)))
                      (base:session-set-caret
                       session
                       (base:document-block-start-position
                        document
                        (api:make-document-position-path (vector index) 0)))))
                  (api:refresh-current-pane clim:*application-frame*)
                  (mini:display-message "已卸载：~a" (getf chapter :title)))))))
    (error (condition)
      (mini:display-message "卸载失败：~a" condition))))

(api:define-user-command (eikon-unload-all-chapters
                          :name "Unload all chapters"
                          :command-table api:global-table) ()
  "卸载当前书所有已加载的 include 章；有未保存改动时先问一次。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (force nil))
        (when (eikonal.base:tree-document-modified-p document)
          (let ((answer (api:read-minibuffer-line
                         (clim:frame-standard-input clim:*application-frame*)
                         "有未保存改动；丢弃并卸载？(yes/no) ")))
            (unless (and answer (string-equal answer "yes"))
              (error "已取消；先保存再卸载。"))
            (setf force t)))
        (let ((count (eikon-unload-all-includes document :force force)))
          (let* ((state (api:session-view-state session))
                 (caret (api:view-state-caret state))
                 (path (eikonal.document:document-position-path caret)))
            (when (plusp (length path))
              (base:session-set-caret
               session
               (base:document-block-start-position
                document
                (api:make-document-position-path (vector 0) 0)))))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "已卸载 ~d 章。" count)))
    (error (condition)
      (mini:display-message "卸载失败：~a" condition))))

(api:define-user-command (eikon-load-style
                          :name "Load eikon style"
                          :command-table api:global-table) ()
  "按约定加载 `eikonal.eikon.<name>` 并在未改动时重开当前页（BK1 P1）。

未加载 style 的页面只读打开；加载后这里重新按页头读一遍。有未保存改动时不自动
重开，先保存再执行。"
  (handler-case
      (let* ((document (eikon-document))
             (default (or (eikon-document-style-name document) "generic"))
             (input (api:read-minibuffer-line
                     (clim:frame-standard-input clim:*application-frame*)
                     "Style（generic/book/…）：" :default default))
             (name (and input
                        (string-downcase
                         (string-trim '(#\Space #\Tab) input)))))
        (cond
          ((or (null name) (zerop (length name)))
           (mini:display-message "没有输入 style 名。"))
          ((find-eikon-style name)
           (mini:display-message "style ~a 已经加载。" name))
          (t
           (asdf:load-system (format nil "eikonal.eikon.~a" name))
           (let ((path (base:tree-document-path document)))
             (cond
               ((null path)
                (mini:display-message
                 "已加载 style ~a；当前页没有文件路径，另存后重开。" name))
               ((base:tree-document-modified-p document)
                (mini:display-message
                 "已加载 style ~a；当前页有未保存改动，保存后再打开。" name))
               (t
                (api:open-path (namestring path))
                (mini:display-message "已加载 style ~a 并重开。" name)))))))
    (error (condition)
      (mini:display-message "加载 style 失败：~a" condition))))

(defun eikon-open-embedded (object)
  (let ((path (embedded-document-resolved-path object)))
    (cond
      ((not (probe-file path))
       (mini:display-message "嵌入文档不存在：~a" (namestring path)))
      ((base:tree-document-format-p path)
       (api:open-path (namestring path)))
      (t
       (mini:display-message "不是已注册的文档格式：~a" (namestring path))))))

(defun eikon-open-link (object)
  (api:open-link object))

(defmethod eikonal.hyperlink:followable-p ((object embedded-document-object))
  t)

(defmethod api:open-link ((object embedded-document-object))
  "嵌入文档引用：打开目标页面（缺文件时明确提示）。"
  (eikon-open-embedded object))

(defmethod eikonal.hyperlink:followable-p ((object cross-reference))
  "HX1.4: cross-references take part in the same follow protocol as hyperlinks."
  t)

(defmethod api:open-link ((object cross-reference))
  "Follow a cross-reference: navigate to its target and record window history."
  (let ((opened (eikon-goto-cross-reference-object object)))
    (when opened
      (eikonal.hyperlink:note-followed object))
    opened))

(api:define-user-command (eikon-open-at-point
                          :name "Open link/object/embedded document at point"
                          :command-table api:global-table) ()
  "打开光标处的链接、图片、嵌入文档；公式则进入结构编辑。

HX1.4：hyperlink 与 cross-reference 走同一个 OPEN-LINK follow 协议，
命令不再按类型硬分派；其余可打开对象也由 OPEN-LINK 方法处理。"
  ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
  (let ((object (ignore-errors (eikon-current-object))))
    (cond
      ((null object)
       (mini:display-message "光标处没有对象。"))
      ((eikonal.hyperlink:followable-p object)
       (eikon-open-link object))
      (t
       (mini:display-message "这个对象没有打开动作：~a" (type-of object))))))

(defun eikon-edit-link (object)
  "改链接对象的 label/URL/title；作为 document 对象编辑进事务。"
  (let* ((session (eikon-session))
         (document (api:session-document session))
         (before (list (eikonal.hyperlink:hyperlink-label object)
                       (eikonal.hyperlink:hyperlink-url object)
                       (eikonal.hyperlink:hyperlink-title object)))
         (label (eikon-read-line "Link label"
                                 (eikonal.hyperlink:hyperlink-label object)))
         (url (eikon-read-line "Link URL"
                               (eikonal.hyperlink:hyperlink-url object)))
         (title (eikon-read-line "Title (optional)"
                                 (or (eikonal.hyperlink:hyperlink-title object) "")))
         (after (list label url (if (zerop (length title)) nil title))))
    (when (zerop (length url))
      (error "URL 是空的。"))
    (labels ((install (values)
               (eikonal.hyperlink:edit-hyperlink
                object
                :label (first values) :url (second values)
                :title (third values))))
      (apply #'eikonal.hyperlink:edit-hyperlink object
             :label label :url url :title (third after))
      (api:note-document-object-edit
       document
       (lambda () (install before))
       (lambda () (install after))))
    (api:refresh-current-pane clim:*application-frame*)
    (mini:display-message "已改链接：~a" url)))

(api:define-user-command (eikon-edit-object
                          :name "Edit the object at point"
                          :command-table api:global-table) ()
  "编辑光标处对象：公式进入结构编辑，图片改 alt；链接编辑随 link P1。"
  ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
  (let ((object (ignore-errors (eikon-current-object))))
    (cond
      ((and (null object) (eikon-in-footnote-body-edit-p))
       (eikon-exit-footnote-body-edit))
      ((null object)
       (mini:display-message "光标处没有对象。"))
      ((eikonal.document:edit-document-object object)
       nil)
      ((typep object 'eikonal.hyperlink:hyperlink-object)
       (eikon-edit-link object))
      ((typep object 'embedded-document-object)
       (mini:display-message "嵌入文档是只读引用；C-c C-o 打开它。"))
      (t
       (mini:display-message "这个对象没有编辑动作：~a" (type-of object))))))

;;; ---------------------------------------------------------------------------
;;; 块
;;; ---------------------------------------------------------------------------

(defun eikon-block-children (text &key text-attributes)
  "TEXT（可含换行）→ 块内节点：非空行 text-run，行间 line-break."
  (let* ((lines (uiop:split-string text :separator '(#\Newline)))
         (nodes '()))
    (loop for line in lines
          for index from 0
          do (unless (zerop (length line))
               (push (api:make-text-run line :attributes text-attributes) nodes))
          do (when (< index (1- (length lines)))
               (push (api:make-line-break) nodes)))
    (nreverse nodes)))

(defun eikon-insert-block (kind text &key attributes)
  "Insert a block of KIND; headings also mark their text runs as heading text."
  (let* ((level (and (eq kind :heading)
                     (or (getf attributes :level) 1)))
         (text-attributes (and level (list :heading-level level))))
    (eikon-insert-node
     (api:make-block kind
                     (eikon-block-children text :text-attributes text-attributes)
                     :attributes attributes))))

(defun eikon-heading-label (level)
  (case level
    (1 "Section")
    (2 "Subsection")
    (3 "Subsubsection")
    (t (format nil "Level ~d heading" level))))

(defun eikon-insert-heading-at-level (level)
  "Prompt for a title and insert a heading block at LEVEL (1–6)."
  (handler-case
      (let* ((label (eikon-heading-label level))
             (text (eikon-read-line (format nil "~a title" label) "")))
        (when (zerop (length text)) (error "标题是空的。"))
        (eikon-insert-block :heading text :attributes (list :level level))
        (mini:display-message "已插入~a" label))
    (error (condition)
      (mini:display-message "没有插入标题：~a" condition))))

(api:define-user-command (eikon-insert-heading
                          :name "Insert a section heading"
                          :command-table api:global-table) ()
  "插入一个一级标题（旧入口；M-1 / C-c C-h 同效）。"
  (eikon-insert-heading-at-level 1))

(api:define-user-command (eikon-insert-section
                          :name "Insert a section"
                          :command-table api:global-table) ()
  "插入一级章节标题（自动编号）。"
  (eikon-insert-heading-at-level 1))

(api:define-user-command (eikon-insert-subsection
                          :name "Insert a subsection"
                          :command-table api:global-table) ()
  "插入二级小节标题（自动编号）。"
  (eikon-insert-heading-at-level 2))

(api:define-user-command (eikon-insert-subsubsection
                          :name "Insert a subsubsection"
                          :command-table api:global-table) ()
  "插入三级小小节标题（自动编号）。"
  (eikon-insert-heading-at-level 3))

(api:define-user-command (eikon-insert-list
                          :name "Insert a list block"
                          :command-table api:global-table) ()
  "插入一个无序列表块；每行一项。"
  (handler-case
      (let ((text (eikon-read-line "List items (one per line)" "")))
        (when (zerop (length text)) (error "列表是空的。"))
        (eikon-insert-block :unordered-list text)
        (mini:display-message "已插入列表"))
    (error (condition)
      (mini:display-message "没有插入列表：~a" condition))))

(api:define-user-command (eikon-insert-quote
                          :name "Insert a quote block"
                          :command-table api:global-table) ()
  "插入一个引用块。"
  (handler-case
      (let ((text (eikon-read-line "Quote" "")))
        (when (zerop (length text)) (error "引用是空的。"))
        (eikon-insert-block :quote text)
        (mini:display-message "已插入引用"))
    (error (condition)
      (mini:display-message "没有插入引用：~a" condition))))

(api:define-user-command (eikon-insert-code
                          :name "Insert a code block"
                          :command-table api:global-table) ()
  "插入一个代码块。"
  (handler-case
      (let ((text (eikon-read-line "Code" "")))
        (when (zerop (length text)) (error "代码是空的。"))
        (eikon-insert-block :code text)
        (mini:display-message "已插入代码块"))
    (error (condition)
      (mini:display-message "没有插入代码块：~a" condition))))

(api:define-user-command (eikon-insert-abstract
                          :name "Insert an abstract block"
                          :command-table api:global-table) ()
  "插入摘要内容块（:abstract）。摘要是正文内容，不是页头字段。"
  (handler-case
      (let ((text (eikon-read-line "Abstract" "")))
        (when (zerop (length text)) (error "摘要是空的。"))
        (eikon-insert-block :abstract text)
        (mini:display-message "已插入摘要"))
    (error (condition)
      (mini:display-message "没有插入摘要：~a" condition))))

(api:define-user-command (eikon-insert-keywords
                          :name "Insert a keywords block"
                          :command-table api:global-table) ()
  "插入关键词内容块（:keywords）。关键词是正文内容，不是页头字段。"
  (handler-case
      (let ((text (eikon-read-line "Keywords" "")))
        (when (zerop (length text)) (error "关键词是空的。"))
        (eikon-insert-block :keywords text)
        (mini:display-message "已插入关键词"))
    (error (condition)
      (mini:display-message "没有插入关键词：~a" condition))))

(api:define-user-command (eikon-insert-table
                          :name "Insert a table block"
                          :command-table api:global-table) ()
  "插入一个 2×2 表格块；单元格内容之后再编辑。"
  (handler-case
      (progn
        (eikon-insert-node
         (doc:make-block
          :table
          (loop repeat 2
                collect (doc:make-block
                         :table-row
                         (list (doc:make-empty-table-cell)
                               (doc:make-empty-table-cell))))
          :attributes '(:columns 2 :rows 2)))
        (mini:display-message "已插入 2×2 表格"))
    (error (condition)
      (mini:display-message "没有插入表格：~a" condition))))

;;; ---------------------------------------------------------------------------
;;; 保存 / 只读 / 导入
;;; ---------------------------------------------------------------------------

(defun eikon-default-eikon-path (path)
  (if path
      (make-pathname :type "eikon" :defaults (pathname path))
      (merge-pathnames "untitled.eikon" (uiop:getcwd))))

(api:define-user-command (eikon-save-as
                          :name "Save the eikon document as .eikon"
                          :command-table api:global-table) ()
  "把当前 tree 文档另存为 `.eikon`。"
  (handler-case
      (let* ((session (eikon-session))
             (document (eikon-document))
             (default (eikon-default-eikon-path
                       (base:tree-document-path document)))
             (input (eikon-read-line "Save as" (namestring default)))
             (path (pathname input)))
        (when (zerop (length input))
          (error "路径是空的。"))
        (base:tree-document-save-as document path)
        ;; 另存之后只读 header 清掉，用户可以继续编辑。
        (setf (base:tree-document-read-only-p document) nil
              (api:session-read-only-p session) nil)
        ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
        (ignore-errors
          (api:document-surface-sync-command-table clim:*application-frame*))
        (api:refresh-current-pane clim:*application-frame*)
        (mini:display-message "已另存为：~a" (namestring path)))
    (error (condition)
      (mini:display-message "没有另存：~a" condition))))

(api:define-user-command (eikon-save
                          :name "Save the eikon document"
                          :command-table api:global-table) ()
  "把当前 tree 文档存回它的文件。"
  (handler-case
      (let ((document (eikon-document)))
        (when (base:tree-document-read-only-p document)
          (error "文档是只读的；用 M-x eikon-save-as 另存为 .eikon。"))
        (let ((path (base:tree-document-save document)))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "已保存：~a" (namestring path))))
    (error (condition)
      (mini:display-message "存不了：~a" condition))))

(api:define-user-command (eikon-toggle-read-only
                          :name "Toggle the eikon document read-only flag"
                          :command-table api:global-table) ()
  "切换 tree 文档与当前 session 的只读状态。"
  (let* ((session (eikon-session))
         (document (eikon-document))
         (read-only (not (base:tree-document-read-only-p document))))
    (setf (base:tree-document-read-only-p document) read-only
          (api:session-read-only-p session) read-only)
    ; swallow-ok: EIKON 命令的可选当前对象/样式查询与 UI 命令表同步回落；主命令结果另行报告
    (ignore-errors
      (api:document-surface-sync-command-table clim:*application-frame*))
    (mini:display-message "只读：~:[否~;是~]" read-only)))

(defun eikon-import-document-path (path &optional session)
  "把 PATH 的页面铺平插入 SESSION（缺省当前 session），返回插入的节点数。"
  (let ((path (pathname path)))
    (unless (base:tree-document-format-p path)
      (error "不是已注册的文档格式：~a" (namestring path)))
    (let ((source (base:tree-document-load path))
          (session (or session (eikon-session)))
          (count 0))
      (loop for index from 0 below (api:document-node-count source)
            for node = (api:document-node-at source index)
            do (case (api:node-kind node)
                 ((:text :line-break)
                  (api:session-edit
                   session :insert-text
                   :range (eikon-caret-range session)
                   :nodes (list node)))
                 ((:inline-object :block)
                  (eikon-insert-node node session)))
               (incf count))
      (api:refresh-current-pane clim:*application-frame*)
      count)))

(api:define-user-command (eikon-import-document
                          :name "Import a document and flatten it"
                          :command-table api:global-table) ()
  "把另一个 `.eikon` 的内容铺平插入光标处（不保留引用）。"
  (handler-case
      (let ((input (eikon-read-line "Import document" "")))
        (when (zerop (length input)) (error "路径是空的。"))
        (let ((count (eikon-import-document-path (pathname input))))
          (api:refresh-current-pane clim:*application-frame*)
          (mini:display-message "已导入 ~a 个节点：~a" count input)))
    (error (condition)
      (mini:display-message "没有导入：~a" condition))))

(api:define-user-command (eikon-exit-footnote-edit
                          :name "Exit footnote body edit"
                          :command-table api:global-table) ()
  "退出脚注正文编辑，回到主文档（C-c C-]）。"
  (eikon-exit-footnote-body-edit))

(defun eikon-read-display-form (prompt)
  (let ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                           (eikon-read-line prompt ""))))
    (when (zerop (length text))
      (return-from eikon-read-display-form nil))
    (let ((*read-eval* nil))
      (multiple-value-bind (form end) (read-from-string text)
        (unless (every (lambda (character)
                         (member character
                                 '(#\Space #\Tab #\Newline #\Return)))
                       (subseq text end))
          (error "有多余内容：~a" (subseq text end)))
        form))))

(api:define-user-command (eikon-set-display-function
                          :name "Set a page display function"
                          :command-table api:global-table) ()
  "编辑当前页 :functions 中某一展示槽的函数；留空移除该槽。"
  (handler-case
      (let* ((document (eikon-document))
             (slot (eikon-read-line "Display slot" ""))
             (source (eikon-read-display-form
                      "Function form (empty removes)")))
        (when (zerop (length (string-trim '(#\Space #\Tab) slot)))
          (error "槽名是空的。"))
        (eikon-document-set-display-functions
         document
         (eikon-display-functions-updated
          (eikon-document-display-functions document) slot source))
        (api:refresh-current-pane clim:*application-frame*)
        (mini:display-message "已更新展示槽 ~a 的函数。" slot))
    (error (condition)
      (mini:display-message "没有修改函数：~a" condition))))

(api:define-user-command (eikon-set-display-helper
                          :name "Set a page display helper"
                          :command-table api:global-table) ()
  "编辑当前页 :helpers 中某一 helper；留空移除该 helper。"
  (handler-case
      (let* ((document (eikon-document))
             (name (eikon-read-line "Helper name" ""))
             (source (eikon-read-display-form
                      "Helper form (empty removes)")))
        (when (zerop (length (string-trim '(#\Space #\Tab) name)))
          (error "helper 名是空的。"))
        (eikon-document-set-display-helpers
         document
         (eikon-display-helpers-updated
          (eikon-document-display-helpers document) name source))
        (api:refresh-current-pane clim:*application-frame*)
        (mini:display-message "已更新 helper ~a。" name))
    (error (condition)
      (mini:display-message "没有修改 helper：~a" condition))))

;;; ---------------------------------------------------------------------------
;;; 键位
;;; ---------------------------------------------------------------------------

(tbl:set-key 'eikon-insert-link 'api:global-table
             '((#\c :control) (#\l :control)))
(tbl:set-key 'eikon-insert-document 'api:global-table
             '((#\c :control) (#\d :control)))
(tbl:set-key 'eikon-open-at-point 'api:global-table
             '((#\c :control) (#\o :control)))
(tbl:set-key 'eikon-insert-cross-reference 'api:global-table
             '((#\c :control) (#\x :control)))
(tbl:set-key 'eikon-edit-object 'api:global-table
             '((#\c :control) (#\e :control)))
(tbl:set-key 'eikon-exit-footnote-edit 'api:global-table
             '((#\c :control) (#\] :control)))
(tbl:set-key 'eikon-insert-table 'api:global-table
             '((#\c :control) (#\t :control)))
(tbl:set-key 'eikon-insert-heading 'api:global-table
             '((#\c :control) (#\h :control)))
(tbl:set-key 'eikon-insert-section 'api:global-table
             '((#\1 :meta)))
(tbl:set-key 'eikon-insert-subsection 'api:global-table
             '((#\2 :meta)))
(tbl:set-key 'eikon-insert-subsubsection 'api:global-table
             '((#\3 :meta)))
(tbl:set-key 'eikon-insert-list 'api:global-table
             '((#\c :control) (#\j :control)))
(tbl:set-key 'eikon-insert-quote 'api:global-table
             '((#\c :control) (#\q :control)))
(tbl:set-key 'eikon-insert-code 'api:global-table
             '((#\c :control) (#\k :control)))

(register-eikon-format)
