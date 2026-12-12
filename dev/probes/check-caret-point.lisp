;;; check-caret-point.lisp --- UC1.3: caret 的唯一真相是 session cursor。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-point.lisp
;;;   CHECK_CARET_POINT_STRICT=1 sbcl ...   ; fail on surface direct writes
;;;
;;; UC1.3 起，GUI 的 caret 是 session cursor 的 location；buffer 的 `EDIT:POINT`
;;; 只在 headless/后台路径使用，**不再由 GUI 同步**。导航必须走
;;; `DOCUMENT-SURFACE-APPLY-CARET` -> `SESSION-SET-CARET`，不能有 GUI 命令直接
;;; `EDIT:MOVE-CURSOR-TO-LINE` 挪 point。
;;;
;;; 这个手动探针做两件事：
;;;   1. 静态扫描 GUI 树里所有直接写 point 的站点；不受 allowlist 覆盖的
;;;      “surface 上下文”站点计数（strict 模式下非零即失败）。
;;;   2. 在真实 buffer surface 上跑一组导航（方向键/行首尾/词/段/跳转），每步断言
;;;      caret == session cursor 的位置；负控制：直接挪 point 不得影响 GUI caret
;;;      （点与 caret 是两份独立状态，只有 headless 读 point）。
;;;
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; ---------------------------------------------------------------------------
;;; 1. 静态扫描：GUI 里直接写 point 的站点
;;; ---------------------------------------------------------------------------
;;;
;;; `EDIT:MOVE-CURSOR-TO-LINE` 是 text-editing 的 cursor 写入原语：它挪的是 point，
;;; 不经过 session。下面这张表只收**确实不在 surface 上下文**的站点，每条写理由；
;;; 其余命中都算 “surface 直写”，CM2.1 要把它们改成 SESSION-SET-CARET。

(defparameter *point-write-allowlist*
  '(("base/delete-table.lisp"
     . "纯文本 buffer 的删除命令（line view/无 surface 回退）")
    ("base/delete-table-kill.lisp"
     . "同上：编辑命令的 mark/point 原语")
    ("base/document.lisp"
     . "buffer 重载/清空后的初始点复位，不是导航")
    ("base/insert-table.lisp"
     . "插入后把 point 夹回同一行列（编辑提交，不是导航）")
    ("base/motion-table.lisp"
     . "旧 view 协议文件，不在 eikonal.editor.asd 里；纯 buffer 回退")
    ("buffer-list.lisp"
     . "buffer list 是列表 pane，没有 document surface")
    ("chat/chat-commands-transcript.lisp"
     . "聊天转录的只读 jump/copy 辅助，走 chat 自己的 selection")
    ("chat/chat-input.lisp"
     . "聊天输入框的 buffer 历史回填（输入编辑，不是文档导航）")
    ("chat/chat-list.lisp"
     . "chat list 是列表 pane")
    ("document-unit-motion.lisp"
     . "定义 document-cursor 的 EDIT:MOVE 方法，是 point 原语本身")
    ("files-open.lisp"
     . "打开文件后的初始点复位，不是导航")
    ("help-document.lisp"
     . "帮助页重填后的初始点复位，不是导航")
    ("help-buffer-commands.lisp"
     . "帮助跳转：先挪目标 buffer 的 point 再 show-buffer；目标可能没有 surface")
    ("kill-ring-view.lisp"
     . "kill-ring 是列表 pane")
    ("packages-menu.lisp"
     . "包菜单是列表 pane")
    ("word-motion.lisp"
     . "纯文本 buffer 的 C-左/右 回退；有 surface 时走 DOCUMENT-SURFACE-MOVE-BY-WORD")
    ("base/with-current-cursor.lisp"
     . "FM1.7.2 的 base 级 caret 入口：只有没有显示中的 session 时才写 point 回退")))

