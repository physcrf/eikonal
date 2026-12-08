;;; CHAT-INPUT-DRAFTS --- per-session drafts for the one composer buffer.
;;;
;;; Split out of CHAT-INPUT.LISP to keep it under the file-size ratchet.
(cl:in-package #:eikonal.editor.chat)

(defun chat-input-swap-session-draft (frame new-session)
  "切到 NEW-SESSION 前，把当前输入框草稿存到旧会话名下，再换出新会话的草稿。
输入框是 frame 级的一块；不换的话 A 的草稿会原样出现在 B 的发送框里。"
  (let* ((buffer (frame-chat-input-buffer frame))
         (old (frame-chat-session frame))
         (drafts (frame-chat-input-drafts frame)))
    (when (and buffer drafts)
      (when old
        (let ((text (base:buffer-text buffer)))
          (if (and text
                   (plusp (length (string-trim
                                   '(#\Space #\Tab #\Newline #\Return) text))))
              (setf (gethash old drafts) text)
              (remhash old drafts))))
      (let ((draft (and new-session (gethash new-session drafts))))
        (if (and draft
                 (plusp (length (string-trim
                                 '(#\Space #\Tab #\Newline #\Return) draft))))
            (eikonal.editor.chat:chat-input-set-text buffer draft frame)
            (eikonal.editor.chat:chat-input-clear buffer)))
      (eikonal.editor.chat:chat-input-refresh-full frame))))

