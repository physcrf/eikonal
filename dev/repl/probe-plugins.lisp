;;; probe-plugins.lisp — M-x list-plugins 的真窗口探针。
;;;
;;;   ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh probe-plugins.lisp
;;;
;;; 走真正的命令循环：开一个离屏 frame，执行 COM-LIST-PLUGINS，再检查 *Plugins*
;;; 缓冲区、模式与正文。插件管理器不在初始镜像里，正好验证命令的按需加载路径。
(cl:in-package #:cl-user)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-eikonal *frame*))
(start-eikonal)
(eikonal.editor.base::set-editor-visible *frame* t)
(sleep 2)

(check "插件管理器在命令执行前没有加载"
       (null (find-package '#:eikonal.extensions)))

(on-frame-result
 (lambda ()
   (eikonal.clim:execute-frame-command
    *frame* '(eikonal.editor.base::com-list-plugins)))
 *frame*)
(sleep 2)

(let* ((frame *frame*)
       (buffer (find-if (lambda (buffer)
                          (string= (or (ignore-errors
                                        (eikonal.esclados.utils:name buffer))
                                       "")
                                   "*Plugins*"))
                        (eikonal.esclados.frame:buffers frame))))
  (check "M-x list-plugins 造出 *Plugins* 缓冲区" (not (null buffer)))
  (check "插件管理器被按需加载"
         (not (null (find-package '#:eikonal.extensions))))
  (when buffer
    (let ((text (eikonal.base:buffer-text buffer)))
      (check "列表正文有表头" (search "Name" text))
      (check "列表正文有 markdown" (search "markdown" text))
      (check "列表正文有版本" (search "0.1.0" text)))
    (check "列表缓冲区处于 plugin-list-mode"
           (eq (eikonal.base:buffer-mode buffer)
               (eikonal.base:find-mode "plugin-list-mode")))
    (check "列表缓冲区只读"
           (eikonal.base:minor-mode-active-p buffer
                                             eikonal.base:read-only-mode))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
