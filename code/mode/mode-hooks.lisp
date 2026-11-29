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

(defun enable-minor-mode (buffer mode)
  "在 BUFFER 上打开 MINOR MODE，返回它。

GLOBAL-MINOR-MODE 只改 `*GLOBAL-MINOR-MODES*`；普通的写 BUFFER 的局部列表。两者都会
建状态（没有 `:STATE-CLASS` 时是 NIL）、让命令表缓存失效，并跑 :ENABLE-HOOK、再跑模式
自己的 :HOOK。"
  (let ((mode (ensure-mode-object mode))
        (global nil))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (pushnew mode *global-minor-modes* :test #'eq)
           (setf global t))
          ((null (member mode (buffer-minor-modes buffer) :test #'eq))
           (push mode (buffer-minor-modes buffer))))
    ;; 状态在钩子之前建好：钩子要看得见 MODE-ENTER 装的东西。
    (enter-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-enable-hook mode) buffer)
    (run-mode-hook buffer mode)
    mode))

(defun disable-minor-mode (buffer mode)
  "在 BUFFER 上关掉 MINOR MODE，返回它。

顺序是 `MODE-LEAVE` → :DISABLE-HOOK → :HOOK → 丢状态：钩子要看得见状态。"
  (let ((mode (ensure-mode-object mode))
        (global nil))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (setf *global-minor-modes*
                 (delete mode *global-minor-modes* :test #'eq))
           (setf global t))
          (t
           (setf (buffer-minor-modes buffer)
                 (delete mode (buffer-minor-modes buffer) :test #'eq))))
    (leave-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-disable-hook mode) buffer)
    (run-mode-hook buffer mode)
    (drop-mode-state buffer mode)
    mode))

(defun toggle-minor-mode (buffer mode)
  "按当前状态打开/关掉 MINOR MODE，返回它。"
  (if (minor-mode-active-p buffer mode)
      (disable-minor-mode buffer mode)
      (enable-minor-mode buffer mode)))

