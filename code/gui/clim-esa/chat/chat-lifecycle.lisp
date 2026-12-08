;;; 聊天面板的窗口销毁清理。
;;;
;;; 从 chat.lisp 末尾拆出来：它要引用状态行 / 命令文件里定义的表与函数，所以排在最后。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 窗口销毁时的清理
;;; ---------------------------------------------------------------------------
;;;
;;; 面板的缓存现在大部分挂在 CHAT-TRANSCRIPT-BUFFER-PANE / CHAT-STATUS-PANE 的槽上，
;;; 窗格随 frame 一起死，本来就不会留；这里仍把它们复位，是为了「同一对象被复用」和
;;; 探针重复调用时也干净。剩下几张按 frame / 会话索引的全局表在下面摘。
;;;
;;; **不碰按消息 / 会话索引的表**（*CHAT-EXPANDED-MESSAGES*、*CHAT-INPUT-HISTORY* 等）：
;;; 那些属于会话，换个窗口显示同一条会话还要用，不能跟着窗口一起丢。

(defvar *editor-bridges* (make-hash-table :test #'eq)
  "frame → 该窗口的编辑器桥（见 GUI.LISP 的 EDITOR-BRIDGE-FOR-FRAME）。

多窗口时工具按会话找到它所属的 frame；`CHAT:*EDITOR-BRIDGE*' 只是最后的回落。
")

(defun note-editor-bridge (frame bridge)
  "记下 FRAME 的编辑器桥，返回 BRIDGE。"
  (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
    (setf (gethash frame *editor-bridges*) bridge)))

(defun forget-editor-bridge (frame)
  "摘掉 FRAME 的桥；幂等。"
  (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
    (remhash frame *editor-bridges*))
  frame)

(defun install-editor-bridge-selector ()
  "让聊天层按会话找 frame：`*CHAT-SESSION-FRAMES*' → frame → 该 frame 的桥。"
  (setf eikonal.chat:*editor-bridge-selector*
        (lambda (session)
          (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
            (let ((frame (and (boundp 'eikonal.editor.chat:*chat-session-frames*)
                              (gethash session eikonal.editor.chat:*chat-session-frames*))))
              (and frame (gethash frame *editor-bridges*))))))
  t)

(defun chat-forget-pane (pane)
  "把 PANE 名下的窗格缓存复位，返回 PANE。幂等；不是聊天窗格就原样返回。"
  (when (typep pane 'eikonal.editor.chat:chat-status-pane)
    (setf (chat-status-send-region pane) nil
          (chat-status-button-region pane) nil))
  pane)

(defun chat-forget-frame (frame)
  "FRAME 关掉时清掉它名下的聊天缓存，返回 FRAME。幂等。"
  (chat-forget-pane (frame-chat-transcript-surface-pane frame))
  (chat-forget-pane (frame-chat-status frame))
  (chat-forget-pane (frame-chat-input frame))
  (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
    (setf (frame-chat-refresh-queued frame) nil
          (frame-chat-live-refresh-queued frame) nil))
  (close-all-overlays frame)
  (setf (frame-chat-live-reasoning-seen frame) nil
        ;; 实时小窗格：关窗时当作收起，下一次装树从 0 高开始（见 CHAT-LIVE-PANE）。
        (frame-chat-live-shown-p frame) nil)
  ;; 关窗时停掉回合计时线程；否则回合卡住时它会一直往死 frame 的队列灌命令。
  (eikonal.editor.chat:stop-chat-clock frame)
  ;; 回合正跑着时这张表把会话指向窗口；窗口先没了就别再指过去。回合线程收尾时还会再
  ;; REMHASH 一次（见 SEND-CHAT-MESSAGE），这里只是不让死窗口继续被找到。
  (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
    (maphash (lambda (session frame-for-session)
               (when (eq frame-for-session frame)
                 (remhash session eikonal.editor.chat:*chat-session-frames*)))
             eikonal.editor.chat:*chat-session-frames*))
  ;; 按缓冲区 / frame 索引的临时状态：frame 没了就摘掉（表本身也是弱键，双保险）。
  ;; **键要看准**：*CHAT-INPUT-HISTORY* 按输入框缓冲区，*CHAT-TRANSCRIPT-SNAPSHOTS*
  ;; 按手动快照缓冲区（`*chat-transcript*`），都不是 frame。以前这里拿 input buffer
  ;; 和 frame 去 REMHASH 快照表，两个键都不存在，清理等于没做。
  (let* ((input (frame-chat-input-buffer frame))
         (buffers (remove-duplicates
                   (append (copy-list (frame-buffer-order frame))
                           (and input (list input)))
                   :test #'eq)))
    (dolist (buffer buffers)
      (remhash buffer eikonal.editor.chat:*chat-input-history*)
      (remhash buffer eikonal.editor.chat:*chat-transcript-snapshots*)))
  (remhash frame eikonal.editor.chat:*chat-transcript-follow*)
  (when (eq eikonal.editor.chat:*last-chat-frame* frame)
    (setf eikonal.editor.chat:*last-chat-frame* nil))
  ;; 按窗格索引的选择框记录：值是一条 updating-output 记录，记录里的显示闭包捕获了
  ;; SESSION；窗口关了还留在全局表里就是真泄漏。项渲染缓存同理（键里不含 frame，
  ;; 关窗时整表清掉最省心；下一次重画会重新生成本窗口需要的那些）。
  (dolist (pane (list (frame-chat-transcript-surface-pane frame)
                      (frame-chat-status frame)
                      (frame-chat-input frame)))
    (when (and pane (boundp 'eikonal.editor.chat:*chat-question-choice-records*))
      (remhash pane eikonal.editor.chat:*chat-question-choice-records*)))
  (forget-editor-bridge frame)
  frame)

(defmethod eikonal.clim:disown-frame :after
    ((manager eikonal.clim:frame-manager) (frame eikonal))
  "窗口销毁：把聊天面板那几张按窗口索引的缓存摘掉（见 CHAT-FORGET-FRAME）。"
  (declare (ignore manager))
  (chat-forget-frame frame))

(defmethod eikonal.clim:disable-frame :after ((frame eikonal))
  "窗口退出时先走 DISABLE-FRAME（DISOWN-FRAME 不一定到）：缓存同样要摘。
幂等，DISOWN-FRAME 再来一次也无害。"
  (chat-forget-frame frame))
