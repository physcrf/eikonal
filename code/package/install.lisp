;;; 安装事务：依赖解析、暂存目录、原子移动、回滚。
;;;
;;; 安装不是「边下载边把文件写进去」：先把整笔事务解析成描述符列表，逐个复制到
;;; <package-directory>/.staging-*/ 下并校验，全部成功后才移入最终目录。中途任何一步
;;; 失败都删掉暂存和已经移入的新目录，并把内存里的已装表恢复到事务前。
;;;
;;; 依赖规则照 Emacs package.el 的实用子集：已安装且满足约束就不再装；否则从归档里
;;; 选满足约束的最高版本；内置主题（code/themes）视为随时可用；成环
;;; 直接报错，不猜顺序。
(cl:in-package #:eikonal.package)

(defparameter +package-copy-skip-directories+
  '(".git" "_eikonal-fasl" "dist")
  "安装复制时跳过的目录名：版本库、构建缓存、发布产物。")

(defun %refresh-archive-quietly (context)
  "刷新归档；失败留一行再继续。静默失败会让用户以为「已经是最新」。"
  (handler-case (package-refresh-contents)
    (error (condition)
      (format *error-output* "~&~a：刷新归档失败（继续用现有索引）：~a~%"
              context condition)
      nil)))

(defun %copy-skip-directory-p (directory)
  (member (string-downcase
           (car (last (pathname-directory
                       (uiop:ensure-directory-pathname directory)))))
          +package-copy-skip-directories+ :test #'string=))

(defun %copy-directory-tree (source target)
  "递归复制 SOURCE 到 TARGET（都是目录），跳过 .git/_eikonal-fasl/dist。"
  (ensure-directories-exist (merge-pathnames "dummy" target))
  (dolist (file (uiop:directory-files source))
    (uiop:copy-file file (merge-pathnames (file-namestring file) target)))
  (dolist (directory (uiop:subdirectories source))
    (unless (%copy-skip-directory-p directory)
      (%copy-directory-tree
       directory
       (merge-pathnames
        (uiop:ensure-directory-pathname
         (car (last (pathname-directory directory))))
        target)))))

(defun %safe-package-component (value what)
  "包名/版本要拼进安装目录：拒绝空串、路径分隔符、`..` 和隐藏目录前缀。"
  (let ((text (string value)))
    (when (or (zerop (length text))
              (find #\/ text)
              (find #\\ text)
              (search ".." text)
              (char= (char text 0) #\.))
      (error "包~a ~s 不合法（不能为空、含路径分隔符或 ..）" what text))
    text))

(defun %final-directory (descriptor)
  (merge-pathnames
   (format nil "~a-~a/"
           (%safe-package-component (package-desc-name descriptor) "名字")
           (%safe-package-component (package-desc-version descriptor) "版本"))
   (package-directory)))

(defun %installed-version-directory (name version)
  (merge-pathnames
   (format nil "~a-~a/"
           (%safe-package-component name "名字")
           (%safe-package-component version "版本"))
   (package-directory)))

(defun %descriptor-source (descriptor)
  (or (package-desc-directory descriptor)
      (error 'package-not-found-error :name (package-desc-name descriptor))))

(defun %verify-source (descriptor)
  (let ((directory (%descriptor-source descriptor)))
    (unless (uiop:directory-exists-p directory)
      (error 'package-not-found-error :name (package-desc-name descriptor)))
    (unless (find-package-manifest directory)
      (error 'package-not-found-error :name (package-desc-name descriptor)))
    descriptor))

;;; ---------------------------------------------------------------------------
;;; 依赖解析
;;; ---------------------------------------------------------------------------

(defun %constraints-satisfied-p (descriptor constraints)
  (and descriptor
       (every (lambda (constraint)
                (version-requirement-satisfied-p
                 (package-desc-version descriptor)
                 (package-requirement-version constraint)))
              constraints)))

(defun %constraint-label (constraints)
  (or (first constraints) nil))

(defun %candidate-descriptors (name constraints force-p)
  "NAME 在满足 CONSTRAINTS 时的候选，已安装的排在最前；FORCE-P 时不复用已安装版本。"
  (let* ((installed (gethash name *package-alist*))
         (archived (package-archive-contents name))
         (all (append (unless force-p (list installed)) archived))
         (valid (remove-if-not (lambda (descriptor)
                                 (%constraints-satisfied-p descriptor constraints))
                               all)))
    (remove-duplicates valid :test #'string=
                       :key #'package-desc-version)))

(defun %candidate-error (name constraints)
  (let ((installed (gethash name *package-alist*))
        (archived (package-archive-contents name)))
    (if (or installed archived)
        (let ((candidate (or installed (first archived))))
          (error 'package-version-error
                 :name name
                 :version (and candidate (package-desc-version candidate))
                 :requirement (%constraint-label constraints)))
        (error 'package-dependency-error
               :name name
               :requirement (%constraint-label constraints)
               :reason "归档里没有这个包"))))

(defun %topological-transaction (assignment)
  "把 ASSIGNMENT（名字→描述符）按依赖在前排序，并检查成环。"
  (let ((order '())
        (state (make-hash-table :test #'equalp)))
    (labels ((visit (name chain)
               (case (gethash name state)
                 (:done nil)
                 (:visiting
                  (error 'package-cycle-error
                         :chain (reverse (cons name chain))))
                 (otherwise
                  (setf (gethash name state) :visiting)
                  (let ((descriptor (gethash name assignment)))
                    (dolist (requirement (package-desc-requires descriptor))
                      (let ((dependency (package-requirement-name requirement)))
                        (when (gethash dependency assignment)
                          (visit dependency (cons name chain))))))
                  (setf (gethash name state) :done)
                  (push (gethash name assignment) order)))))
      (maphash (lambda (name descriptor)
                 (declare (ignore descriptor))
                 (visit name '()))
               assignment))
    (nreverse order)))

(defun %copy-hash-table (table)
  (let ((copy (make-hash-table :test (hash-table-test table))))
    (maphash (lambda (key value) (setf (gethash key copy) value)) table)
    copy))

(defun package-compute-transaction (packages &key force)
  "算出安装 PACKAGES 需要哪些描述符，依赖在前、显式请求的在后。

PACKAGES 是名字、描述符或它们的列表。已安装且满足约束的依赖不进入结果；内置包也不
进入（它们随树可用）。解析器会回溯换版本：同名包后来的约束把先前选中的版本排除时，
会尝试归档里的其他版本，而不是立刻报冲突。"
  (note-package-change :install)
  (package-initialize)
  (when (zerop (hash-table-count (package-archive-contents)))
    (%refresh-archive-quietly "解析依赖"))
  (let ((explicit (if (listp packages) packages (list packages)))
        (roots (make-hash-table :test #'equalp))
        (forced (make-hash-table :test #'equalp))
        (forced-descriptors (make-hash-table :test #'equalp)))
    (labels ((request-name (request)
               (if (typep request 'package-desc)
                   (package-desc-name request)
                   (string-downcase (string request))))
             (constraints-for (assignment)
               "从根请求 + 已选包重新算约束；回溯时不需要可变 trail。"
               (let ((constraints (make-hash-table :test #'equalp)))
                 (maphash (lambda (name requirements)
                            (setf (gethash name constraints)
                                  (copy-list requirements)))
                          roots)
                 (maphash
                  (lambda (name descriptor)
                    (declare (ignore name))
                    (dolist (requirement (package-desc-requires descriptor))
                      (let ((dependency (package-requirement-name requirement)))
                        (push requirement (gethash dependency constraints)))))
                  assignment)
                 constraints))
             (satisfied-p (assignment constraints)
               (loop for name being the hash-keys of constraints
                     for descriptor = (gethash name assignment)
                     always (or (null descriptor)
                                (%constraints-satisfied-p
                                 descriptor (gethash name constraints)))))
             (candidates (name constraints)
               (or (gethash name forced-descriptors)
                   (%candidate-descriptors
                    name (gethash name constraints)
                    (gethash name forced))))
             (solve (assignment)
               (let* ((constraints (constraints-for assignment))
                      (unassigned '()))
                 (maphash (lambda (name requirements)
                            (declare (ignore requirements))
                            (unless (gethash name assignment)
                              (push name unassigned)))
                          constraints)
                 (unless (satisfied-p assignment constraints)
                   (return-from solve nil))
                 (when (null unassigned)
                   (return-from solve assignment))
                 (let* ((name (reduce (lambda (a b)
                                        (if (<= (length (candidates a constraints))
                                                (length (candidates b constraints)))
                                            a b))
                                      unassigned))
                        (options (candidates name constraints)))
                   (unless options
                     (return-from solve nil))
                   (dolist (candidate options)
                     (let ((next (%copy-hash-table assignment)))
                       (setf (gethash name next) candidate)
                       (let ((result (solve next)))
                         (when result
                           (return-from solve result)))))
                   nil))))
      ;; 根请求：先立一个“任意版本”约束；FORCE / 描述符请求再固定候选。
      (dolist (request explicit)
        (let ((name (request-name request)))
          (unless (nth-value 1 (gethash name roots))
            (setf (gethash name roots) nil))
          (cond ((typep request 'package-desc)
                 (setf (gethash name forced-descriptors) (list request)))
                (force
                 (setf (gethash name forced) t)))))
      (let ((assignment (solve (make-hash-table :test #'equalp))))
        (unless assignment
          (let* ((constraints (constraints-for (make-hash-table :test #'equalp)))
                 (failed (loop for name being the hash-keys of constraints
                               when (null (candidates name constraints))
                                 return name)))
            (if failed
                (%candidate-error failed (gethash failed constraints))
                (error 'package-dependency-error
                       :name (request-name (first explicit))
                       :requirement nil
                       :reason "依赖冲突无法求解"))))
        (let ((order (%topological-transaction assignment)))
          (remove-if (lambda (descriptor)
                       (or (package-desc-installed-p descriptor)
                           (package-desc-builtin-p descriptor)))
                     order))))))
;;; ---------------------------------------------------------------------------
;;; 安装
;;; ---------------------------------------------------------------------------

(defun %stage-directory (stage-root descriptor)
  (merge-pathnames
   (format nil "~a-~a/" (package-desc-name descriptor)
           (package-desc-version descriptor))
   stage-root))

(defun %delete-directory-if-present (directory)
  (when (uiop:directory-exists-p directory)
    (uiop:delete-directory-tree directory :validate t)))

(defun %validate-staged (directory descriptor)
  (let ((staged (package-load-descriptor directory)))
    (unless staged
      (error "暂存目录没有清单：~a" directory))
    (unless (string= (package-desc-version staged)
                     (package-desc-version descriptor))
      (error "暂存目录版本不符：~a 期望 ~a，实际 ~a"
             directory
             (package-desc-version descriptor)
             (package-desc-version staged)))
    staged))

(defun %install-transaction (transaction explicit)
  "执行 TRANSACTION（依赖在前），EXPLICIT 是用户明确请求的描述符。

成功返回 EXPLICIT；失败时删掉暂存与已移入的新目录，并恢复已装表。"
  (let* ((stage-root (merge-pathnames
                      (format nil ".staging-~a-~a/"
                              (get-universal-time) (random 1000000))
                      (package-directory)))
         (moved '())
         (backups '())
         (old-alist *package-alist*)
         (old-selected *package-selected-packages*))
    (ensure-directories-exist (merge-pathnames "dummy" stage-root))
    (handler-case
        (progn
          ;; 1. 复制并校验所有包，失败时还没有碰最终目录。
          (dolist (descriptor transaction)
            (%verify-source descriptor)
            (let ((staged (%stage-directory stage-root descriptor)))
              (%copy-directory-tree (%descriptor-source descriptor) staged)
              (%validate-staged staged descriptor)))
          ;; 2. 把暂存移入最终目录。同版本已存在时先备份旧目录；升级时**事务里每个
          ;; 包**的旧版本目录也先挪到备份（不只显式请求的那个，依赖也可能升级），
          ;; 等新版本登记成功后再删，失败则原样恢复。
          (dolist (descriptor transaction)
            (let* ((previous (gethash (package-desc-name descriptor) old-alist))
                   (old-directory
                     (and previous
                          (not (string= (package-desc-version previous)
                                        (package-desc-version descriptor)))
                          (%installed-version-directory
                           (package-desc-name previous)
                           (package-desc-version previous)))))
              (when (and old-directory
                         (uiop:directory-exists-p old-directory))
                (let ((backup (merge-pathnames
                               (format nil ".previous-~a-~a/"
                                       (package-desc-name previous)
                                       (get-universal-time))
                               stage-root)))
                  (rename-file old-directory backup)
                  (push (cons old-directory backup) backups)))))
          (dolist (descriptor transaction)
            (let* ((staged (%stage-directory stage-root descriptor))
                   (final (%final-directory descriptor)))
              (when (uiop:directory-exists-p final)
                (let ((backup (merge-pathnames
                               (format nil ".replaced-~a-~a/"
                                       (package-desc-name descriptor)
                                       (get-universal-time))
                               stage-root)))
                  (rename-file final backup)
                  (push (cons final backup) backups)))
              (rename-file staged final)
              (push final moved)))
          ;; 3. 登记 ASDF 与扩展清单；这里失败也要回滚。
          (dolist (descriptor transaction)
            (%register-asdf-directory (%final-directory descriptor)))
          (package-initialize :force t)
          ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
          (ignore-errors
            (discover-packages :directories (list (package-directory))))
          ;; 删除会禁用同名扩展；重新安装同一个包时把它重新允许加载。主题包没有
          ;; 扩展，ENABLE-EXTENSION 报错就跳过。
          (dolist (descriptor transaction)
            ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
            (ignore-errors
              (enable-package (package-desc-name descriptor))))
          ;; 4. 成功后才删备份（旧版本目录也在里面）。
          (dolist (backup backups)
            ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
            (ignore-errors (%delete-directory-if-present (cdr backup))))
          ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
          (ignore-errors (%delete-directory-if-present stage-root))
          explicit)
      (error (condition)
        (dolist (final moved)
          ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
          (ignore-errors (%delete-directory-if-present final)))
        ;; 备份在 STAGE-ROOT 下；恢复失败时绝不能把 stage-root 连同备份一起删掉。
        (let ((restored-p t))
          (dolist (backup backups)
            (when (uiop:directory-exists-p (cdr backup))
              (handler-case (rename-file (cdr backup) (car backup))
                (error (failure)
                  (setf restored-p nil)
                  (warn "恢复包备份 ~a 失败：~a" (car backup) failure)))))
          (when restored-p
            ; swallow-ok: 安装事务的可选 discovery/enable 与 unwind 清理；成功/失败和回滚由外面决定
            (ignore-errors (%delete-directory-if-present stage-root))))
        (setf *package-alist* old-alist
              *package-selected-packages* old-selected)
        (error 'package-install-error
               :name (if explicit (package-desc-name explicit) "unknown")
               :cause condition)))))

(defun %refresh-package-lock ()
  "安装/升级/删除后把锁文件更新到当前已安装表。

锁文件只是快照，写失败不回滚已经成功的目录事务，只 warn。"
  (handler-case
      (package-write-lock)
    (error (condition)
      (warn "更新包锁文件失败：~a" condition))))

(defun %install-descriptor (descriptor &key force select)
  (let* ((explicit descriptor)
         (transaction (package-compute-transaction (list descriptor)
                                                   :force force)))
    (%install-transaction transaction explicit)
    (when select
      (package-select (package-desc-name explicit)))
    (package-initialize :force t)
    (%refresh-package-lock)
    ;; 重新扫描之后 *PACKAGE-ALIST* 里才是「已装」描述符（:INSTALLED-P T、
    ;; :DIRECTORY 指向 packages/）；EXPLICIT 仍是归档侧那份，返回它会让调用方
    ;; 以为没装上（Q1-B7 卡点 5：package-install 的返回值与 package-installed-p
    ;; 互相矛盾）。
    (or (gethash (package-desc-name explicit) *package-alist*)
        explicit)))

(defun package-install (package &key force)
  "安装 PACKAGE（名字或描述符），返回描述符。

已经安装且 FORCE 为 NIL 时直接返回已装那份（升级用 PACKAGE-UPGRADE）。依赖会先装；
用户明确请求的包进入 selected 列表。"
  (package-initialize)
  (when (zerop (hash-table-count (package-archive-contents)))
    (%refresh-archive-quietly "解析依赖"))
  (let* ((name (if (typep package 'package-desc)
                   (package-desc-name package)
                   (string-downcase (string package))))
         (installed (gethash name *package-alist*)))
    (if (and installed (not force))
        (progn
          (package-select name)
          installed)
        (let ((descriptor (if (typep package 'package-desc)
                              package
                              (package-available-package name))))
          (unless descriptor
            (error 'package-not-found-error :name name))
          ;; 内置包随树可用，不复制到用户目录；安装它就是确认可用。
          (if (package-desc-builtin-p descriptor)
              descriptor
              (%install-descriptor descriptor :force force :select t))))))

(defun package-reinstall (name)
  "重装 NAME 的**当前安装版本**（先从归档找同版本）。"
  (package-initialize)
  (let* ((installed (gethash (string-downcase (string name)) *package-alist*)))
    (unless installed
      (error 'package-not-found-error :name name))
    (%refresh-archive-quietly "重装")
    (let ((descriptor (package-available-package
                       (package-desc-name installed)
                       (package-desc-version installed))))
      (unless descriptor
        (error 'package-not-found-error :name name))
      (%install-descriptor descriptor :force t :select nil))))

(defun package-upgrade (name)
  "把 NAME 升级到归档里的最高版本；已经最新返回 NIL。"
  (package-initialize)
  (%refresh-archive-quietly "升级")
  (let* ((name (string-downcase (string name)))
         (installed (gethash name *package-alist*))
         (available (package-available-package name)))
    (unless installed
      (error 'package-not-found-error :name name))
    (unless available
      (error 'package-not-found-error :name name))
    (if (version< (package-desc-version installed)
                  (package-desc-version available))
        (%install-descriptor available :force t :select nil)
        nil)))

;;; ---------------------------------------------------------------------------
;;; 删除
;;; ---------------------------------------------------------------------------

(defun package-delete (name &key force)
  "删除已安装包 NAME，返回 NAME。

有其它已安装包依赖它时拒绝，除非 FORCE。ASDF 没有 unload：代码仍在镜像里，能撤的是
扩展注册与安装目录（和 EIKONAL.PACKAGE.RUNTIME:UNLOAD-PLUGIN 的边界一致）。"
  (note-package-change :delete)
  (package-initialize)
  (let* ((name (string-downcase (string name)))
         (descriptor (gethash name *package-alist*)))
    (unless descriptor
      (error 'package-not-found-error :name name))
    (let ((dependents
            (loop for other being the hash-values of *package-alist*
                  when (and (not (string= (package-desc-name other) name))
                            (find name (package-desc-requires other)
                                  :key #'package-requirement-name
                                  :test #'equal))
                    collect (package-desc-name other))))
      (when (and dependents (not force))
        (error 'package-delete-error :name name :dependents dependents)))
    ;; 删目录前先卸载；失败留一行，但不再阻止删除（否则用户没有任何出路）。
    (handler-case (unload-package name)
      (error (condition)
        (format *error-output* "~&删除包 ~a 前卸载失败（继续删目录）：~a~%"
                name condition)))
    (let ((directory (package-desc-directory descriptor)))
      (when (and directory (uiop:directory-exists-p directory))
        (uiop:delete-directory-tree directory :validate t)))
    (remhash name *package-alist*)
    (package-deselect name)
    (package-initialize :force t)
    (%refresh-package-lock)
    name))
