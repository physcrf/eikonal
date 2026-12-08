;;; 光标移动一致性探针（2026-12-06）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-cursor-motion.lisp
;;;
;;; 覆盖这次收口的四类行为：
;;;   1. 块内 C-a/C-e/C-k/复制（path 位置，不再折成块首/整块）；
;;;   2. 方向键/词移动走统一 kernel（character / display-line / word）；
;;;   3. dired 的 ↑/↓ = :entry（一次一条，行移动按 columns）；
;;;   4. chats 的 ↑/↓ = :heading（按 document 行，不把源行号当显示行）。
;;;
;;; 这是手动探针，不是门禁；失败只说明这四条已知行为回归。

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

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (sleep 0.2))

(defun block-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-block
                 :quote
                 (list (eikonal.document:make-text-run "abc")
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-text-run "def")))
                (eikonal.document:make-text-run "after"))))

;;; ---------------------------------------------------------------------------
;;; 1. 块内 C-a / C-e / C-k / 复制
;;; ---------------------------------------------------------------------------

(defun probe-block-caret ()
  (let* ((session (eikonal.base:make-document-session
                   (block-document) :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "cursor block")))
    (unwind-protect
         (progn
           (check "块内 frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane))
                  (state (eikonal.base:session-view-state session)))
             (labels ((goto (path offset)
                        (eikonal.base:session-set-caret
                         session
                         (eikonal.document:make-document-position-path path offset))
                        (eikonal.editor.surface:document-surface-invalidate-layout pane))
                      (caret () (eikonal.editor.surface:document-surface-caret pane))
                      (path () (eikonal.document:document-position-path (caret)))
                      (offset () (eikonal.document:document-position-offset (caret)))
                      (at (p o) (and (equalp (path) p) (= (offset) o)))
                      (text () (eikonal.document:document-plain-text
                                (eikonal.base:session-document session))))
               ;; C-a / C-e：块内第二折必须还是 #(1 2)。
               (goto #(1 2) 1)
               (eikonal.editor.surface:document-surface-line-edge pane :start)
               (check "块内 C-a 落在本折行首" (at #(1 2) 0)
                      (format nil "~a" (caret)))
               (goto #(1 2) 1)
               (eikonal.editor.surface:document-surface-line-edge pane :end)
               (check "块内 C-e 落在本折行尾" (at #(1 2) 3)
                      (format nil "~a" (caret)))
               ;; 顶层块起点的左右：进块第一折 / 前一个文本末尾，不跳过整块。
               (goto #(1) 0)
               (eikonal.editor.surface:document-surface-move-caret pane :right)
               (check "块起点右移进块" (at #(1 0) 0) (format nil "~a" (caret)))
               (goto #(1) 0)
               (eikonal.editor.surface:document-surface-move-caret pane :left)
               (check "块起点左移回前文本末尾" (at #(0) 6)
                      (format nil "~a" (caret)))
               ;; 方向键：块内左/右、上下、出块。
               (goto #(1 0) 1)
               (eikonal.editor.surface:document-surface-move-caret pane :right)
               (check "块内右移一格" (at #(1 0) 2) (format nil "~a" (caret)))
               (eikonal.editor.surface:document-surface-move-caret pane :left)
               (check "块内左移一格" (at #(1 0) 1) (format nil "~a" (caret)))
               (goto #(1 2) 1)
               (eikonal.editor.surface:document-surface-move-caret pane :up)
               (check "块内上移一显示行" (equalp (path) #(1 0))
                      (format nil "~a" (caret)))
               (eikonal.editor.surface:document-surface-move-caret pane :down)
               (check "块内下移一显示行" (equalp (path) #(1 2))
                      (format nil "~a" (caret)))
               (goto #(1 2) 3)
               (eikonal.editor.surface:document-surface-move-caret pane :right)
               (check "块末右移出块" (at #(2) 0) (format nil "~a" (caret)))
               ;; 词移动：到 "abc" 的结尾（line-break 起点）。
               (goto #(1 0) 1)
               (eikonal.editor.surface:document-surface-move-by-word pane :forward)
               (check "块内词移动" (at #(1 1) 0) (format nil "~a" (caret)))
               ;; C-k：块末不动；块内只杀一折；行尾接下一折。
               (let ((eikonal.clim:*application-frame* frame))
                 (goto #(1 2) 3)
                 (eikonal.editor.surface:com-document-editor-kill-line)
                 (check "块末 C-k 不动"
                        (equal (format nil "beforeabc~%defafter") (text))
                        (format nil "~s" (text)))
                 (goto #(1 0) 1)
                 (eikonal.editor.surface:com-document-editor-kill-line)
                 (check "块内 C-k 只杀本折剩余"
                        (equal (format nil "beforea~%defafter") (text))
                        (format nil "~s" (text)))
                 (eikonal.editor.surface:com-document-editor-kill-line)
                 (check "块内行尾 C-k 接下一折"
                        (equal "beforeadefafter" (text))
                        (format nil "~s" (text))))
               ;; 块内部分选区复制：降级为纯文本，不吞整块。
               (let ((start (eikonal.document:make-document-position-path #(1 0) 0))
                     (end (eikonal.document:make-document-position-path #(1 0) 1)))
                 (setf (eikonal.base:view-state-selection state)
                       (eikonal.document:make-document-range start end))
                 (eikonal.editor.surface:document-surface-copy pane)
                 (check "块内部分选区复制" (equal "a"
                                                 (eikonal.base:kill-ring-current-text))
                        (format nil "~s" (eikonal.base:kill-ring-current-text)))))))
      (close-frame frame))))

;;; ---------------------------------------------------------------------------
;;; 2. dired: :entry
;;; ---------------------------------------------------------------------------

(defun probe-dired ()
  (let* ((dir (merge-pathnames "eikonal-cursor-dired/"
                               (uiop:temporary-directory))))
    (when (uiop:directory-exists-p dir)
      (uiop:delete-directory-tree dir :validate t))
    (ensure-directories-exist dir)
    (dolist (name '("a.txt" "b.txt" "c.txt" "d.txt" "e.txt"))
      (with-open-file (out (merge-pathnames name dir) :direction :output
                           :if-exists :supersede)
        (write-string name out)))
    (let ((frame (eikonal.editor.base::open-dired dir)))
      (unwind-protect
           (progn
             (check "dired frame/session 就绪" (wait-session frame))
             (let* ((pane (frame-pane frame))
                    (session (eikonal.editor.surface:document-surface-session pane))
                    (document (eikonal.base:session-document session))
                    (dired (eikonal.editor.base::dired-of-document document)))
               (labels ((entry-name ()
                          (let* ((node (eikonal.document:document-position-index
                                        (eikonal.editor.surface:document-surface-caret pane)))
                                 (entry (eikonal.editor.base::dired-entry-at-node
                                         dired node)))
                            (and entry (eikonal.editor.base::dired-entry-name entry)))))
                 (let ((eikonal.clim:*application-frame* frame))
                   (eikonal.editor.base::com-dired-next)
                   (eikonal.editor.base::com-dired-next)
                   (check "dired ↓ 到下一目录项" (equal "b.txt" (entry-name))
                          (format nil "~a" (entry-name)))
                   (eikonal.editor.base::com-dired-previous)
                   (check "dired ↑ 回上一目录项" (equal "a.txt" (entry-name))
                          (format nil "~a" (entry-name)))
                   (eikonal.editor.base::com-dired-next-row)
                   (check "dired ↓ 一行按 columns 走"
                          (not (equal "a.txt" (entry-name)))
                          (format nil "~a" (entry-name)))))))
        (close-frame frame)
        (ignore-errors (uiop:delete-directory-tree dir :validate t))))))

;;; ---------------------------------------------------------------------------
;;; 3. chats: :heading
;;; ---------------------------------------------------------------------------

(defun probe-chats ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (format nil "H1~%child~%H2~%child~%H3~%")))
         (session (eikonal.base:make-buffer-document-session
                   buffer :mode eikonal.editor.chat:chats-mode)))
    (eikonal.editor.base:set-buffer-mode
     buffer eikonal.editor.chat:chats-mode nil)
    (setf (eikonal.base:buffer-local-value buffer :chats-heading-lines)
          '(0 2 4))
    (let ((frame (eikonal.editor.surface:open-document-session
                  session :title "cursor chats")))
      (unwind-protect
           (progn
             (check "chats frame/session 就绪" (wait-session frame))
             (let* ((pane (frame-pane frame))
                    (session (eikonal.editor.surface:document-surface-session pane))
                    (document (eikonal.base:session-document session)))
               (labels ((line ()
                          (nth-value 0
                                     (eikonal.base:document-position-line-column
                                      document
                                      (eikonal.editor.surface:document-surface-caret
                                       pane)))))
                 (eikonal.base:session-set-caret
                  session (eikonal.base:document-line-column-position document 0 0))
                 (eikonal.editor.surface:document-surface-move
                  pane :heading :next)
                 (check "chats ↓ 跳过子行走标题" (= 2 (line))
                        (format nil "line ~d" (line)))
                 (eikonal.editor.surface:document-surface-move
                  pane :heading :next)
                 (check "chats ↓ 再下一条标题" (= 4 (line))
                        (format nil "line ~d" (line)))
                 (eikonal.editor.surface:document-surface-move
                  pane :heading :previous)
                 (check "chats ↑ 上一条标题" (= 2 (line))
                        (format nil "line ~d" (line))))))
        (close-frame frame)))))

(probe-block-caret)
(probe-dired)
(probe-chats)

(format t "~&@@@ 光标移动探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CURSOR-MOTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CURSOR-MOTION-FAILED~%") (uiop:quit 1)))
