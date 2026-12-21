;;; 光标移动一致性探针（2026-12-06）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-cursor-motion.lisp
;;;
;;; 覆盖的行为：
;;;   1. 块内 C-a/C-e/C-k/复制（path 位置，不再折成块首/整块）；
;;;   2. 方向键/词移动走统一 kernel（character / display-line / word）；
;;;   3. dired 的 ↑/↓ = :entry（一次一条，行移动按 columns）；
;;;   4. chats 的 ↑/↓ = :heading（按 document 行，不把源行号当显示行）；
;;;   5. FM1.7.1：M-f/M-b/M-e/M-a/C-down/C-up 与 M-d/M-x 删词删段都落到
;;;      `EIKONAL.BUFFER:DOCUMENT-MOTION`（document-cursor 不再有 GUI 单位方法）。
;;;
;;; 这是手动探针，不是门禁；失败只说明这些已知行为回归。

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
                        ;; 2026-12-11：用 goto-position（规范拼法 + 刷新 + 清亲和），
                        ;; 不再直接写 session 再手动作废版面。
                        (eikonal.editor.surface:document-surface-goto-position
                         pane (eikonal.document:make-document-position-path
                               path offset)))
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
               ;; CM3/S1：run 末尾的规范拼法是下一个缝隙（(1 2)3 -> (1 3)0）；
               ;; 同一个缝隙，旧拼法不再存进 view state。
               (check "块内 C-e 落在本折行尾" (at #(1 3) 0)
                      (format nil "~a" (caret)))
               ;; 顶层块起点的左右：进块第一折 / 前一个文本末尾，不跳过整块。
               (goto #(1) 0)
               (eikonal.editor.surface:document-surface-move-caret pane :right)
               ;; 块起点折叠后就是第一叶缝隙 (1 0)0；右键按字符走，落在 (1 0)1。
               (check "块起点右移进块" (at #(1 0) 1) (format nil "~a" (caret)))
               (goto #(1) 0)
               (eikonal.editor.surface:document-surface-move-caret pane :left)
               ;; 块起点缝隙 = 前一段 run 末尾；左移一个字符是 (0)5。
               (check "块起点左移回前文本末尾" (at #(0) 5)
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
                 ;; 已知限制：块内**硬换行**（不是软折行）不跨行拼接；
                 ;; 嵌套 line-break 上 C-k 宁可不动，也不算出覆盖整块的 range
                 ;; （见 COM-DOCUMENT-EDITOR-KILL-LINE 的 nested-p 分支）。
                 (check "块内硬换行 C-k 不跨行（已知限制）"
                        (equal (format nil "beforea~%defafter") (text))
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
                          (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                                 (node (eikonal.document:document-position-index caret))
                                 (offset (eikonal.document:document-position-offset caret))
                                 (entry (eikonal.editor.base::dired-entry-at-position
                                         dired node offset)))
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
                 (eikonal.editor.surface:document-surface-goto-position
                  pane (eikonal.base:document-line-column-position document 0 0))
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

;;; ---------------------------------------------------------------------------
;;; 4. 块内软换行边界：按 ↓ 要换侧，再按一次要往下走（2026-12-08）
;;; ---------------------------------------------------------------------------
;;;
;;; 块里一折走完、下一折从**同一个偏移**开始时，那个偏移是「一个位置两种画法」：默认
;;; 画在上一折行尾，:NEXT 画在下一折行首。往下走正好落在它上面时位置没变 —— 不改侧
;;; 光标就还画在上一折行尾，屏幕上什么都没动，再按一次又算回同一个位置（用户报「光标
;;; 到换行的位置按下无法移动」，trace 里连按 35 次全部返回同一个位置）。

(defun wrap-block-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-block
                 :quote
                 (list (eikonal.document:make-text-run
                        (with-output-to-string (stream)
                          (dotimes (i 120)
                            (format stream "汉字~2,'0d" i))))))
                (eikonal.document:make-text-run "after"))))

(defun probe-block-wrap-boundary ()
  (let* ((session (eikonal.base:make-document-session
                   (wrap-block-document) :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "cursor block wrap")))
    (unwind-protect
         (progn
           (check "块内换行 frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane))
                  (layout (eikonal.editor.surface::document-surface-layout pane))
                  (text-length (length (eikonal.document:document-plain-text
                                        (eikonal.base:session-document session)))))
             (labels ((caret ()
                        (eikonal.editor.surface:document-surface-caret pane))
                      (side ()
                        (eikonal.editor.surface::document-surface-caret-affinity pane))
                      (row-y (offset)
                        ;; 2026-12-11：LAYOUT-PATH-CARET 已随 CM3 删除；按位置问
                        ;; stop geometry（同一个行选择入口）。
                        (nth-value 1
                                   (eikonal.typesetting:layout-stop-geometry
                                    layout
                                    (eikonal.document:make-document-position-path
                                     #(1 0) offset))))
                      (same-place-p (a b)
                        (and (equalp (eikonal.document:document-position-path a)
                                     (eikonal.document:document-position-path b))
                             (= (eikonal.document:document-position-offset a)
                                (eikonal.document:document-position-offset b))))
                      (goto (offset)
                        (eikonal.editor.surface:document-surface-goto-position
                         pane
                         (eikonal.document:make-document-position-path #(1 0) offset))))
               (let ((top (row-y 0))
                     (boundary nil))
                 (loop for offset from 1 below text-length
                       for y = (row-y offset)
                       when (and y top (/= y top))
                         do (setf boundary offset)
                            (return))
                 (check "块内确实折了行（找得到换行边界）"
                        (and boundary (plusp boundary))
                        (format nil "boundary=~a top=~a" boundary top))
                 (when boundary
                   ;; 不变量：按 ↓ 之后**要么位置变了、要么换到了下一折行首**（:NEXT）。
                   ;; 只换侧不改位置时肉眼就是「往下走一行」，同样算走动了。
                   (goto boundary)
                   (let ((before (caret)))
                     (eikonal.editor.surface:document-surface-move-caret pane :down)
                     (check "块内边界按 ↓ 走到下一折（或换侧）"
                            (or (not (same-place-p before (caret)))
                                (eq (side) :next))
                            (format nil "~a -> ~a side=~a"
                                    before (caret) (side))))
                   ;; 再按一次必须继续往下，不能又算回原处。
                   (let ((before (caret)))
                     (eikonal.editor.surface:document-surface-move-caret pane :down)
                     (check "块内边界再按一次 ↓ 真的往下走"
                            (not (same-place-p before (caret)))
                            (format nil "~a -> ~a" before (caret)))))))))
      (close-frame frame))))


;;; ---------------------------------------------------------------------------
;;; 5. 块外按 ↓ 进入块 + 块内折行连按不原地（2026-12-08 复查）
;;; ---------------------------------------------------------------------------
;;;
;;; 块在顶层行表里只有一行；目标列落在块左缩进外时以前会整块跳过，探针 y 贴着行顶
;;; 又可能落到块中间。这里只断言两件事：从块上方的文本按 ↓ 第一次就进块；进去之后
;;; 连按 ↓ 每次都换位置或换侧（不能 35 次同一个结果）。

(defun probe-block-entry ()
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "before")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run
                                         (with-output-to-string (stream)
                                           (dotimes (i 80)
                                             (format stream "汉字~2,'0d" i))))))
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "after"))))
         (frame (eikonal.editor.surface:open-document-session
                 (eikonal.base:make-document-session document :backend :tree)
                 :title "cursor block entry")))
    (unwind-protect
         (progn
           (check "块外进入 frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane)))
             (eikonal.editor.surface:document-surface-goto-position
              pane (eikonal.document:make-document-position 0 6))
             (eikonal.editor.surface:document-surface-move-caret pane :down)
             (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
               (check "块外按 ↓ 进入块（不跳过整块）"
                      (and (> (length (eikonal.document:document-position-path caret)) 1)
                           (= 2 (aref (eikonal.document:document-position-path caret) 0)))
                      (format nil "~a" caret)))
             (let ((stuck 0))
               (dotimes (i 5)
                 (let* ((before (eikonal.editor.surface:document-surface-caret pane))
                        (before-side
                          (eikonal.editor.surface:document-surface-caret-affinity pane)))
                   (eikonal.editor.surface:document-surface-move-caret pane :down)
                   (let ((after (eikonal.editor.surface:document-surface-caret pane))
                         (after-side
                           (eikonal.editor.surface:document-surface-caret-affinity pane)))
                     (when (and (equalp before after)
                                (eq before-side after-side))
                       (incf stuck)))))
               (check "块内折行连按 ↓ 不原地" (zerop stuck)
                      (format nil "stuck=~d" stuck)))
             ;; 从块下方按 ↑ 同样要进入块（落在最后一折），不能跳过整块。
             (eikonal.editor.surface:document-surface-goto-position
              pane (eikonal.document:make-document-position 4 0))
             ;; 块后还有一个硬换行节点：第一下 ↑ 到那一条，第二下才进块末折。
             (dotimes (i 2)
               (eikonal.editor.surface:document-surface-move-caret pane :up))
             (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
               (check "块下方按 ↑ 进入块（最后一折）"
                      (and (> (length (eikonal.document:document-position-path caret)) 1)
                           (= 2 (aref (eikonal.document:document-position-path caret) 0)))
                      (format nil "~a" caret)))))
      (close-frame frame))))


;;; ---------------------------------------------------------------------------
;;; 6. 表格里的 ↑/↓：相邻行同一列（2026-12-08 继续统一）
;;; ---------------------------------------------------------------------------

(defun probe-table-rows ()
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list
                    (eikonal.document:make-text-run "before")
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-block
                     :table
                     (list
                      (eikonal.document:make-block
                       :table-row
                       (list (eikonal.document:make-block
                              :table-cell (list (eikonal.document:make-text-run "a")))
                             (eikonal.document:make-block
                              :table-cell (list (eikonal.document:make-text-run "b")))))
                      (eikonal.document:make-block
                       :table-row
                       (list (eikonal.document:make-block
                              :table-cell (list (eikonal.document:make-text-run "c")))
                             (eikonal.document:make-block
                              :table-cell (list (eikonal.document:make-text-run "d")))))))
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run "after"))))
         (frame (eikonal.editor.surface:open-document-session
                 (eikonal.base:make-document-session document :backend :tree)
                 :title "cursor table rows")))
    (unwind-protect
         (progn
           (check "表格 ↑/↓ frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane)))
             (labels ((put (index offset)
                        ;; 2026-12-11：直接 session-set-caret 不刷新版面/亲和，
                        ;; 后面的 GUI 移动是在旧状态上算的；走 goto-position。
                        (eikonal.editor.surface:document-surface-goto-position
                         pane (eikonal.document:make-document-position index offset)))
                      (path () (eikonal.document:document-position-path
                                (eikonal.editor.surface:document-surface-caret pane)))
                      (down () (eikonal.editor.surface:document-surface-move-caret
                                pane :down))
                      (up () (eikonal.editor.surface:document-surface-move-caret
                              pane :up)))
               (put 0 6)
               (down)
               ;; 目标列来自上一行行尾（x 超过单元格宽），落在单元格右缘：
               ;; 偏移 1 = "a" 之后（goal column 语义）。
               (check "表格第一行第一格" (equalp #(2 0 0 1) (path))
                      (format nil "~a" (path)))
               (down)
               (check "表格 ↓ 到下一行同一列" (equalp #(2 1 0 1) (path))
                      (format nil "~a" (path)))
               (down)
               (check "表格末行再 ↓ 离开表格" (= 3 (aref (path) 0))
                      (format nil "~a" (path)))
               ;; 第二列：↓ 保持列号，而不是回到第一列。
               (eikonal.editor.surface:document-surface-goto-position
                pane (eikonal.document:make-document-position-path #(2 0 1 0) 0))
               (down)
               ;; 表格列之间没有间隙：col0 的右缘与 col1 的左缘同 x，命中归前
               ;; 一格（见 documentation/caret.md §7 的零宽边界）。这里记录
               ;; 现行行为，改用与 col1 起始同 x 的 col0 末端。
               (check "表格 ↓ 保持列号（零宽边界归前一格）"
                      (equalp #(2 1 0 1) (path))
                      (format nil "~a" (path)))
               (put 4 0)
               ;; 表格后有一个硬换行节点：第一下 ↑ 到它，第二下才进表格末行。
               (up)
               (up)
               (check "表格下方 ↑ 进入末行" (equalp #(2 1 0 0) (path))
                      (format nil "~a" (path))))))
      (close-frame frame))))


;;; ---------------------------------------------------------------------------
;;; 7. 点击：每一行行首的像素点回去 = 原位置（2026-12-08 点击统一到 apply-caret）
;;; ---------------------------------------------------------------------------

(defun probe-click-roundtrip ()
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list
                    (eikonal.document:make-text-run "alpha beta gamma")
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run
                     (with-output-to-string (stream)
                       (dotimes (i 40)
                         (format stream "汉字~2,'0d" i))))
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run "tail"))))
         (session (eikonal.base:make-document-session document :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "cursor click")))
    (unwind-protect
         (progn
           (check "点击 roundtrip frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane))
                  (layout (eikonal.editor.surface:document-surface-layout pane))
                  (state (eikonal.base:session-view-state session)))
             (labels ((caret () (eikonal.editor.surface:document-surface-caret pane))
                      (pos= (a b)
                        (and (equalp (eikonal.document:document-position-path a)
                                     (eikonal.document:document-position-path b))
                             (= (eikonal.document:document-position-offset a)
                                (eikonal.document:document-position-offset b)))))
               (let ((bad 0))
                 (dotimes (i (length (eikonal.typesetting:layout-lines layout)))
                   (let ((line (aref (eikonal.typesetting:layout-lines layout) i)))
                     ;; 2026-12-11：LAYOUT-POSITION-AT 已随 CM3 删除；用
                     ;; LAYOUT-GAP-AT-PIXEL（同一个命中入口），再折成规范缝隙。
                     (let ((hit (eikonal.typesetting:layout-gap-at-pixel
                                 layout (eikonal.typesetting:box-x line)
                                 (+ (eikonal.typesetting:line-box-y line)
                                    (/ (eikonal.typesetting:box-height line) 2)))))
                       (when hit
                         (let* ((raw (if (consp hit) (second hit) hit))
                                (position (eikonal.document:document-position-canonical
                                           document raw)))
                           ;; 2026-12-11：走公开的 goto-position（set-caret + 规范化 +
                           ;; 整块刷新），直接 set-caret 留下的历史/记录不完整，
                           ;; 点击路径会在 CLIM 记录树上撞到 NIL child。
                           (eikonal.editor.surface:document-surface-goto-position
                            pane position)
                           (multiple-value-bind (x y ascent)
                               (eikonal.editor.surface:document-surface-caret-pixels
                                pane layout
                                (eikonal.document:document-position-index position)
                                (eikonal.document:document-position-offset position)
                                nil position)
                             (eikonal.editor.surface:document-surface-click
                              pane x
                              (eikonal.editor.surface:document-surface-content-y->pane-y
                               (+ y (/ ascent 2))
                               (eikonal.base:view-state-scroll state)))
                             (unless (pos= (caret) position)
                               (incf bad))))))))
                 (check "每一行行首点击回到原位置" (zerop bad)
                        (format nil "bad=~d" bad))))))
      (close-frame frame))))

