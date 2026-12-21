;;; eikon style：数据 + 注册表 + 契约 + 页头字段登记。
;;;
;;; style 只决定「这些层级叫什么、怎么编号、怎么排版、怎么导出」，不拥有存储格式，
;;; 也不改页面 codec（BK1 §2.1）。核心注册一个最小 `plain` 回退；`generic` 由
;;; `eikonal.eikon.generic` 系统登记，`book` 以后同理。
;;;
;;; 页头字段是文档的，不是 style 的：已知字段按注册表读入，未知 `eikonal-*` 字段
;;; 原样保留并写回（P1 出口：字段 round-trip；未知 style 只读且不改头）。
(cl:in-package #:eikonal.eikon)

(defparameter +eikon-style-contract+ 1
  "核心支持的 style 契约版本。以后加字段/语义时升这里，并给旧契约留兼容分支。")

;;; ---------------------------------------------------------------------------
;;; 页头字段登记表
;;; ---------------------------------------------------------------------------

(defvar *eikon-header-fields* (make-hash-table :test #'equal)
  "小写字段名 -> 说明。登记只用于文档/自省与「已知字段」判断；值仍是字符串，
读入/写回都不改字节。")

(defun register-eikon-header-field (name &key documentation)
  "登记一个已知页头字段 NAME（如 \"eikonal-title\"）；返回 NAME。"
  (let ((name (string-downcase (string name))))
    (setf (gethash name *eikon-header-fields*) (or documentation ""))
    name))

(defun eikon-header-field-known-p (name)
  "NAME 是否登记过（核心内置 + style 系统登记）。"
  (not (null (gethash (string-downcase (string name)) *eikon-header-fields*))))

(defun list-eikon-header-fields ()
  "已登记的页头字段名（排序）。"
  (sort (loop for name being the hash-keys of *eikon-header-fields*
              collect name)
        #'string<))

(dolist (spec '(("eikonal-version" . "页面格式版本")
                ("eikonal-requires" . "页面需要的 provider 系统")
                ("eikonal-use" . "页面包的受控 import")
                ("eikonal-read-only" . "页面级只读")
                ("eikonal-style" . "style 名（BK1）")
                ("eikonal-style-version" . "页面期望的 style 包版本（BK1）")
                ("eikonal-title" . "标题页/书信息：标题")
                ("eikonal-subtitle" . "标题页/书信息：副标题")
                ("eikonal-author" . "标题页/书信息：作者")
                ("eikonal-date" . "标题页/书信息：日期")
                ("eikonal-edition" . "标题页/书信息：版次")))
  (register-eikon-header-field (car spec) :documentation (cdr spec)))

;;; ---------------------------------------------------------------------------
;;; style 数据
;;; ---------------------------------------------------------------------------

(defstruct (eikon-style (:constructor %make-eikon-style))
  "一个 style 的规格。字段含义见 documentation/eikon-mode.md 的 style 一节。"
  (name "" :read-only t)
  (system nil :read-only t)
  (contract 1 :read-only t)
  (extends nil :read-only t)
  (levels nil :read-only t)
  (roles nil :read-only t)
  (numbering nil :read-only t)
  ;; DE2.3: style-provided display slot functions (slot-name . source-form).
  (display-slots nil :read-only t)
  ;; XR1 X3：图/表/代码/公式引用的格式与作用域。
  (cross-references nil :read-only t)
  ;; XR1 X4：文献引用的风格（author-year/numeric）与排序。
  (citation nil :read-only t)
  (toc nil :read-only t)
  (title-page nil :read-only t)
  (includes nil :read-only t)
  (page nil :read-only t)
  (exports nil :read-only t)
  (commands nil :read-only t)
  (capabilities nil :read-only t)
  (hooks nil :read-only t))

(defvar *eikon-styles* (make-hash-table :test #'equal)
  "小写 style 名 -> EIKON-STYLE。")

(defun %style-key (name)
  (string-downcase (if (symbolp name) (symbol-name name) (string name))))

(defun find-eikon-style (name)
  "按名字找 style（字符串/符号/大小写不敏感）；没有 NIL。"
  (and name (gethash (%style-key name) *eikon-styles*)))

(defun list-eikon-styles ()
  "已登记 style 名（小写，排序）。"
  (sort (loop for key being the hash-keys of *eikon-styles* collect key)
        #'string<))

(defun %inherit (own parent)
  "OWN 没有时取 PARENT 的字段；PARENT 为 NIL 时原样。"
  (or own parent))

(defun %merge-display-slots (own parent)
  "Own style slot entries override/inherit from PARENT; own comes first."
  (cond
    ((null own) parent)
    ((null parent) own)
    (t (append own parent))))

(defun define-eikon-style (name &key (contract +eikon-style-contract+)
                                      system extends levels roles numbering
                                      display-slots
                                      cross-references citation
                                      toc title-page includes page exports
                                      commands capabilities hooks)
  "登记一个 style；返回 EIKON-STYLE。

只登记数据，不加载/执行页面代码。EXTENDS 必须是已登记的 style；未给的字段从父
style 继承（显式 NIL 表示继承，用不到「清空父字段」的场景）。契约版本必须是核心
支持的整数。重复登记覆盖同名 style（系统重载用得上）。"
  (let* ((key (%style-key name))
         (parent (and extends (find-eikon-style extends))))
    (when (and extends (null parent))
      (error "style ~a 要继承 ~a，但后者没有登记。" name extends))
    (unless (eql contract +eikon-style-contract+)
      (error "style ~a 的契约版本 ~s 不受支持（核心支持 ~d）。"
             name contract +eikon-style-contract+))
    (let ((style (%make-eikon-style
                  :name key
                  :system (or system (package-name *package*))
                  :contract contract
                  :extends (and extends (if (symbolp extends)
                                            (string-downcase (symbol-name extends))
                                            (string-downcase extends)))
                  :levels (%inherit levels (and parent (eikon-style-levels parent)))
                  :roles (%inherit roles (and parent (eikon-style-roles parent)))
                  :numbering (%inherit numbering
                                       (and parent (eikon-style-numbering parent)))
                  :display-slots (%merge-display-slots
                                  display-slots
                                  (and parent (eikon-style-display-slots parent)))
                  :cross-references (%inherit cross-references
                                        (and parent (eikon-style-cross-references parent)))
                  :citation (%inherit citation
                                      (and parent (eikon-style-citation parent)))
                  :toc (%inherit toc (and parent (eikon-style-toc parent)))
                  :title-page (%inherit title-page
                                        (and parent (eikon-style-title-page parent)))
                  :includes (%inherit includes
                                      (and parent (eikon-style-includes parent)))
                  :page (%inherit page (and parent (eikon-style-page parent)))
                  :exports (%inherit exports (and parent (eikon-style-exports parent)))
                  :commands (%inherit commands
                                      (and parent (eikon-style-commands parent)))
                  :capabilities (%inherit capabilities
                                          (and parent (eikon-style-capabilities parent)))
                  :hooks (%inherit hooks (and parent (eikon-style-hooks parent))))))
      (setf (gethash key *eikon-styles*) style)
      style)))

(defun unregister-eikon-style (name)
  "摘掉 NAME；返回真当原来登记过。"
  (let ((key (%style-key name)))
    (prog1 (not (null (gethash key *eikon-styles*)))
      (remhash key *eikon-styles*))))

;;; ---------------------------------------------------------------------------
;;; 契约自检
;;; ---------------------------------------------------------------------------

(defun %format-directive-count (format)
  "FORMAT 里整数指令 ~d/~D 的个数（只数 ~d，忽略其他指令的参数）。"
  (loop with count = 0
        with index = 0
        while (< index (length format))
        do (cond
             ((char= (char format index) #\~)
              (incf index)
              (when (< index (length format))
                (when (member (char format index) '(#\d #\D) :test #'char=)
                  (incf count))
                (incf index)))
             (t (incf index)))
        finally (return count)))

(defun check-style-conformance (style)
  "检查 STYLE（对象或名字）是否符合契约 v1；返回问题字符串表（空表=通过）。

只查数据形态：名字/系统/契约、层级 1–6、编号格式的整数指令数、TOC 深度、
include 允许的层级、导出映射。第三方 style 可以在自己的测试里直接调它。"
  (let* ((style (etypecase style
                  (eikon-style style)
                  ((or string symbol) (find-eikon-style style))))
         (issues '()))
    (unless style
      (return-from check-style-conformance '("style 没有登记")))
    (let ((name (eikon-style-name style)))
      (unless (and (stringp name) (plusp (length name)))
        (push "style 名必须是非空字符串" issues)))
    (unless (eikon-style-system style)
      (push "style 没有 :system" issues))
    (unless (eql (eikon-style-contract style) +eikon-style-contract+)
      (push (format nil "契约版本 ~s 不受支持（支持 ~d）"
                    (eikon-style-contract style) +eikon-style-contract+)
            issues))
    ;; 层级：1–6、不重复、每级有 :name/:label/:toc。
    (let ((seen '()))
      (dolist (entry (eikon-style-levels style))
        (destructuring-bind (level &key name label toc) entry
          (cond
            ((not (and (integerp level) (<= 1 level 6)))
             (push (format nil "层级 ~s 不在 1–6" level) issues))
            ((member level seen :test #'=)
             (push (format nil "层级 ~d 重复" level) issues))
            ((not (and (stringp name) (plusp (length name))))
             (push (format nil "层级 ~d 缺 :name" level) issues))
            ((not (and (stringp label) (plusp (length label))))
             (push (format nil "层级 ~d 缺 :label" level) issues))
            ((not (or (null toc) (eq toc t)))
             (push (format nil "层级 ~d 的 :toc 不是布尔" level) issues)))
          (push level seen))))
    ;; 编号：每级一个格式串，整数指令数 = 层级深度。
    (dolist (entry (eikon-style-numbering style))
      (destructuring-bind (level format) entry
        (cond
          ((not (stringp format))
           (push (format nil "编号 ~s 的格式不是字符串" level) issues))
          ((/= (%format-directive-count format) level)
           (push (format nil "编号 ~s 的格式 ~s 有 ~d 个整数指令，层级是 ~s"
                         level format (%format-directive-count format) level)
                 issues)))))
    ;; XR1 X4：文献风格。
    (let ((citation (eikon-style-citation style)))
      (when citation
        (unless (member (getf citation :style) '(:author-year :numeric) :test #'eq)
          (push (format nil "citation :style ~s 不是 :author-year/:numeric"
                        (getf citation :style))
                issues))
        (unless (member (getf citation :sort) '(:alphabetical :cited) :test #'eq)
          (push (format nil "citation :sort ~s 不是 :alphabetical/:cited"
                        (getf citation :sort))
                issues))
        (let ((format (getf citation :format)))
          (when (and (eq (getf citation :style) :numeric)
                     (not (and (stringp format)
                               (= 1 (%format-directive-count format)))))
            (push (format nil "numeric citation :format ~s 要有 1 个整数指令" format)
                  issues)))))
    ;; XR1 X3/X4：图/表/代码/式引用格式的指令数 = 作用域深度。
    (dolist (entry (eikon-style-cross-references style))
      (destructuring-bind (kind &rest plist) entry
        (let* ((format (getf plist :format))
               (scope (getf plist :scope))
               (depth (if (eq scope :chapter) 2 1)))
          (unless (member scope '(:document :chapter) :test #'eq)
            (push (format nil "cross-reference ~s 的 :scope ~s 不是 :document/:chapter"
                          kind scope)
                  issues))
          (unless (and (stringp format)
                       (= depth (%format-directive-count format)))
            (push (format nil "cross-reference ~s 的格式 ~s 要有 ~d 个整数指令"
                          kind format depth)
                  issues)))))
    ;; 页面排版属性：段首缩进是英文字符数（实测 N 个 n 的宽度），默认不写（不缩进）。
    (let ((indent (getf (eikon-style-page style) :paragraph-first-indent)))
      (unless (or (null indent)
                  (and (realp indent) (>= indent 0)))
        (push (format nil "page :paragraph-first-indent ~s 不是非负数" indent)
              issues)))

    ;; TOC 深度：0–6。
    (let ((depth (getf (eikon-style-toc style) :depth)))
      (unless (and (integerp depth) (<= 0 depth 6))
        (push (format nil "TOC :depth ~s 不在 0–6" depth) issues)))
    ;; includes：只允许已声明层级。
    (let ((levels (mapcar #'first (eikon-style-levels style)))
          (allowed (getf (eikon-style-includes style) :levels)))
      (dolist (level allowed)
        (unless (member level levels :test #'=)
          (push (format nil "include 允许层级 ~s 没有声明" level) issues))))
    ;; exports：每一项是 (backend . plist)。
    (dolist (entry (eikon-style-exports style))
      (unless (and (consp entry) (keywordp (first entry)))
        (push (format nil "导出映射 ~s 不是 (backend . plist)" entry) issues)))
    (nreverse issues)))

;;; 内核的最小回退：没有 generic 系统时也能打开/编辑旧页（不写进页头）。
(define-eikon-style "plain"
  :contract +eikon-style-contract+
  :system "eikonal.eikon"
  :levels nil
  :numbering nil
  :cross-references nil
  :citation nil
  :toc '(:depth 0)
  :exports '((:latex :class "article")))
