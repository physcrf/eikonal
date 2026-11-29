;;; 补全的请求/起点识别（GB1：从 COMPLETION.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; 会话里的命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-complete-at-point
                                     :name "Complete at point"
                                     :command-table global-table) ()
  "补全光标前的词：C-M-i / M-TAB。

唯一候选直接插入；多个候选先补公共前缀（没有可补的就先放第一个），再按一次在候选间
循环。候选来源是缓冲区的 `COMPLETION-FUNCTIONS`（默认是当前缓冲区里的词）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (eikonal.esclados.frame:current-buffer))
         (point (and buffer (edit:point buffer)))
         (session (and frame (frame-completion-session frame))))
    (cond
      ((null buffer)
       (eikonal.clim:beep))
      ((completion-session-active-p session buffer point)
       (completion-session-step frame session 1))
      (t
       (when session
         (completion-end-session frame))
       (multiple-value-bind (spec prefix)
           (base:completion-at-point buffer point)
         (cond
           ((null spec)
            (eikonal.clim:beep)
            (completion-message "没有可补全的内容"))
           (t
            (completion-session-start frame buffer point spec prefix))))))))

(eikonal.clim:define-command-table completion-table
  :inherit-from (eikonal.editor.base:fundamental-table))

(defun completion-frame ()
  eikonal.clim:*application-frame*)

(eikonal.editor.base:define-command (com-completion-next
                                     :name "Next completion candidate"
                                     :command-table completion-table) ()
  (let ((session (frame-completion-session (completion-frame))))
    (when session (completion-session-step (completion-frame) session 1))))

(eikonal.editor.base:define-command (com-completion-previous
                                     :name "Previous completion candidate"
                                     :command-table completion-table) ()
  (let ((session (frame-completion-session (completion-frame))))
    (when session (completion-session-step (completion-frame) session -1))))

(eikonal.editor.base:define-command (com-completion-common-prefix
                                     :name "Complete common prefix"
                                     :command-table completion-table) ()
  "TAB：候选还有更长的公共前缀就补到那里，否则下一个。"
  (let* ((frame (completion-frame))
         (session (frame-completion-session frame)))
    (when session
      (let* ((items (base:completion-session-items session))
             (common (base:completion-common-prefix items))
             (buffer (base:completion-session-buffer session))
             (point (and (eq buffer (eikonal.esclados.frame:current-buffer)) (edit:point buffer))))
        (cond
          ((null point)
           (completion-end-session frame))
          ((> (length common)
              (length (base:completion-session-prefix session)))
           (let ((spec (completion-session-spec session point)))
             (base:replace-completion-region buffer spec common)
             (setf (base:completion-session-prefix session) common
                   (base:completion-session-index session) -1)
             (completion-session-scroll session)
             (completion-session-repaint session)
             (completion-session-show session)))
          (t
           (completion-session-step frame session 1)))))))

(eikonal.editor.base:define-command (com-completion-accept
                                     :name "Accept completion"
                                     :command-table completion-table) ()
  "RET：接受当前候选（公共前缀阶段就先选第一个），跑 exit 动作，收掉会话。"
  (let* ((frame (completion-frame))
         (session (frame-completion-session frame)))
    (when session
      (when (minusp (base:completion-session-index session))
        (completion-session-select frame session 0))
      (let* ((session (frame-completion-session frame))
             (item (and session
                        (nth (base:completion-session-index session)
                             (base:completion-session-items session)))))
        (when item
          (completion-run-exit (base:completion-session-spec session) item)
          (completion-message "补全：~a" item)))
      (completion-end-session frame))))

(eikonal.editor.base:define-command (com-completion-cancel
                                     :name "Cancel completion"
                                     :command-table completion-table) ()
  "ESC：收掉会话；已经插进去的文本留着（和 Emacs 的 C-g 一样，不撤销这次补全）。"
  (completion-end-session (completion-frame)))

;; 异步源的结果从这里回 frame 线程。M-x 里不出现（`:NAME NIL`）：它不是给人敲的。
(eikonal.editor.base:define-command (com-completion-deliver
                                     :name nil
                                     :command-table global-table)
    ((frame t) (token t) (candidates t))
  (completion-deliver frame token candidates))

(bind-key 'completion-table '(#\n :control) 'com-completion-next)
(bind-key 'completion-table '(#\p :control) 'com-completion-previous)
(bind-key 'completion-table '(#\n :meta) 'com-completion-next)
(bind-key 'completion-table '(#\p :meta) 'com-completion-previous)
(bind-key 'completion-table '(#\Return) 'com-completion-accept)
(bind-key 'completion-table '(#\Newline) 'com-completion-accept)
(bind-key 'completion-table '(#\Tab) 'com-completion-common-prefix)
;;; 真键盘是键名 :ESCAPE，合成按键 / 审计是字符 #\Escape：两种都绑（同 chat-commands）。
(bind-key 'completion-table '(:escape) 'com-completion-cancel)
(bind-key 'completion-table '(#\Escape) 'com-completion-cancel)

;;; ---------------------------------------------------------------------------
