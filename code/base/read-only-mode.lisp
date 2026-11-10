;;;; read-only-mode.lisp --- 缓冲区级只读 minor mode。
;;;;
;;;; 只读标志本身在 BUFFER.LISP；这个模式把「开/关」接到编辑器通常的 minor 开关上，
;;;; 于是 `enable-minor-mode` / `disable-minor-mode` / 模式行都能用它。
(cl:in-package #:eikonal.base)

(define-minor-mode read-only-mode
    (:description "Read only"
     :documentation "只读 minor mode：打开后缓冲区拒绝正文写。"
     :enable-hook read-only-mode-enable
     :disable-hook read-only-mode-disable)
  nil)

(defun read-only-mode-enable (buffer)
  "把 BUFFER 标成只读（READ-ONLY-MODE 打开时跑）。"
  (setf (buffer-read-only-p buffer) t)
  buffer)

(defun read-only-mode-disable (buffer)
  "把 BUFFER 恢复可写（READ-ONLY-MODE 关掉时跑）。"
  (setf (buffer-read-only-p buffer) nil)
  buffer)

;; The hooks are lists; the functions above are what they run.
(add-hook 'read-only-mode-enable #'read-only-mode-enable)
(add-hook 'read-only-mode-disable #'read-only-mode-disable)
