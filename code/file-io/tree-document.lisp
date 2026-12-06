;;; tree document 与文件格式注册表：核心不硬编码 `.eikon` 等具体后缀。
;;;
;;; 一个 *tree document* 是「一棵 document 树 = 内容真相」的文件页面：节点、注解、
;;; 路径、只读标志和「落盘那份」的可比较形式。具体页面怎么写、读、序列化由注册的
;;; DOCUMENT-FORMAT 决定；核心只提供：
;;;
;;;   * TREE-DOCUMENT 基类（子类由格式包定义）；
;;;   * 原子写与「改没改」的比较；
;;;   * 后缀 → 格式的注册表（FILE-IO 的 *FILE-FORMATS* 仍负责 :TEXT/:DOCUMENT）；
;;;   * 读一个路径时按格式的 reader 造 document。
;;;
;;; `.eikon` / `eikon-mode` 由 `eikonal.eikon` 包注册；没有该包时 `.eikon` 就是普通
;;; 文本，核心构建不依赖它。旧 `.eik` 后缀已退役，不再由任何包登记。
(cl:in-package #:eikonal.file-io)

;; TREE-DOCUMENT-GUARD.LISP 在本文件之后加载；L8 的落盘基线要用它数字节。
(declaim (ftype (function (t) t) document-file-size)
         (ftype (function (t) t) tree-document-external-change-p))

(defvar *tree-document-ignore-external-change* nil
  "T 时 TREE-DOCUMENT-SAVE 跳过外部改动检查（显式覆盖用）。

只给「覆盖磁盘上的版本」这类用户命令动态绑定；默认 NIL 时外部改写会让保存停在
DOCUMENT-SAVE-CONFLICT 上，不静默覆盖。")

;;; ---------------------------------------------------------------------------
;;; 格式描述
;;; ---------------------------------------------------------------------------

(defstruct (document-format (:constructor %make-document-format))
  "一个可编辑文档格式：后缀、模式、reader/writer 与行视图序列化。

READER 收 PATH，返回一个 TREE-DOCUMENT；WRITER 收 DOCUMENT 与 STREAM；SERIALIZER
收 DOCUMENT 返回只读源码字符串；FORM-FUNCTION 收 DOCUMENT 返回用于「改没改」比较的
页面形式。"
  (name nil :read-only t)
  (types nil :read-only t)
  (mode nil :read-only t)
  ;; G6e：同一后缀可以有两个 major mode；MODE-FUNCTION 按文档内容选。
  (source-mode nil :read-only t)
  (document-mode nil :read-only t)
  (mode-function nil :read-only t)
  (source-text-function nil :read-only t)
  (profile nil :read-only t)
  (reader nil :read-only t)
  (writer nil :read-only t)
  (serializer nil :read-only t)
  (form-function nil :read-only t)
  (suggested-extension nil :read-only t)
  (package nil :read-only t)
  (description "" :read-only t))

(defvar *document-formats* '()
  "后缀（不带点，小写）→ DOCUMENT-FORMAT。最长后缀先赢，与文件类型关联一致。")

(defun register-document-format (name &key types mode reader writer serializer
                                          form-function suggested-extension
                                          source-mode document-mode mode-function
                                          source-text-function profile
                                          (description "")
                                          (legacy nil legacy-supplied-p))
  "登记一个文档格式 NAME，后缀 TYPES；返回格式对象。

同时把每个后缀登记成 FILE-IO 的 `:DOCUMENT` 外部表示，于是打开/保存分派仍走同一张
表。必需 READER 与 WRITER；SERIALIZER 给 line view 的只读源码，FORM-FUNCTION 给
「改没改」比较（缺省用 WRITER 写出的字符串比较，代价高但可用）。

`:LEGACY` 是已退役的关键字（不再使用）：2026-11-14 退役 `.eik` 时删掉，但
`eikonal.markdown` 一直还在传，直到 2026-11-19 清缓存重编译才炸（旧 fasl + 新核心
= UNKNOWN-KEYWORD）。跨仓链接没有版本协商，所以这里留一个**告警窗口**：传了就
warning、值忽略，旧扩展加载时不硬崩；下一个小版本再删。新的调用一律不要再写它。"
  (declare (ignore legacy))
  (when legacy-supplied-p
    (warn "REGISTER-DOCUMENT-FORMAT 的 :LEGACY 已退役（~a 还在传）：`.eik` 不再是页面格式，请删掉这个参数。"
          name))
  (unless (and reader writer)
    (error "文档格式 ~a 需要 reader 与 writer。" name))
  (let* ((types (mapcar (lambda (type)
                          (string-downcase (string-left-trim "." (string type))))
                        (if (listp types) types (list types))))
         (extension (or suggested-extension (first types)))
         (format (%make-document-format
                  :name name
                  :types types
                  :mode mode
                  :source-mode source-mode
                  :document-mode document-mode
                  :mode-function mode-function
                  :source-text-function source-text-function
                  :profile profile
                  :reader reader
                  :writer writer
                  :serializer serializer
                  :form-function form-function
                  :suggested-extension extension
                  ;; 记下登记时的包；退役包时按包名摘掉它留下的格式。
                  :package (and *package* (package-name *package*))
                  :description description)))
    (dolist (type types)
      (setf *document-formats*
            (acons type format
                   (remove type *document-formats* :key #'car :test #'equal))))
    (register-file-format types :document)
    format))

(defun unregister-document-format (types)
  "摘掉后缀 TYPES 的文档格式，返回摘掉的条数。"
  (let* ((keys (mapcar (lambda (type)
                         (string-downcase (string-left-trim "." (string type))))
                       (if (listp types) types (list types))))
         (before (length *document-formats*)))
    (setf *document-formats*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *document-formats*))
    (unregister-file-format keys)
    (- before (length *document-formats*))))

(defun unregister-document-formats-for-package (package)
  "摘掉登记时属于 PACKAGE（包名，大小写不敏感）的所有文档格式，返回条数。"
  (let* ((name (string package))
         (formats (remove-duplicates
                   (loop for entry in *document-formats*
                         for format = (cdr entry)
                         when (and (document-format-package format)
                                   (string-equal name
                                                 (document-format-package format)))
                           collect format)
                   :test #'eq))
         (count 0))
    (dolist (format formats)
      (incf count (if (plusp (unregister-document-format
                              (document-format-types format)))
                      1 0)))
    count))

(defun document-format-source-text-p (format path)
  "PATH 是否应以纯文本 source 模式打开（FUNCTION 存在且回答真）。"
  (let ((function (document-format-source-text-function format)))
    (and function (funcall function path))))

(defun document-format-mode-for-document (format document)
  "按文档内容选 major mode；没有 MODE-FUNCTION 时回落到静态 MODE。"
  (or (let ((function (document-format-mode-function format)))
        (and function (funcall function document)))
      (document-format-mode format)))

(defun document-format-for-path (path)
  "PATH 按最长后缀匹配的 DOCUMENT-FORMAT；没有就 NIL。"
  (let* ((name (if path (string-downcase (file-namestring path)) ""))
         (best nil)
         (best-length -1))
    (when (plusp (length name))
      (dolist (pair *document-formats* best)
        (let ((suffix (concatenate 'string "." (car pair))))
          (when (and (> (length suffix) best-length)
                     (<= (length suffix) (length name))
                     (string= name suffix
                              :start1 (- (length name) (length suffix))))
            (setf best (cdr pair)
                  best-length (length suffix))))))))

(defun document-format-for-type (type)
  "后缀 TYPE（字符串，可带点）的 DOCUMENT-FORMAT；没有就 NIL。"
  (cdr (assoc (string-downcase (string-left-trim "." (string type)))
              *document-formats* :test #'equal)))

(defun tree-document-format-p (path)
  "PATH 是否有一个已注册的 tree 文档格式。"
  (not (null (document-format-for-path path))))

;;; ---------------------------------------------------------------------------
;;; TREE-DOCUMENT
;;; ---------------------------------------------------------------------------

(defclass tree-document (doc:simple-document)
  ((%path :initarg :path :initform nil :accessor tree-document-path)
   (%read-only-p :initarg :read-only :initform nil
                 :accessor tree-document-read-only-p)
   ;; 落盘时用于比较的页面形式；格式的 FORM-FUNCTION 产出它。
   (%saved-form :initform nil :accessor tree-document-saved-form)
   ;; 「改没改」的 O(1) 历史标记：保存时的全局撤销栈顶、它的编辑数、对象编辑 epoch
   ;; 与文档 revision。见 TREE-DOCUMENT-MODIFIED-P（守卫在 TREE-DOCUMENT-GUARD.LISP）。
   (%saved-undo-top :initform nil :accessor tree-document-saved-undo-top)
   (%saved-top-edit-count :initform 0 :accessor tree-document-saved-top-edit-count)
   (%saved-object-epoch :initform 0 :accessor tree-document-saved-object-epoch)
   (%saved-revision :initform 0 :accessor tree-document-saved-revision)
   ;; L8：落盘时盘上那份的 write-date/字节数。保存前比较，外部改动默认不静默覆盖。
   (%saved-file-write-date :initform nil
                           :accessor tree-document-saved-file-write-date)
   (%saved-file-size :initform nil :accessor tree-document-saved-file-size)
   ;; EL1 P2：落盘摘要（节点数/字符数/revision），不再在保存时构造整份页面形式。
   (%saved-summary :initform nil :accessor tree-document-saved-summary)
   ;; 页头/页级元数据改动（style 切换等）不经过 document 事务：显式标脏。
   (%force-modified-p :initform nil :accessor tree-document-force-modified-p)
   ;; 按顶层节点的脏集合（BK1 P2「只写脏章」）：事务提交/撤销/重做时由
   ;; DOCUMENT-NOTE-HISTORY-CHANGE 标；保存时清。见 TREE-DOCUMENT-DIRTY.LISP。
   (%dirty-roots :initform (make-hash-table :test #'eql)
                 :accessor %tree-document-dirty-roots)
   (%dirty-all-p :initform nil :accessor tree-document-dirty-all-p)
   ;; EL1 P3：纯文本索引（叶子 + 起点，按 revision 失效）。见 TREE-DOCUMENT-TEXT.LISP。
   (%text-index :initform nil :accessor %tree-document-text-index)
   (%format :initarg :format :initform nil :accessor tree-document-format))
  (:documentation
   "文件页面的通用树：节点/事务/撤销（SIMPLE-DOCUMENT）加上路径、只读标志、格式和
落盘快照。`.eikon` 的 EIKON-DOCUMENT 是它的子类；核心不引用具体子类。"))

(defmethod document-pathname ((document tree-document))
  "树文档答它自己的 PATH（`.md` / `.eikon` 页面文件）；临时页面 NIL。

**必须特化 EIKONAL.DOCUMENT 的泛型**：以前写成本包内的 `DOCUMENT-PATHNAME`，于是
`SESSION-PATHNAME`（base 包）永远拿不到 tree 页面的路径，`EDITOR-PAGE-DESCRIPTION`
的 PATH 对 `.md`/`.eikon` 全是 NIL。"
  (tree-document-path document))

(defun make-tree-document (&key nodes annotations path read-only format)
  "造一个 TREE-DOCUMENT；具体格式包应该给自己的子类造实例。

空 text-run 在这里就丢掉：没有字符的 run 内部没有缝隙，不能成为节点表的成员。
SIMPLE-DOCUMENT 的构造器也强制同一条不变量（子类直接 MAKE-INSTANCE 时同样生效）。"
  (make-instance 'tree-document
                 :nodes (coerce (doc:normalize-document-nodes nodes) 'vector)
                 :annotations annotations
                 :path path
                 :read-only read-only
                 :format format))

(defgeneric tree-document-comparable-form (document)
  (:documentation
   "DOCUMENT 用于「改没改」比较的页面形式。

默认走格式的 FORM-FUNCTION；没有就报错，格式必须给出一个。"))

(defmethod tree-document-comparable-form ((document tree-document))
  (let ((function (document-format-form-function
                   (tree-document-format document))))
    (if function
        (funcall function document)
        (error "文档格式 ~a 没有 form-function，无法比较改动。"
               (and (tree-document-format document)
                    (document-format-name (tree-document-format document)))))))

(defun tree-document-note-saved (document)
  "把落盘摘要与撤销历史位置记成「盘上那份」。

EL1 P2：不再在保存时构造整份页面形式（10MB 页会多一份同尺寸的 form/字符串）；
`TREE-DOCUMENT-SAVED-FORM` 只作为兼容入口保留为 NIL，需要深比较的审计直接调
`TREE-DOCUMENT-COMPARABLE-FORM`。"
  (let ((top (doc:document-top-undo-transaction document)))
    (setf (tree-document-saved-form document) nil
          (tree-document-saved-summary document)
          (list :nodes (doc:document-node-count document)
                :characters (tree-document-text-length document)
                :revision (doc:document-revision document))
          (tree-document-saved-undo-top document) top
          (tree-document-saved-top-edit-count document)
          (if top (length (doc:document-transaction-edits top)) 0)
          (tree-document-saved-object-epoch document)
          (doc:document-object-edit-epoch document)
          (tree-document-saved-revision document)
          (doc:document-revision document)
          ;; L8：记下「盘上那份」的 stat。LOAD/SAVE 成功之后都在这里，保存前
          ;; TREE-DOCUMENT-EXTERNAL-CHANGE-P 用它比较；没有路径（临时页）时清空。
          (tree-document-saved-file-write-date document)
          (and (tree-document-path document)
               (ignore-errors ; swallow-ok: optional disk metadata (temp page has no file)
                (file-write-date (tree-document-path document))))
          (tree-document-saved-file-size document)
          (and (tree-document-path document)
               (ignore-errors ; swallow-ok: optional disk metadata
                (document-file-size (tree-document-path document)))))
    (clrhash (%tree-document-dirty-roots document))
    (setf (tree-document-dirty-all-p document) nil
          (tree-document-force-modified-p document) nil))
  document)

(defun tree-document-modified-p (document)
  "DOCUMENT 是否与落盘那份不同；热路径不再重算整份页面形式。

1. revision 与保存时相同 -> 没改（O(1)）。
2. 否则看撤销栈顶：保存时是哪条事务、它的编辑数、对象编辑 epoch。撤销回保存点时
   栈顶/编辑数/epoch 都会回到保存那一刻（撤销/重做恢复的是同一些事务对象），于是
   「改了再撤回去」也算没改；继续打字会并进栈顶事务而改变编辑数，对象原地编辑
   （公式/链接/引用）由 epoch 兜住。
3. 页面形式的深比较只在测试/审计显式调用 `TREE-DOCUMENT-COMPARABLE-FORM` 时做；
   保存写盘本身仍是整份写（BK1 P2 的按块保存/EL1 的流式保存再换）。

按顶层块分栈的脏集合留给 P2 的 `:include` 按章保存；P0 的出口是 `modified-p`
在 4MB 页面上 <5ms，这条路径与页面大小无关。"
  (cond
    ((tree-document-force-modified-p document) t)
    ((eql (doc:document-revision document)
          (tree-document-saved-revision document))
     nil)
    (t
     (let* ((top (doc:document-top-undo-transaction document))
            (count (if top
                       (length (doc:document-transaction-edits top))
                       0)))
       (not (and (eq top (tree-document-saved-undo-top document))
                 (= count (tree-document-saved-top-edit-count document))
                 (= (doc:document-object-edit-epoch document)
                    (tree-document-saved-object-epoch document))))))))

;;; ---------------------------------------------------------------------------
;;; 读
;;; ---------------------------------------------------------------------------

(defun tree-document-load (path)
  "按 PATH 的后缀找格式并读成 tree document；没有格式时返回 NIL。

超过打开尺寸上限时发 DOCUMENT-TOO-LARGE（`*TREE-DOCUMENT-LOAD-FORCE*` 或 NIL 上限
可跳过）；界面据此转只读源码，而不是把整份页面解析进堆里。"
  (let ((format (document-format-for-path path)))
    (unless format
      (return-from tree-document-load nil))
    (ensure-document-open-size path :force *tree-document-load-force*)
    (let ((document (funcall (document-format-reader format) path)))
      (unless (typep document 'tree-document)
        (error "格式 ~a 的 reader 没有返回 tree document：~s"
               (document-format-name format) document))
      (setf (tree-document-format document) format)
      (setf (tree-document-path document) (pathname path))
      ;; EL1 第二道守卫：元素数/节点数/单段字符数病态时放弃可编辑。
      (ensure-document-element-budget document :path path)
      (tree-document-note-saved document)
      document)))

;;; ---------------------------------------------------------------------------
;;; 写
;;; ---------------------------------------------------------------------------

(defun tree-document-save (document &optional path)
  "把 DOCUMENT 原子地写回 PATH（缺省用它自己的路径），更新路径/格式/落盘快照。

格式由 PATH 的后缀决定；没有注册格式时拒绝写盘。写失败只删临时文件，旧文件不动。
权限位与符号链接的处理和缓冲区保存共用 CALL-WITH-ATOMIC-OUTPUT-FILE
（0600 的文档存完仍是 0600，链接指向的文件被更新而不是把链接替换掉）。"
  (let* ((path (or path (tree-document-path document)))
         (path (and path (pathname path)))
         (format (and path (document-format-for-path path))))
    (when (tree-document-read-only-p document)
      (error "~a 是只读文档，不能保存。" (or path (tree-document-path document))))
    (unless path
      (error "这个 tree document 没有保存路径。"))
    (unless format
      (error "~a 没有注册的文档格式，不能保存。" path))
    ;; L8：同一路径保存前先看盘上那份还是不是我们读进来的那份。外部改写
    ;; （AI 工具、另一个编辑器、git）不能静默丢掉：默认停在条件上，用户可
    ;; C-x C-r 重读，或显式选 :overwrite；另存到新路径不做这项比较。
    (when (and (not *tree-document-ignore-external-change*)
               (tree-document-path document)
               (equal (namestring path)
                      (namestring (tree-document-path document)))
               (tree-document-external-change-p document))
      (restart-case
          (error 'document-save-conflict
                 :path path
                 :saved-write-date (tree-document-saved-file-write-date document)
                 :disk-write-date (ignore-errors ; swallow-ok: conflict report only
                                    (file-write-date path)))
        (:overwrite ()
          :report "覆盖磁盘上的版本"
          nil)
        (:cancel ()
          :report "取消保存，保留磁盘版本（C-x C-r 可重读）"
          (return-from tree-document-save nil))))
    (call-with-atomic-output-file
     path
     (lambda (out)
       (funcall (document-format-writer format) document out)))
    (setf (tree-document-path document) path
          (tree-document-format document) format)
    (tree-document-note-saved document)
    path))

(defun tree-document-save-as (document path)
  "把 DOCUMENT 另存为 PATH（按 PATH 的后缀选格式），成功后才改它的路径。

写新文件成功之前，旧文件和当前路径都不动。"
  (tree-document-save document path))

;;; ---------------------------------------------------------------------------
;;; 后端无关的 document 操作（UD2）：tree 一侧的方法
;;; ---------------------------------------------------------------------------

(defmethod document-modified-p ((document tree-document))
  (tree-document-modified-p document))

(defmethod document-read-only ((document tree-document))
  (tree-document-read-only-p document))

(defmethod (setf document-read-only) (value (document tree-document))
  (setf (tree-document-read-only-p document) (and value t)))

(defmethod document-saveable-p ((document tree-document))
  ;; 有格式/路径是**保存时**才需要的条件；这里答的是「这类 document 有保存这件事」。
  ;; 具体文件能不能写由 TREE-DOCUMENT-SAVE 的门（格式、只读、路径）决定。
  t)

(defmethod document-save ((document tree-document) &optional path)
  (tree-document-save document path))

(defmethod document-format-label ((document tree-document))
  (let ((format (tree-document-format document)))
    (and format (document-format-name format))))