(defparameter *point-write-patterns*
  (list (cons "edit:move-cursor-to-line" "move-cursor-to-line")
        (cons "(setf (edit:mark" "setf edit:mark")
        (cons "(setf (edit:point" "setf edit:point")))

(defun scan-point-writes ()
  "Return (values surface-sites all-sites).  SURFACE-SITES are non-allowlisted."
  (let* ((root (merge-pathnames "../../" *load-truename*))
         (gui (merge-pathnames "code/gui/clim-esa/" root))
         (surface '())
         (allowed '())
         (count 0))
    (dolist (file (directory (merge-pathnames "**/*.lisp" gui)))
      (let* ((full (namestring file))
             (marker "code/gui/clim-esa/")
             (pos (search marker full))
             (relative (if pos (subseq full (+ pos (length marker))) full))
             (reason (cdr (assoc relative *point-write-allowlist* :test #'string=)))
             (text (uiop:read-file-string file)))
        (let ((lines (uiop:split-string text :separator '(#\Newline))))
          (loop for line in lines
                for number from 1
                do (dolist (pattern *point-write-patterns*)
                     (when (search (car pattern) line)
                       (incf count)
                       (if (or reason
                               (search "CM2-ALLOW" line)
                               (and (> number 1)
                                    (search "CM2-ALLOW" (nth (- number 2) lines))))
                           (push (list relative number (cdr pattern) line) allowed)
                           (push (list relative number (cdr pattern) line) surface))))))))
    (format t "~&@@@ CARET-POINT 静态扫描：直接写 point/point-mark 的站点 ~d 处~%" count)
    (dolist (entry (reverse allowed))
      (format t "~&      [allow] ~a:~d (~a)~%"
              (first entry) (second entry)
              (cdr (assoc (first entry) *point-write-allowlist* :test #'string=))))
    (dolist (entry (reverse surface))
      (format t "~&      [SURFACE] ~a:~d ~a~%"
              (first entry) (second entry) (third entry)))
    (values (length surface) count)))

;;; ---------------------------------------------------------------------------
;;; 2. 运行时：真实 buffer surface 的 caret 行 == point 行
;;; ---------------------------------------------------------------------------

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (sleep 0.2))

(defun caret-cursor-point (pane)
  "Return (values caret cursor-position point)."
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (and document (eikonal.editor.surface:document-surface-caret pane)))
         (cursor (and session (eikonal.base:session-focus-cursor session)))
         (cursor-position
           (and cursor
                (eikonal.focus:cursor-location cursor)
                (eikonal.focus:location-position
                 (eikonal.focus:cursor-location cursor))))
         (point (and (typep document 'eikonal.buffer:buffer)
                     (eikonal.text.editing:point document))))
    (values caret cursor-position point)))

(defun probe-buffer-projection ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (format nil "alpha beta gamma~%delta epsilon~%zeta eta theta~%iota~%")))
         (session (eikonal.base:make-buffer-document-session buffer))
         (document (eikonal.base:session-document session))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "caret point")))
    (unwind-protect
         (progn
           (check "buffer surface frame/session 就绪"
                  (wait-until (lambda ()
                                (and (eikonal.editor.base::document-editor-editor-pane frame)
                                     (eikonal.editor.surface:document-surface-session
                                      (eikonal.editor.base::document-editor-editor-pane frame))))))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
             (labels ((sync (label)
                        (multiple-value-bind (caret cursor-point position)
                            (caret-cursor-point pane)
                          (declare (ignore position))
                          (check label
                                 (and caret cursor-point
                                      (eikonal.document:position-same-gap-p
                                       document caret cursor-point))
                                 (format nil "caret=~s cursor=~s"
                                         caret cursor-point))))
                      (goto (line column)
                        (eikonal.base:session-set-caret
                         session
                         (eikonal.base:document-line-column-position document line column))
                        (eikonal.editor.surface:document-surface-invalidate-layout pane)))
               ;; 起点
               (goto 1 2)
               (sync "初始 caret == session cursor")
               ;; 方向键
               (eikonal.editor.surface:document-surface-move-caret pane :right)
               (sync "→ 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-caret pane :left)
               (sync "← 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-caret pane :down)
               (sync "↓ 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-caret pane :up)
               (sync "↑ 后 caret == session cursor")
               ;; C-a / C-e
               (eikonal.editor.surface:document-surface-line-edge pane :start)
               (sync "C-a 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-line-edge pane :end)
               (sync "C-e 后 caret == session cursor")
               ;; 词 / 段
               (eikonal.editor.surface:document-surface-move-by-word pane :forward)
               (sync "M-f 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-by-word pane :backward)
               (sync "M-b 后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-by-paragraph pane :forward)
               (sync "C-↓（段）后 caret == session cursor")
               (eikonal.editor.surface:document-surface-move-by-paragraph pane :backward)
               (sync "C-↑（段）后 caret == session cursor")
               ;; 跳转（:FULL 落帧路径）
               (eikonal.editor.surface:document-surface-goto-position
                pane (eikonal.document:document-end-position document))
               (sync "跳转到文末后 caret == session cursor")
               (goto 0 0)
               (sync "跳回文首后 caret == session cursor")
               ;; hit-test 的 cursor 入口。
               (let* ((rect (eikonal.editor.surface::document-surface-caret-rect pane))
                      (cursor (and rect
                                   (multiple-value-bind (x1 y1 x2 y2)
                                       (eikonal.clim:bounding-rectangle* rect)
                                     (declare (ignore x2))
                                     (eikonal.editor.surface::document-surface-cursor-at-pixel
                                      pane (round x1)
                                      (round (/ (+ y1 y2) 2)))))))
                 (check "hit-test 返回 text-cursor"
                        (typep cursor 'eikonal.focus:text-cursor))
                 (check "hit-test cursor 的 document 是 session document"
                        (and cursor
                             (eq document
                                 (eikonal.focus:navigable-document
                                  (eikonal.focus:location-navigable
                                   (eikonal.focus:cursor-location cursor)))))))
               ;; 负控制：point 是 headless 状态，直接挪不得改变 GUI caret。
               (let ((before (eikonal.editor.surface:document-surface-caret pane))
                     (point (eikonal.text.editing:point document)))
                 (eikonal.text.editing:move-cursor-to-line point 2 0)
                 (let ((after (eikonal.editor.surface:document-surface-caret pane)))
                   (check "负控制：直接挪 buffer point 不影响 GUI caret"
                          (and before after
                               (eikonal.document:position-same-gap-p
                                document before after))
                          (format nil "before=~s after=~s point-line=~a"
                                  before after
                                  (eikonal.text.editing:cursor-line-number point))))
                 ;; point 回到 headless 默认位置，别把探针现场留脏。
                 (eikonal.text.editing:move-cursor-to-line point 0 0)))))
      (close-frame frame))))

;;; ---------------------------------------------------------------------------

(let ((strict-p (uiop:getenv "CHECK_CARET_POINT_STRICT")))
  (multiple-value-bind (surface-sites all-sites) (scan-point-writes)
    (probe-buffer-projection)
    (format t "~&@@@ CARET-POINT 静态：~d 处 / ~d 处是 surface 直写~%"
            all-sites surface-sites)
    (format t "~&@@@ CARET-POINT 运行时：检查 ~d，失败 ~d~%" *checks* *failures*)
    (if (and (or (zerop *failures*)
                 (not strict-p))
             (or (zerop surface-sites)
                 (not strict-p)))
        (format t "~&@@@ CARET-POINT-OK checks=~d failures=~d surface-direct=~d~%"
                *checks* *failures* surface-sites)
        (progn
          (format t "~&@@@ CARET-POINT-FAILED checks=~d failures=~d surface-direct=~d~%"
                  *checks* *failures* surface-sites)
          (uiop:quit 1)))))