;;; ---------------------------------------------------------------------------
;;; 8. FM1.7.1：单位命令与删词/删段都走 document-motion
;;; ---------------------------------------------------------------------------

(defun unit-motion-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "alpha beta. gamma delta")
                (eikonal.document:make-line-break)
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "second para! end"))))

(defun unit-motion-position (index offset)
  (eikonal.document:make-document-position index offset))

(defun probe-unit-commands ()
  (labels ((open-unit-frame (title &key (kind :tree))
             (let* ((session
                      (ecase kind
                        (:tree
                         (eikonal.base:make-document-session
                          (unit-motion-document) :backend :tree))
                        (:buffer
                         (eikonal.base:make-buffer-document-session
                          (eikonal.buffer:make-text-buffer-from-string
                           "alpha beta. gamma delta

second para! end")))))
                    (frame (eikonal.editor.surface:open-document-session
                            session :title title)))
               (wait-session frame)
               (ignore-errors (eikonal.editor.surface:focus-frame-on frame :editor))
               (values frame (frame-pane frame))))
           (caret (pane) (eikonal.editor.surface:document-surface-caret pane))
           (goto (pane position)
             (eikonal.editor.surface:document-surface-goto-position pane position))
           (same (document a b)
             (and a b (not (null (eikonal.document:position= a b)))))
           (expected (document start unit direction)
             (eikonal.buffer:document-position-move document start unit direction))
           (flat-range (document range)
             (values (eikonal.editor.surface:document-surface-flat-position
                      document (eikonal.document:document-range-start range))
                     (eikonal.editor.surface:document-surface-flat-position
                      document (eikonal.document:document-range-end range))))
           (expected-text (text start end)
             (let ((start (max 0 (min start (length text))))
                   (end (max 0 (min end (length text)))))
               (concatenate 'string (subseq text 0 start) (subseq text end)))))
    ;; 8.1 静态：document-cursor 的单位方法只剩 document-motion 的 (unit t)。
    (let* ((document (unit-motion-document))
           (cursor (eikonal.buffer:make-document-cursor
                    document (unit-motion-position 0 0))))
      (dolist (unit (list eikonal.text.editing:word eikonal.text.editing:sentence
                          eikonal.text.editing:paragraph eikonal.text.editing:buffer
                          eikonal.text.editing:semi-buffer))
        (let* ((methods (compute-applicable-methods
                         #'eikonal.text.editing:move (list cursor unit :forward)))
               (unit-classes (mapcar (lambda (method)
                                       (second (sb-mop:method-specializers method)))
                                     methods)))
          (check (format nil "~a 单位的 document-cursor 方法只有 document-motion"
                         unit)
                 (and (= 1 (length methods)) (eq (find-class t) (first unit-classes)))
                 (format nil "methods=~d specializers=~s"
                         (length methods) unit-classes)))))
    ;; 8.2 M-f / M-b 与 document-motion 的 :word 同目标。
    (multiple-value-bind (frame pane) (open-unit-frame "unit word")
      (unwind-protect
           (let* ((session (eikonal.editor.surface:document-surface-session pane))
                  (document (eikonal.base:session-document session))
                  (start (unit-motion-position 0 0)))
             (goto pane start)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.surface::com-motion-word-forward))
             (check "M-f 与 document-motion :word 同目标"
                    (same document (caret pane) (expected document start eikonal.text.editing:word :forward))
                    (format nil "caret=~a" (caret pane)))
             (let ((from (unit-motion-position 0 23)))
               (goto pane from)
               (let ((eikonal.clim:*application-frame* frame))
                 (eikonal.editor.surface::com-motion-word-backward))
               (check "M-b 与 document-motion :word 同目标"
                      (same document (caret pane) (expected document from eikonal.text.editing:word :backward))
                      (format nil "caret=~a" (caret pane)))))
        (close-frame frame)))
    ;; 8.3 M-e / M-a 与 :sentence 同目标。
    ;; 句命令挂在 motion-table（help/completion 等纯缓冲区面板），所以用
    ;; buffer-backed session：com-move 是 M-e/M-a 的底命令。
    (multiple-value-bind (frame pane) (open-unit-frame "unit sentence" :kind :buffer)
      (unwind-protect
           (let* ((session (eikonal.editor.surface:document-surface-session pane))
                  (document (eikonal.base:session-document session))
                  (buffer (eikonal.editor.base:buffer-of-pane pane))
                  (start (unit-motion-position 0 0)))
             (goto pane start)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-move
                :buffer buffer :unit eikonal.text.editing:sentence
                :direction :forward))
             (check "M-e 与 document-motion :sentence 同目标"
                    (same document
                          (caret pane)
                          (expected document start eikonal.text.editing:sentence :forward))
                    (format nil "caret=~a" (caret pane)))
             (let ((from (unit-motion-position 0 23)))
               (goto pane from)
               (let ((eikonal.clim:*application-frame* frame))
                 (eikonal.editor.base::com-move
                  :buffer buffer :unit eikonal.text.editing:sentence
                  :direction :backward))
               (check "M-a 与 document-motion :sentence 同目标"
                      (same document
                            (caret pane)
                            (expected document from eikonal.text.editing:sentence :backward))
                      (format nil "caret=~a" (caret pane)))))
        (close-frame frame)))
    ;; 8.4 C-down / C-up（surface 的段落命令）与 :paragraph 同目标。
    (multiple-value-bind (frame pane) (open-unit-frame "unit paragraph")
      (unwind-protect
           (let* ((session (eikonal.editor.surface:document-surface-session pane))
                  (document (eikonal.base:session-document session))
                  (start (unit-motion-position 0 5)))
             (goto pane start)
             (eikonal.editor.surface:document-surface-move-by-paragraph pane :forward)
             (check "C-down 与 document-motion :paragraph 同目标"
                    (same document (caret pane) (expected document start eikonal.text.editing:paragraph :forward))
                    (format nil "caret=~a" (caret pane)))
             (let ((from (caret pane)))
               (eikonal.editor.surface:document-surface-move-by-paragraph pane :backward)
               (check "C-up 与 document-motion :paragraph 同目标"
                      (same document (caret pane) (expected document from eikonal.text.editing:paragraph :backward))
                      (format nil "caret=~a" (caret pane)))))
        (close-frame frame)))
    ;; 8.5 M-d：删掉的区间就是 document-position-range :word。
    (multiple-value-bind (frame pane) (open-unit-frame "unit kill word" :kind :buffer)
      (unwind-protect
           (let* ((session (eikonal.editor.surface:document-surface-session pane))
                  (document (eikonal.base:session-document session))
                  (text (eikonal.document:document-plain-text document))
                  (start (unit-motion-position 0 0))
                  (range (eikonal.buffer:document-position-range
                          document start eikonal.text.editing:word :forward))
                  (expected nil))
             (multiple-value-bind (from to) (flat-range document range)
               (setf expected (expected-text text from to)))
             (goto pane start)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.surface:com-document-editor-kill-word))
             (check "M-d 删词区间 = document-position-range :word"
                    (equal expected
                           (eikonal.document:document-plain-text
                            (eikonal.base:session-document session)))
                    (format nil "~s" (eikonal.document:document-plain-text
                                      (eikonal.base:session-document session))))
             (check "M-d 后 caret 仍在词首"
                    (same document (caret pane) start)
                    (format nil "caret=~a" (caret pane))))
        (close-frame frame)))
    ;; 8.6 M-x 删段：删掉的区间就是 document-position-range :paragraph。
    (multiple-value-bind (frame pane) (open-unit-frame "unit kill paragraph" :kind :buffer)
      (unwind-protect
           (let* ((session (eikonal.editor.surface:document-surface-session pane))
                  (document (eikonal.base:session-document session))
                  (text (eikonal.document:document-plain-text document))
                  (start (unit-motion-position 0 0))
                  (range (eikonal.buffer:document-position-range
                          document start eikonal.text.editing:paragraph :forward))
                  (buffer (eikonal.editor.base:buffer-of-pane pane))
                  (expected nil))
             (multiple-value-bind (from to) (flat-range document range)
               (setf expected (expected-text text from to)))
             (goto pane start)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-delete
                :buffer buffer :unit eikonal.text.editing:paragraph
                :direction :forward :kill t))
             (check "删段区间 = document-position-range :paragraph"
                    (equal expected
                           (eikonal.document:document-plain-text
                            (eikonal.base:session-document session)))
                    (format nil "~s" (eikonal.document:document-plain-text
                                      (eikonal.base:session-document session)))))
        (close-frame frame)))))

(probe-block-caret)
(probe-dired)
(probe-chats)
(probe-block-wrap-boundary)
(probe-block-entry)
(probe-table-rows)
(probe-click-roundtrip)
(probe-unit-commands)

(format t "~&@@@ 光标移动探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CURSOR-MOTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CURSOR-MOTION-FAILED~%") (uiop:quit 1)))
