;;; 审计：钩子、major/minor 模式、文件类型 auto-mode、扩展清单。
;;;   sbcl --non-interactive --load check-runtime-registry.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 钩子：深度、去重、局部层
;;; ---------------------------------------------------------------------------

(eikonal.base:define-hook audit-hook)
(let ((order '()))
  (flet ((entry (tag) (lambda () (push tag order))))
    (eikonal.base:add-hook 'audit-hook (entry :late) :depth 10)
    (eikonal.base:add-hook 'audit-hook (entry :early) :depth -10)
    (let ((middle (entry :mid)))
      (eikonal.base:add-hook 'audit-hook middle)
      (eikonal.base:add-hook 'audit-hook middle)) ; 同一个函数只留一份
    (eikonal.base:run-hook 'audit-hook)
    (check "钩子按深度从小到大跑，重复挂只留一份"
           (equal (reverse order) '(:early :mid :late))
           (reverse order))
    (check "钩子对象能按名字找回来"
           (eq (eikonal.base:find-hook 'audit-hook) audit-hook))
    (check "字符串钩子名从别的包也找得到"
           (eq (eikonal.base:find-hook "audit-hook") audit-hook))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (hook (eikonal.base:find-hook 'audit-hook))
       (calls '()))
  (eikonal.base:add-hook 'audit-hook (lambda () (push :global calls)))
  (eikonal.base:add-hook 'audit-hook (lambda () (push :local calls)) :buffer buffer)
  (eikonal.base:run-hook-for-buffer 'audit-hook buffer)
  (check "局部钩子先跑，T 让全局也跑"
         (equal (reverse calls) '(:local :global))
         (reverse calls))
  (setf calls '())
  (setf (gethash buffer (eikonal.base::hook-local hook))
        (remove t (gethash buffer (eikonal.base::hook-local hook))))
  (eikonal.base:run-hook-for-buffer 'audit-hook buffer)
  (check "去掉 T 后只跑局部"
         (equal calls '(:local))
         calls))

;;; ---------------------------------------------------------------------------
;;; 2. major / minor 模式注册表
;;; ---------------------------------------------------------------------------

(eikonal.base:define-mode audit-major-mode
    (:description "Audit major"
     :variables ((audit-indent 4) (audit-name "major"))
     :command-table 'eikonal.editor.fundamental-view:fundamental-table
     :hook audit-major-hook)
  nil)

(eikonal.base:define-mode audit-child-mode
    (:description "Audit child"
     :parent audit-major-mode
     :variables ((audit-name "child")))
  nil)

(eikonal.base:define-minor-mode audit-minor-mode
    (:description "Audit minor"
     :variables ((audit-minor-flag t))
     :enable-hook audit-minor-on-hook
     :disable-hook audit-minor-off-hook)
  nil)

(eikonal.base:define-global-minor-mode audit-global-minor
    (:description "Audit global minor")
  nil)

(check "major 模式按名字找得到"
       (eq (eikonal.base:find-mode "audit-major-mode") audit-major-mode))
(check "子模式沿父链继承变量"
       (multiple-value-bind (value found)
           (eikonal.base:mode-variable audit-child-mode 'audit-indent)
         (and found (= value 4))))
(check "子模式覆盖自己的变量"
       (multiple-value-bind (value found)
           (eikonal.base:mode-variable audit-child-mode 'audit-name)
         (and found (equal value "child"))))
(check "模式记下了定义来源"
       (and (eikonal.base:source-location-p (eikonal.base:mode-source audit-major-mode))
            (search "check-runtime-registry"
                    (eikonal.base:source-location-string
                     (eikonal.base:mode-source audit-major-mode)))))
(check "all-modes 只列 major"
       (and (member audit-major-mode (eikonal.base:all-modes))
            (not (member audit-minor-mode (eikonal.base:all-modes)))))
(check "all-minor-modes 列 minor"
       (member audit-minor-mode (eikonal.base:all-minor-modes)))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.base:enable-minor-mode buffer audit-minor-mode)
  (check "minor mode 开在缓冲区上"
         (eikonal.base:minor-mode-active-p buffer audit-minor-mode))
  (check "minor 的变量参与查找"
         (eq (eikonal.base:editor-variable buffer 'audit-minor-flag) t))
  (check "minor 的可读名字给模式行用"
         (equal (eikonal.base:active-minor-mode-names buffer)
                '("Audit minor")))
  (eikonal.base:disable-minor-mode buffer audit-minor-mode)
  (check "minor mode 能关掉"
         (not (eikonal.base:minor-mode-active-p buffer audit-minor-mode))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.base:enable-minor-mode buffer audit-global-minor)
  (check "global minor 对所有缓冲区生效"
         (eikonal.base:minor-mode-active-p buffer audit-global-minor))
  (eikonal.base:disable-minor-mode buffer audit-global-minor)
  (check "global minor 能关掉"
         (not (eikonal.base:minor-mode-active-p buffer audit-global-minor))))

;;; 模式钩子：set-buffer-mode 换模式时跑，参数是缓冲区。
(let ((buffer (eikonal.base:make-empty-standard-buffer))
      (ran nil))
  (eikonal.base:add-hook 'audit-major-hook
                         (lambda (b) (setf ran (eq b buffer))))
  (eikonal.editor.base:set-buffer-mode buffer audit-major-mode nil)
  (check "set-buffer-mode 跑模式钩子，参数是缓冲区" ran))

;;; ---------------------------------------------------------------------------
;;; 3. 文件类型：后缀、精确文件名、shebang、modeline、优先级
;;; ---------------------------------------------------------------------------

(eikonal.base:define-file-type ("audittest") audit-major-mode)
(eikonal.base:define-file-type ("txt") audit-child-mode)
(eikonal.base:define-file-association ("AUDITFILE") audit-major-mode)
(eikonal.base:define-interpreter-mode ("audit-interp") audit-child-mode)

(let ((path "/tmp/eikonal-audit-sample.audittest"))
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
    (format stream "hello~%"))
  (check "后缀关联"
         (eq (eikonal.base:find-mode-for-pathname path) audit-major-mode)))

(let ((path "/tmp/AUDITFILE"))
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
    (format stream "hello~%"))
  (check "精确文件名关联"
         (eq (eikonal.base:find-mode-for-pathname path) audit-major-mode)))

(let ((path "/tmp/eikonal-audit-shebang"))
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
    (format stream "#!/usr/bin/env audit-interp~%(print 1)~%"))
  (check "shebang 关联"
         (eq (eikonal.base:find-mode-for-pathname path) audit-child-mode)))

(let ((path "/tmp/eikonal-audit-modeline.txt"))
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
    (format stream ";; -*- mode: audit-major-mode -*-~%body~%"))
  (check "modeline 优先于后缀"
         (eq (eikonal.base:find-mode-for-pathname path) audit-major-mode)))

;;; ---------------------------------------------------------------------------
;;; 3b. 目录级 `.eikonal-modes`
;;; ---------------------------------------------------------------------------

(eikonal.base:define-mode audit-dir-mode (:description "Audit dir"))
(eikonal.base:define-mode audit-dir-child-mode (:description "Audit dir child"))
(eikonal.base:define-mode audit-dir-default-mode (:description "Audit dir default"))
(eikonal.base:define-file-type ("badext") audit-child-mode)

(let* ((root #P"/tmp/eikonal-dir-audit/")
       (sub (merge-pathnames "sub/" root))
       (default-dir #P"/tmp/eikonal-dir-default/")
       (bad-dir #P"/tmp/eikonal-dir-bad/"))
  (ensure-directories-exist (merge-pathnames "x" root))
  (ensure-directories-exist (merge-pathnames "x" sub))
  (ensure-directories-exist (merge-pathnames "x" default-dir))
  (ensure-directories-exist (merge-pathnames "x" bad-dir))

  (with-open-file (stream (merge-pathnames ".eikonal-modes" root)
                          :direction :output :if-exists :supersede
                          :if-does-not-exist :create)
    (format stream "(:file-types ((\"dirfoo\" . audit-dir-mode))~%~
                    :file-names ((\"DIRMAKE\" . audit-dir-mode))~%~
                    :interpreters ((\"audit-dir-interp\" . audit-dir-mode)))~%"))
  (with-open-file (stream (merge-pathnames ".eikonal-modes" sub)
                          :direction :output :if-exists :supersede
                          :if-does-not-exist :create)
    (format stream "(:file-types ((\"dirfoo\" . audit-dir-child-mode)))~%"))
  (with-open-file (stream (merge-pathnames ".eikonal-modes" default-dir)
                          :direction :output :if-exists :supersede
                          :if-does-not-exist :create)
    (format stream "(:mode audit-dir-default-mode)~%"))
  (with-open-file (stream (merge-pathnames ".eikonal-modes" bad-dir)
                          :direction :output :if-exists :supersede
                          :if-does-not-exist :create)
    (format stream "(:file-types ((~%"))

  (flet ((write-text (path text)
           (with-open-file (stream path :direction :output
                                        :if-exists :supersede
                                        :if-does-not-exist :create)
             (format stream "~a~%" text))))
    (write-text (merge-pathnames "a.dirfoo" root) "x")
    (write-text (merge-pathnames "a.dirfoo" sub) "x")
    (write-text (merge-pathnames "DIRMAKE" root) "x")
    (write-text (merge-pathnames "script" root)
                "#!/usr/bin/env audit-dir-interp")
    (write-text (merge-pathnames "modeline.dirfoo" root)
                ";; -*- mode: audit-major-mode -*-")
    (write-text (merge-pathnames "default.any" default-dir) "x")
    (write-text (merge-pathnames "bad.badext" bad-dir) "x"))

  (check "目录级后缀覆盖"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "a.dirfoo" root))
             audit-dir-mode))
  (check "最近的目录先赢"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "a.dirfoo" sub))
             audit-dir-child-mode))
  (check "目录级精确文件名"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "DIRMAKE" root))
             audit-dir-mode))
  (check "目录级 shebang"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "script" root))
             audit-dir-mode))
  (check "目录级 :mode 兜底"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "default.any" default-dir))
             audit-dir-default-mode))
  (check "显式 modeline 仍压过目录级"
         (eq (eikonal.base:find-mode-for-pathname
              (merge-pathnames "modeline.dirfoo" root))
             audit-major-mode))
  (handler-bind ((warning #'muffle-warning))
    (check "坏掉的目录配置被忽略，退回全局后缀"
           (eq (eikonal.base:find-mode-for-pathname
                (merge-pathnames "bad.badext" bad-dir))
               audit-child-mode))))

;;; auto-mode 接线：make-file-buffer 读完正文后按文件类型设模式。
(let ((path "/tmp/eikonal-audit-auto.audittest")
      (ran nil))
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
    (format stream "auto~%"))
  (eikonal.base:add-hook 'audit-major-hook (lambda (buffer)
                                            (declare (ignore buffer))
                                            (setf ran t)))
  (let* ((object (eikonal.base:make-object path :kind :file))
         (buffer (eikonal.editor.base::make-file-buffer object nil)))
    (check "make-file-buffer 自动设 major mode"
           (eq (eikonal.base:buffer-mode buffer) audit-major-mode))
    (check "自动设模式时模式钩子跑了" ran)
    (check "自动设模式后正文仍读进来"
           (search "auto" (eikonal.base:buffer-text buffer)))))

;;; ---------------------------------------------------------------------------
;;; 4. 命令表叠加：minor 优先于 major
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table audit-minor-table
  :inherit-from (eikonal.editor.base::global-table))

(eikonal.base:define-minor-mode audit-table-minor
    (:description "Audit table minor"
     :command-table 'audit-minor-table)
  nil)

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (major (eikonal.base:find-mode "audit-major-mode")))
  ;; audit-major-mode 没有命令表，用 fundamental-table 做 major 那一层。
  (eikonal.editor.base:set-buffer-mode buffer major nil)
  (eikonal.base:enable-minor-mode buffer audit-table-minor)
  (let* ((table (eikonal.editor.base:effective-command-table buffer))
         (inherits (eikonal.clim:command-table-inherit-from table)))
    (check "minor 表排在 major 表前面"
           (and (eq (first inherits)
                    (eikonal.clim:find-command-table 'audit-minor-table))
                (eq (second inherits)
                    (eikonal.clim:find-command-table
                     'eikonal.editor.fundamental-view:fundamental-table))))
    (eikonal.base:disable-minor-mode buffer audit-table-minor)
    (check "关掉 minor 后回到 major 表"
           (eq (eikonal.editor.base:effective-command-table buffer)
               (eikonal.clim:find-command-table
                'eikonal.editor.fundamental-view:fundamental-table)))))

;;; ---------------------------------------------------------------------------
;;; 5. 运行时包清单
;;; ---------------------------------------------------------------------------

(eikonal.package:define-runtime-package "audit-ext"
    :description "Audit runtime package"
    :systems nil
    :modes (audit-major-mode)
    :file-types ("audittest")
    :hooks (audit-major-hook))

(let ((record (eikonal.package:find-runtime-package "audit-ext")))
  (check "运行时包按名字找得到" (not (null record)))
  (check "运行时包记下了系统/模式/钩子"
         (and (equal (eikonal.package:package-desc-systems record) nil)
              (equal (eikonal.package:package-desc-modes record)
                     (list 'audit-major-mode))
              (equal (eikonal.package:package-desc-hooks record)
                     (list 'audit-major-hook))))
  (check "运行时包记下了定义来源"
         (search "check-runtime-registry"
                 (eikonal.package:package-source-string record)))
  (check "运行时包能按需加载（没有系统的空包）"
         (progn (eikonal.package:load-package "audit-ext")
                (eikonal.package:package-loaded-p "audit-ext"))))

(check "清单里有 math / rich-text"
       (and (eikonal.package:find-runtime-package "math")
            (eikonal.package:find-runtime-package "rich-text")))

(check "M-x 里有 Toggle minor mode"
       (and (member "Toggle minor mode"
                    (eikonal.editor.base::command-line-names-of-table
                     'eikonal.editor.base::global-table)
                    :test #'string=)
            t))

;;; 命令来源：内部命令现在都走 CLIM.BASE:DEFINE-COMMAND 包装。
(eikonal.editor.base:define-command (com-audit-source
                                   :name "Audit command source"
                                   :command-table eikonal.editor.base::global-table)
    ()
  "审计用：只验证来源登记。"
  nil)

(check "已有命令记下了来源文件"
       (search "mode.lisp"
               (eikonal.editor.base:command-source-string
                'eikonal.editor.base::com-set-mode)))
(check "新命令的来源是当前审计文件"
       (search "check-runtime-registry"
               (eikonal.editor.base:command-source-string 'com-audit-source)))
(check "没登记的命令来源是 NIL"
       (null (eikonal.editor.base:command-source-string 'com-no-such-command)))

;;; 运行时系统自己也会 DEFINE-RUNTIME-PACKAGE：加载后清单要指向**新**对象，LOADED-P 记在
;;; 新对象上；来源不再是 NIL。
(let ((record (eikonal.package:load-package "rich-text")))
  (check "运行时包自己登记后，加载器仍能找到它"
         (eq record (eikonal.package:find-runtime-package "rich-text")))
  (check "运行时包自己的登记带来源"
         (search "rich-text"
                 (eikonal.package:package-source-string record)))
  (check "LOADED-P 记在加载后的对象上"
         (eikonal.package:package-loaded-p "rich-text")))


;;; ---------------------------------------------------------------------------
;;; 6. 禁用 / 半套卸载
;;; ---------------------------------------------------------------------------

(eikonal.package:define-runtime-package "audit-disable-ext"
    :description "Audit disable"
    :systems nil)

(eikonal.package:load-package "audit-disable-ext")
(eikonal.package:disable-package "audit-disable-ext")
(check "禁用后 ENABLED-P 为 NIL"
       (not (eikonal.package:package-enabled-p "audit-disable-ext")))
(check "禁用后 LOAD-PACKAGE 拒绝加载"
       (handler-case
           (progn (eikonal.package:load-package "audit-disable-ext") nil)
         (eikonal.package:package-disabled-error () t)
         (error () nil)))

(eikonal.package:enable-package "audit-disable-ext")
(check "重新允许后能再加载"
       (progn (eikonal.package:load-package "audit-disable-ext")
              (eikonal.package:package-loaded-p "audit-disable-ext")))

(eikonal.package:unload-package "audit-disable-ext")
(check "UNLOAD 把加载/启用两步都清掉"
       (and (not (eikonal.package:package-enabled-p "audit-disable-ext"))
            (not (eikonal.package:package-loaded-p "audit-disable-ext"))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
