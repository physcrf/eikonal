;;; 模式钩子与 minor mode 的打开/关闭/切换。
;;; 组合顺序见 MODE-ACTIVE.LISP。
(cl:in-package #:eikonal.mode)


(defun run-minor-mode-hook (mode hook buffer)
  "跑 MODE 的一个开/关钩子；HOOK 是符号或 NIL。"
  (declare (ignore mode))
  (when hook
    (run-hook-for-buffer hook buffer buffer)))

(defun run-mode-hook (buffer mode)
  "跑 BUFFER 进入 MODE 的钩子；MODE 的 :HOOK 为 NIL 就什么都不做。"
  (when (and mode (mode-hook mode))
    (run-hook-for-buffer (mode-hook mode) buffer buffer)))

(defun run-mode-leave-hook (buffer mode)
  "跑 BUFFER 离开 MODE 之前的钩子；MODE 的 :LEAVE-HOOK 为 NIL 就什么都不做。

参数是缓冲区和**旧模式**，与进入钩子区分开：扩展在进入时装的装饰/观察者/minor mode
应该在这里按旧模式撤掉。"
  (when (and mode (mode-leave-hook mode))
    (run-hook-for-buffer (mode-leave-hook mode) buffer buffer mode)))

;;; ---------------------------------------------------------------------------
;;; NY1.5：模式依赖与开启原因
;;; ---------------------------------------------------------------------------

(defvar *mode-enable-reasons* (make-hash-table :test #'equal)
  "作用域（BUFFER 或 :GLOBAL）与 minor mode → 开启原因列表。

原因是 `:manual` 或依赖它的模式对象。局部模式与 global-minor 的作用域必须一致，
见 CHECK-MODE-DEPENDENCIES。")

(defun %mode-scope (buffer mode)
  (if (typep mode 'global-minor-mode) :global buffer))

(defun %mode-reason-key (buffer mode)
  (list (%mode-scope buffer mode) mode))

(defun %mode-enable-reasons (buffer mode)
  (gethash (%mode-reason-key buffer mode) *mode-enable-reasons*))

(defun %add-mode-reason (buffer mode reason)
  (let* ((key (%mode-reason-key buffer mode))
         (reasons (gethash key *mode-enable-reasons*)))
    (setf (gethash key *mode-enable-reasons*)
          (adjoin reason reasons :test #'equal))
    reason))

(defun %remove-mode-reason (buffer mode reason)
  (let* ((key (%mode-reason-key buffer mode))
         (remaining (remove reason
                            (gethash key *mode-enable-reasons*)
                            :test #'equal)))
    (if remaining
        (setf (gethash key *mode-enable-reasons*) remaining)
        (remhash key *mode-enable-reasons*))
    remaining))

(defun %clear-mode-reasons (buffer mode)
  (remhash (%mode-reason-key buffer mode) *mode-enable-reasons*)
  mode)

(defun %mode-active-in-scope-p (buffer mode)
  (if (typep mode 'global-minor-mode)
      (member mode *global-minor-modes* :test #'eq)
      (member mode (buffer-minor-modes buffer) :test #'eq)))

(defun %activate-minor-mode (buffer mode)
  (let ((global (typep mode 'global-minor-mode)))
    (if global
        (pushnew mode *global-minor-modes* :test #'eq)
        (pushnew mode (buffer-minor-modes buffer) :test #'eq))
    ;; 状态在钩子之前建好：钩子要看得见 MODE-ENTER 装的东西。
    (enter-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-enable-hook mode) buffer)
    (run-mode-hook buffer mode)
    mode))

(defun %deactivate-minor-mode (buffer mode)
  (let ((global (typep mode 'global-minor-mode)))
    (if global
        (setf *global-minor-modes*
              (delete mode *global-minor-modes* :test #'eq))
        (setf (buffer-minor-modes buffer)
              (delete mode (buffer-minor-modes buffer) :test #'eq)))
    (leave-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-disable-hook mode) buffer)
    (run-mode-hook buffer mode)
    (drop-mode-state buffer mode)
    mode))

(defun %enable-minor-mode-with-reason (buffer mode reason)
  "给 MODE 记 REASON，并按依赖顺序真正打开它；已开着时只补原因。"
  (let ((mode (ensure-mode-object mode)))
    (check-type mode minor-mode)
    (%add-mode-reason buffer mode reason)
    (dolist (dependency (mode-dependencies mode))
      (%enable-minor-mode-with-reason buffer dependency mode))
    (unless (%mode-active-in-scope-p buffer mode)
      (%activate-minor-mode buffer mode))
    mode))

(defun %active-minor-modes-in-scope (buffer mode)
  (if (typep mode 'global-minor-mode)
      (copy-list *global-minor-modes*)
      (copy-list (buffer-minor-modes buffer))))

(defun %active-dependents (buffer mode)
  (remove-if-not (lambda (candidate)
                   (member mode (mode-dependencies candidate) :test #'eq))
                 (%active-minor-modes-in-scope buffer mode)))

(defun %disable-minor-mode-now (buffer mode)
  "关闭 MODE，并清理它自动带起、已经没人需要的依赖。"
  (let ((mode (ensure-mode-object mode)))
    (check-type mode minor-mode)
    (%clear-mode-reasons buffer mode)
    (when (%mode-active-in-scope-p buffer mode)
      (%deactivate-minor-mode buffer mode))
    (dolist (dependency (mode-dependencies mode))
      (when (typep dependency 'minor-mode)
        (%remove-mode-reason buffer dependency mode)
        (when (and (null (%mode-enable-reasons buffer dependency))
                   (%mode-active-in-scope-p buffer dependency))
          (%disable-minor-mode-now buffer dependency))))
    mode))

(defun enable-minor-mode (buffer mode)
  "在 BUFFER 上打开 MINOR MODE，返回它。

GLOBAL-MINOR-MODE 只改 `*GLOBAL-MINOR-MODES*`；普通的写 BUFFER 的局部列表。两者都会
建状态（没有 `:STATE-CLASS` 时是 NIL）、让命令表缓存失效，并跑 :ENABLE-HOOK、再跑模式
自己的 :HOOK。DEPENDS-ON 的依赖先打开；已打开的只补开启原因。"
  (%enable-minor-mode-with-reason buffer (ensure-mode-object mode) :manual))

(defun disable-minor-mode (buffer mode)
  "在 BUFFER 上关掉 MINOR MODE，返回它。

先关闭依赖它的活跃 minor mode，再关它自己；它自动带起的依赖在没人需要时一起关闭。
顺序是 `MODE-LEAVE` → :DISABLE-HOOK → :HOOK → 丢状态：钩子要看得见状态。"
  (let ((mode (ensure-mode-object mode)))
    (check-type mode minor-mode)
    (dolist (dependent (%active-dependents buffer mode))
      (disable-minor-mode buffer dependent))
    (%disable-minor-mode-now buffer mode)
    mode))

(defun %forget-closed-buffer-mode-reasons (buffer path)
  (declare (ignore path))
  (let ((keys '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (when (eq (first key) buffer)
                 (push key keys)))
             *mode-enable-reasons*)
    (dolist (key keys)
      (remhash key *mode-enable-reasons*)))
  nil)

(add-hook 'buffer-closed-hook #'%forget-closed-buffer-mode-reasons)

(defun toggle-minor-mode (buffer mode)
  "按当前状态打开/关掉 MINOR MODE，返回它。"
  (if (minor-mode-active-p buffer mode)
      (disable-minor-mode buffer mode)
      (enable-minor-mode buffer mode)))
