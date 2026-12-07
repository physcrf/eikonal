;;; 主题对象与 Emacs 风格的 deftheme / custom-theme-set-faces / 启用停用。
;;;
;;; 一个主题（THEME）是**一组 face 设置加一组变量设置**，不是一份完整配色表。启用时
;;; 把它叠在默认 face 与其它已启用主题之上；停用时只摘掉这一层，后面的主题与默认值
;;; 自动回落。这和 Emacs 的 custom theme 一样：主题可以有多个，最后启用的优先。
;;;
;;;   (deftheme my-dark "..." :kind :color)
;;;   (custom-theme-set-faces 'my-dark
;;;     '(default ((t (:foreground "#ddd" :background "#111")))))
;;;   (custom-theme-set-variables 'my-dark '(*some-variable* 42))
;;;   (provide-theme 'my-dark)
(cl:in-package #:eikonal.theme)

(defvar *custom-enabled-themes* '()
  "已启用主题对象，按启用顺序；后面的覆盖前面的。")

(defvar *themes* (make-hash-table :test #'equalp)
  "主题名（小写字符串）→ THEME。")

(defvar *theme-variable-baseline* (make-hash-table :test #'eq)
  "主题第一次改某个变量之前的值：(BOUND-P . VALUE)。停用/换主题时据此恢复。")

;; LOADER.LISP 比这个文件后加载：LOAD-THEME 需要按名字找文件。
(declaim (ftype (function (t) t) theme-file))
(declaim (ftype (function () t) theme-load-path))

(defstruct (theme (:constructor %make-theme
                              (&key name documentation kind source source-write-date)))
  "一个可加载的主题。FACE-SETTINGS 是 face 名 → 规格；VARIABLE-SETTINGS 是 alist。"
  (name "" :read-only t :type string)
  (documentation nil)
  (kind nil)
  (source nil)
  ;; 源文件的写盘时刻：LOAD-THEME 用它判断「文件改过没有」，改过才重读。
  (source-write-date nil)
  (face-settings (make-hash-table :test #'equalp))
  (variable-settings '())
  ;; TM1.2：主题也可以贡献外观设置（关键字 -> spec）；合并后交给 hook。
  (setting-settings '()))

(define-condition theme-error (error)
  ((name :initarg :name :reader theme-error-name))
  (:report (lambda (condition stream)
             (format stream "主题 ~a 有问题。" (theme-error-name condition)))))

(define-condition theme-not-found-error (theme-error)
  ()
  (:report (lambda (condition stream)
             (format stream "找不到主题 ~a；检查 ~a。"
                     (theme-error-name condition)
                     (theme-load-path)))))

(define-condition theme-load-error (theme-error)
  ((path :initarg :path :reader theme-load-error-path)
   (cause :initarg :cause :reader theme-load-error-cause))
  (:report (lambda (condition stream)
             (format stream "加载主题文件 ~a 失败：~a"
                     (theme-load-error-path condition)
                     (theme-load-error-cause condition)))))

(defun theme-key (name)
  (string-downcase (string name)))

(defun find-theme (name)
  "按名字找已加载的主题对象；没有就 NIL。"
  (gethash (theme-key name) *themes*))

(defun all-themes ()
  "所有已加载的主题，按名字排序。"
  (sort (loop for theme being the hash-values of *themes* collect theme)
        #'string-lessp :key #'theme-name))

(defun ensure-theme (name)
  (or (find-theme name)
      (error 'theme-not-found-error :name name)))

(defun theme-enabled-p (name)
  "NAME 这个主题现在启用了吗。"
  (let ((theme (find-theme name)))
    (and theme (member theme *custom-enabled-themes* :test #'eq) t)))

(defun custom-enabled-themes ()
  "已启用主题的名字（字符串），按启用顺序。"
  (mapcar #'theme-name *custom-enabled-themes*))

(defun register-theme (name documentation &key kind source)
  "登记或重定义一个主题，返回它。

重定义已经启用的主题时保留它的启用位置并立即重算 face/变量，于是热重载主题文件能
看到变化。"
  (let* ((key (theme-key name))
         (old (gethash key *themes*))
         (theme (%make-theme :name key
                             :source-write-date
                             (and source
                                  (handler-case (file-write-date source) (error () nil)))
                             :documentation documentation
                             :kind kind
                             :source source)))
    (setf (gethash key *themes*) theme)
    (when (and old (member old *custom-enabled-themes* :test #'eq))
      (setf *custom-enabled-themes*
            (substitute theme old *custom-enabled-themes* :test #'eq))
      (apply-theme-variables)
      (note-theme-change))
    theme))

(defmacro deftheme (name documentation &rest properties)
  "定义一个主题 NAME。PROPERTIES 里目前只认识 :KIND，其余忽略。"
  (let ((kind (getf properties :kind)))
    `(register-theme ',name ,documentation
                     :kind ,kind
                     :source (or *compile-file-truename* *load-truename*))))

(defvar *provided-themes* (make-hash-table :test #'equal)
  "已经跑完 PROVIDE-THEME 的主题键；LOAD-THEME 据此区分「登记过」与「加载完整」。")

(defun theme-provided-p (name)
  (gethash (theme-key name) *provided-themes*))

(defun provide-theme (name)
  "标记主题文件已经提供 NAME；返回主题对象。"
  (let ((theme (ensure-theme name)))
    (setf (gethash (theme-key name) *provided-themes*) t)
    theme))

(defun custom-theme-set-faces (theme &rest specs)
  "给 THEME 设置 face。每项是 (FACE 规格)，规格的写法和 DEFFACE 一样。"
  (let ((theme (ensure-theme theme)))
    (dolist (spec specs)
      (destructuring-bind (name face-spec) spec
        ;; 主题可以给尚未加载的插件 face 设值：先登记一个空默认规格，等插件自己
        ;; DEFFACE 时再补默认值（主题设置仍然优先）。这样主题包不依赖插件加载顺序。
        (unless (find-face name)
          (register-face name '() "由主题隐式定义的 face。" (theme-source theme)))
        (setf (gethash (face-key name) (theme-face-settings theme))
              (normalize-face-spec face-spec))))
    (when (member theme *custom-enabled-themes* :test #'eq)
      (note-theme-change))
    theme))

(defvar *theme-setting-hook* nil
  "函数 (LAMBDA (PLIST))；启用/停用主题后收到合并后的设置。NIL 时主题设置不生效。")

(defun apply-theme-settings ()
  "把已启用主题的 setting-settings 按启用顺序合并成 plist，交给 HOOK。"
  (let ((plist '()))
    (dolist (theme *custom-enabled-themes*)
      (dolist (cell (theme-setting-settings theme))
        (setf (getf plist (car cell)) (cdr cell))))
    (when *theme-setting-hook*
      (funcall *theme-setting-hook* plist))
    plist))

(defun custom-theme-set-settings (theme &rest specs)
  "给 THEME 设置外观设置。每项是 (KEYWORD SPEC)；主题启用时走 hook 生效。"
  (let ((theme (ensure-theme theme)))
    (dolist (spec specs)
      (destructuring-bind (name value) spec
        (unless (keywordp name)
          (error "主题设置名必须是关键字：~s" name))
        (let ((cell (assoc name (theme-setting-settings theme))))
          (if cell
              (setf (cdr cell) value)
              (setf (theme-setting-settings theme)
                    (nconc (theme-setting-settings theme)
                           (list (cons name value))))))))
    (when (member theme *custom-enabled-themes* :test #'eq)
      (apply-theme-settings)
      (note-theme-change))
    theme))

(defun custom-theme-set-variables (theme &rest specs)
  "给 THEME 设置变量。每项是 (SYMBOL VALUE) 或 (SYMBOL VALUE NOW)。

NOW 只在主题已经启用时立即生效；否则等 ENABLE-THEME。"
  (let ((theme (ensure-theme theme)))
    (dolist (spec specs)
      (destructuring-bind (symbol value &optional now) spec
        (let ((cell (assoc symbol (theme-variable-settings theme))))
          (if cell
              (setf (cdr cell) value)
              (setf (theme-variable-settings theme)
                    (nconc (theme-variable-settings theme)
                           (list (cons symbol value))))))
        (when (and now (member theme *custom-enabled-themes* :test #'eq))
          (setf (symbol-value symbol) value))))
    (when (member theme *custom-enabled-themes* :test #'eq)
      (apply-theme-variables)
      (note-theme-change))
    theme))

(defun theme-variable-value (symbol &optional default)
  "SYMBOL 在已启用主题里的有效值；没有主题设置过就退回它的全局值 / DEFAULT。"
  (dolist (theme (reverse *custom-enabled-themes*))
    (let ((cell (assoc symbol (theme-variable-settings theme))))
      (when cell
        (return-from theme-variable-value (cdr cell)))))
  (if (boundp symbol) (symbol-value symbol) default))

;;; ---------------------------------------------------------------------------
;;; 变量叠加
;;; ---------------------------------------------------------------------------

(defun %remember-variable-baseline (symbol)
  (unless (nth-value 1 (gethash symbol *theme-variable-baseline*))
    (setf (gethash symbol *theme-variable-baseline*)
          (if (boundp symbol)
              (cons t (symbol-value symbol))
              (cons nil nil)))))

(defun apply-theme-variables ()
  "按当前已启用主题重算所有主题变量。

先把每个被主题碰过的变量恢复到**第一次启用主题之前**的值，再按启用顺序叠上各主题的
设置。于是停用一个主题、换一个主题都不会留下上一层的残值。"
  (when (null *custom-enabled-themes*)
    (maphash (lambda (symbol state)
               (if (car state)
                   (setf (symbol-value symbol) (cdr state))
                   (when (boundp symbol) (makunbound symbol))))
             *theme-variable-baseline*)
    (clrhash *theme-variable-baseline*)
    (return-from apply-theme-variables nil))
  (dolist (theme *custom-enabled-themes*)
    (dolist (cell (theme-variable-settings theme))
      (%remember-variable-baseline (car cell))))
  (maphash (lambda (symbol state)
             (if (car state)
                 (setf (symbol-value symbol) (cdr state))
                 (when (boundp symbol) (makunbound symbol))))
           *theme-variable-baseline*)
  (dolist (theme *custom-enabled-themes*)
    (dolist (cell (theme-variable-settings theme))
      (setf (symbol-value (car cell)) (cdr cell))))
  nil)

;;; ---------------------------------------------------------------------------
;;; 启用 / 停用 / 加载
;;; ---------------------------------------------------------------------------

(defun enable-theme (theme)
  "启用 THEME（对象、名字或符号），返回它。

已经启用的主题会被移到末尾，也就是重新获得最高优先级。"
  (let ((theme (if (typep theme 'theme) theme (find-theme theme))))
    (unless theme
      (error 'theme-not-found-error :name theme))
    (setf *custom-enabled-themes*
          (append (remove theme *custom-enabled-themes* :test #'eq)
                  (list theme)))
    (apply-theme-variables)
    (apply-theme-settings)
    (note-theme-change)
    theme))

(defun disable-theme (theme)
  "停用 THEME；返回 T 表示确实停用了。"
  (let* ((theme (if (typep theme 'theme) theme (find-theme theme)))
         (present (and theme (member theme *custom-enabled-themes* :test #'eq))))
    (when present
      (setf *custom-enabled-themes*
            (remove theme *custom-enabled-themes* :test #'eq))
      (apply-theme-variables)
      (apply-theme-settings)
      (note-theme-change))
    (not (null present))))

(defun load-theme (name &key noerror nosave)
  "按名字加载并启用主题 NAME。

先找已经定义的主题；没有就按 THEME-LOAD-PATH 找 `<name>-theme.lisp` 并 LOAD。NOERROR
为真时找不到就返回 NIL；NOSAVE 照 Emacs 的形状保留（这里不做持久化，启用列表由初始化
文件决定）。"
  (declare (ignore nosave))
  (let* ((theme (find-theme name))
         (path (theme-file name))
         (stale (or (null theme)
                    (not (theme-provided-p name))
                    ;; 文件比上次读的时候新：重读，改完主题文件再 M-x load-theme
                    ;; 能看到新配色（2026-11-16 全量审查）。
                    (and path
                         (theme-source-write-date theme)
                         (handler-case
                             (> (file-write-date path)
                                (theme-source-write-date theme))
                           (error () nil))))))
    (when (and stale path)
      (handler-case
          (load path :if-does-not-exist :error)
        (error (cause)
          (if noerror
              (return-from load-theme nil)
              (error 'theme-load-error
                     :name name :path path :cause cause))))
      (setf theme (find-theme name)))
    (unless theme
      (if (or noerror (null path))
          (return-from load-theme nil)
          (error 'theme-not-found-error :name name)))
    (enable-theme theme)))

;;; ---------------------------------------------------------------------------
;;; 主题变化钩子
;;; ---------------------------------------------------------------------------

(defvar *theme-change-hook* '()
  "主题启用/停用/热重载后调用的函数。界面层在这里重排布局、重画窗格。")

(defun add-theme-change-hook (function)
  (pushnew function *theme-change-hook* :test #'eq)
  function)

(defun remove-theme-change-hook (function)
  (setf *theme-change-hook* (remove function *theme-change-hook* :test #'eq))
  function)

(defun note-theme-change ()
  "通知所有主题变化钩子；单个钩子报错不打断其它钩子。

界面在重画时也会改派生状态，所以这里必须容错：一个窗格坏了不能挡住主题切换。"
  (dolist (hook *theme-change-hook*)
    (handler-case
        (funcall hook)
      (error (condition)
        (warn "主题变化钩子 ~a 出错：~a" hook condition))))
  nil)
