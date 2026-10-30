;;; 聊天窗格的光标 / 选区 / 折叠 / 滚动 / 会话刷新。
;;;
;;; 从 CHAT.LISP 按 `;;; ---` 边界拆出：这些函数只操作已经建好的
;;; CHAT-TRANSCRIPT-BUFFER-PANE 与视图，不参与面板/输入框的构建，所以放在
;;; CHAT.LISP 之后加载。CHAT.LISP 里仍有少量绘制方法引用这里的
;;; CHAT-DOCUMENT-DRAW-CARET / CHAT-DOCUMENT-FAST-CARET-MOVE；运行时它们都已加载。
;;;
;;; 不要把它并回 CHAT.LISP：那个文件已经 2k+ 行，面板构建、绘制、折叠状态、
;;; 光标坐标混在一起很难读。
(cl:in-package #:eikonal.editor.base)

(defparameter +chat-transcript-selection-ink+ (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "缓冲区窗格选区的底色（浅蓝，和用户消息的填充区分开：这里是不透明的一层，画在字下面）。")

(defun chat-transcript-selection-ink ()
  "聊天选区底色：优先主题的 `region' face。"
  (or (ignore-errors (theme:face-ink :region :background nil))
      +chat-transcript-selection-ink+))

(defstruct (chat-transcript-buffer-view
             (:constructor %make-chat-transcript-buffer-view))
  text lines intervals fold-lines line-intervals
  ;; 与 LINES 平行的样式数据：每一行一串 run（:START/:END/:TEXT/:STYLE/:INK/:KIND）
  ;; 与一份行级元数据（:MESSAGE/:FOLD-ITEM/:ICON/:ALIGN/:CARD/:TABLE ...）。新窗格
  ;; 这一层先把 Markdown、代码卡、表格、用户气泡、折叠灰排好，再按页画。
  line-runs line-meta line-lines)

(defun chat-transcript-buffer-redraw (frame pane)
  "重画缓冲区窗格；它还没挂到窗口上时（离屏测试 / 刚造出来）什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun chat-transcript-buffer-shown-p (frame)
  "FRAME 的聊天转录区是否挂在窗口上（surface 或过渡期旧窗格）。"
  (or (and (typep frame 'eikonal)
           (frame-chat-transcript-surface-active-p frame)
           (frame-chat-transcript-surface-pane frame))
      (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
        (and pane (eikonal.clim:sheet-grafted-p pane)))))

(defun chat-transcript-buffer-focus (frame)
  "把焦点交给对话面板；还没有字符光标时落在最后一条有文字的消息末尾。

焦点沿用面板的 `FRAME-CHAT-TRANSCRIPT-ACTIVE` 开关：GUI 的
`FIND-APPLICABLE-COMMAND-TABLE` 看到它就把按键交给 `CHAT-TRANSCRIPT-TABLE`，输入框/编辑区的
光标也会在这一帧重画时灭掉（见 GUI 的 CARET-SHOWN-P）。"
  (when (typep frame 'eikonal)
    ;; 面板被 Escape 收起来时，先把聊天列放回来，否则焦点标记指向一块看不见的窗格。
    (unless (frame-chat-visible-p frame)
      (set-chat-visible frame t))
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) t)
    (when (frame-chat-transcript-surface-active-p frame)
      (let ((pane (frame-chat-transcript-surface-pane frame)))
        (when pane
          (document-surface-ensure-caret-visible pane)
          (eikonal.clim:redisplay-frame-panes frame :force-p t)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
      (return-from chat-transcript-buffer-focus t))
    (let ((pane (frame-chat-buffer-pane frame)))
      (when pane
        ;; 从命令/方向键**第一次**把焦点交给面板时也要先落一根字符光标，否则要等按下
        ;; 方向键或点到字上才看得见 —— 用户报的「聊天框应该允许光标进入」就是这一下。
        ;; 只有「没有任何选区/消息选择」时才补一个初始光标。点消息角色行走的是
        ;; 消息级选择：那里已经有一个 ANCHOR/POINT，再在这里补光标会把它扔到整段对话
        ;; 末尾（用户点一条消息后按方向键，会从最下面开始走）。
        (when (and (null (chat-transcript-document-caret pane))
                   (null (chat-transcript-document-point pane))
                   (null (chat-transcript-document-anchor pane)))
          (let ((boxes (chat-transcript-document-text-boxes pane)))
            (when boxes
              (let ((last-box (car (last boxes))))
                (setf (chat-transcript-document-caret pane)
                      (cons (first last-box) (third last-box))
                      (chat-transcript-document-caret-line pane)
                      (nth 7 last-box))))))
        ;; 整帧重画一次：输入框那根光标要灭；之后只动这一块。
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
      t)))

(defun chat-document-text-boxes-sorted (pane)
  (sort (copy-list (chat-transcript-document-text-boxes pane))
        (lambda (a b)
          (or (< (nth 7 a) (nth 7 b))
              (and (= (nth 7 a) (nth 7 b))
                   (< (third a) (third b)))))))

(defun chat-document-box-fold-p (box)
  "文字盒 BOX 是不是折叠摘要行。

折叠摘要不是消息正文：它没有字符偏移，表示成 `(INDEX -1 -1 ...)` 的零宽哨兵。
不要从 `NTH 8` 里找 META —— 文字盒的第 9 项是 CHUNK 字符串；消息盒的 META 在
`NTH 8`，两套列表曾经混过，折叠光标整个失效就是那次混用的结果。"
  (eql (second box) -1))

(defun chat-document-text-boxes-at-position (pane position)
  "所有满足 CARET 的 (消息下标 . 偏移) 的文字盒；偏移 -1 是折叠行。"
  (remove-if-not
   (lambda (box)
     (and (= (first box) (car position))
          (if (eql (cdr position) -1)
              (chat-document-box-fold-p box)
              ;; 正文 offset 0 与折叠哨兵 -1 必须互斥：折叠盒的 END 也是 -1，
              ;; 所以 `-1 <= 0 <= -1` 不成立；再显式排除一次，照顾旧数据。
              (and (not (chat-document-box-fold-p box))
                   (<= (second box) (cdr position) (third box))))))
   (chat-transcript-document-text-boxes pane)))

(defun chat-document-preferred-text-box (boxes position &optional line)
  "在 BOXES 里给 POSITION 选一个盒子。

LINE 是光标当前所在的屏幕行；给了就优先选那一行。没有行信息时优先选**不是行尾**的
那个盒子：折行 / 时间行的边界上，上一行末尾和下一行开头是同一个偏移，选错就会让光标
看起来停在上一行。"
  (or (and line
           (find-if (lambda (box) (eql (nth 7 box) line)) boxes))
      (find-if (lambda (box) (< (cdr position) (third box))) boxes)
      (first boxes)))

(defun chat-document-box-at-position (pane position &optional line)
  (chat-document-preferred-text-box
   (chat-document-text-boxes-at-position pane position)
   position line))

(defun chat-document-message-caret (pane index)
  "The first visible text position of message INDEX, as (VALUES POSITION LINE).

Clicking a message's role line or blank area selects the message but must not
send the character caret to the end of the transcript.  The first text box of
that message (a fold summary's -1 sentinel included) is where the next arrow
key should start."
  (let ((box (and pane
                  (integerp index)
                  (find index (chat-transcript-document-text-boxes pane)
                        :key #'first))))
    (when box
      (values (cons index (second box))
              (nth 7 box)))))

(defun chat-document-fallback-position (pane)
  "A caret to move from when the pane has none: the selected message's first
visible text box, else the first text box.  Returns (VALUES POSITION LINE)."
  (let* ((boxes (chat-document-text-boxes-sorted pane))
         (point (chat-transcript-document-point pane))
         (box (or (and (integerp point)
                       (find point boxes :key #'first))
                  (first boxes))))
    (when box
      (values (cons (first box) (second box))
              (nth 7 box)))))

(defun chat-document-normalize-caret (pane)
  "Re-anchor the pane's caret after the view was rebuilt.

DOCUMENT-CARET and DOCUMENT-CARET-LINE are a pair: the offset is durable, the
line is only a hint that disambiguates soft-wrap boundaries.  Folding, a pane
width change or a streaming live line changes the line numbers, so the old hint
may name a different row (or no row).  Resolve the offset against the current
boxes; if the focused message was folded/unfolded, move the caret to the visible
side instead of leaving it on a line that no longer exists."
  (let ((caret (chat-transcript-document-caret pane)))
    (when (and pane caret)
      (let* ((index (car caret))
             (line (chat-transcript-document-caret-line pane))
             (boxes (chat-document-text-boxes-at-position pane caret))
             (all (chat-transcript-document-text-boxes pane))
             (same (remove-if-not (lambda (box) (= (first box) index)) all))
             (fold-box (find-if #'chat-document-box-fold-p same)))
        (cond
          (boxes
           ;; The position still exists.  Keep the old row when it is one of the
           ;; candidates, otherwise prefer a non-end box (the same rule as clicks).
           (let ((box (chat-document-preferred-text-box boxes caret line)))
             (setf (chat-transcript-document-caret-line pane) (nth 7 box))
             caret))
          (fold-box
           ;; The body was collapsed: the only visible position is the summary.
           (setf (chat-transcript-document-caret pane) (cons index -1)
                 (chat-transcript-document-caret-line pane) (nth 7 fold-box))
           (chat-transcript-document-caret pane))
          (same
           ;; The summary was expanded: move into the first visible body box.
           (let ((box (first same)))
             (setf (chat-transcript-document-caret pane)
                   (cons index (second box))
                   (chat-transcript-document-caret-line pane) (nth 7 box))
             (chat-transcript-document-caret pane)))
          (t
           (multiple-value-bind (position fallback-line)
               (chat-document-fallback-position pane)
             (setf (chat-transcript-document-caret pane) position
                   (chat-transcript-document-caret-line pane) fallback-line)
             position)))))))

(defun chat-document-fold-item-at (pane index)
  "INDEX 是折叠摘要行时，返回 (:item 折叠项 :message 消息)；否则 NIL。"
  (and pane index
       (gethash index (chat-transcript-document-fold-items pane))))

(defun chat-document-box-x-at (pane box offset)
  "X of OFFSET inside BOX, measured with the runs actually drawn in that box."
  (destructuring-bind (index start end x y width height line text &optional link) box
    (declare (ignore index end y width height line link))
    (let* ((runs (gethash box (chat-transcript-document-text-box-runs pane)))
           (local (max 0 (min (- offset start) (length text)))))
      (+ x (chat-transcript-text-width pane text runs 0 local)))))

(defun chat-document-box-column-at-x (pane box x)
  "Nearest chunk-relative character boundary in BOX at pane X.

Clicking is the inverse of drawing: the box is measured run by run (bold, code,
CJK all have different advances), so `round (length * fraction)` puts the caret
on a character whose glyph was not under the pointer.  Binary-search the
measured prefix widths instead."
  (destructuring-bind (index start end box-x box-y width height line text &optional link) box
    (declare (ignore index start end box-y width height line link))
    (let* ((runs (gethash box (chat-transcript-document-text-box-runs pane)))
           (length (length text))
           (relative (- x box-x)))
      (cond
        ((<= relative 0) 0)
        ((>= relative (chat-transcript-text-width pane text runs)) length)
        (t
         (loop with low = 0
               with high = length
               while (< low high)
               for middle = (floor (+ low high) 2)
               do (if (< (chat-transcript-text-width pane text runs 0 middle)
                         relative)
                      (setf low (1+ middle))
                      (setf high middle))
               finally (let* ((right low)
                              (left (1- right))
                              (left-width (if (>= left 0)
                                              (chat-transcript-text-width
                                               pane text runs 0 left)
                                              0))
                              (right-width (chat-transcript-text-width
                                            pane text runs 0 right)))
                          (return
                            (if (and (>= left 0)
                                     (< (abs (- relative left-width))
                                        (abs (- relative right-width))))
                                left
                                right)))))))))

(defun chat-document-reveal-caret (pane)
  "把 document 滚动到光标所在行看得见的位置，并停止「跟随底部」。

方向键移动时调用：向上走过可视区上沿时页要跟着往上滚，向下走过下沿时跟着往下滚。
只在光标真的出界时挪，界内不抖。"
  (let* ((caret (chat-transcript-document-caret pane))
         (line (chat-transcript-document-caret-line pane))
         (box (and caret (chat-document-box-at-position pane caret line))))
    (when box
      (let* ((pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height pane)))
                              0))
             (content-height (chat-transcript-document-content-height pane))
             (limit (max 0 (- (+ content-height
                                 (* 2 +chat-transcript-vertical-margin+))
                              pane-height)))
             (scroll (max 0 (min limit (chat-transcript-document-scroll pane))))
             (top (fifth box))
             (bottom (+ top (seventh box)))
             (line-height (max 1 (round (seventh box))))
             ;; 触发器与滚动步长分开：贴到底/顶才滚，但一次挪 4 行，给后面的方向键
             ;; 留出快速路径的空间；否则每走一行都整页重画，就是「略卡顿」的来源。
             (trigger (max (* 2 line-height) (round (* pane-height 0.10))))
             (step (* 4 line-height)))
        ;; 光标方块左沿/上沿在窗格坐标里：screen = content + margin - scroll。
        (when (< (+ top +chat-transcript-vertical-margin+ (- scroll)) trigger)
          (setf scroll (max 0 (- (+ top +chat-transcript-vertical-margin+)
                                 trigger step))))
        (when (> (+ bottom +chat-transcript-vertical-margin+ (- scroll))
                 (- pane-height trigger))
          (setf scroll (max 0 (+ bottom +chat-transcript-vertical-margin+
                                 (- pane-height) trigger step))))
        (setf (chat-transcript-document-scroll pane) (max 0 (min limit scroll))
              (chat-transcript-document-follow-p pane) nil)))))

(defun chat-document-move-caret (frame direction &key extend)
  "Move the character caret in document space; EXTEND keeps a selection.

方向键按**屏幕行**走：`(消息下标 . 偏移)` 在折行 / 时间行的边界上可能相同（上一行
末尾就是下一行开头），所以另用 `CHAT-TRANSCRIPT-DOCUMENT-CARET-LINE` 记住当前行；
左右跨行也按文字盒的视觉顺序走，不按偏移比较。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-caret nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (chat-document-fallback-position pane)))
           (box (chat-document-box-at-position pane old hint))
           (line (or (and box (nth 7 box)) hint))
           (old-scroll (chat-transcript-document-scroll pane))
           (new old)
           (new-line line))
      (when box
        (ecase direction
          (:left
           (if (> (cdr old) (second box))
               (setf new (cons (first box) (1- (cdr old)))
                     new-line line)
               (let* ((position (position box boxes :test #'eq))
                      (previous (and position (plusp position)
                                     (nth (1- position) boxes))))
                 (when previous
                   (setf new (cons (first previous) (third previous))
                         new-line (nth 7 previous))))))
          (:right
           (if (< (cdr old) (third box))
               (setf new (cons (first box) (1+ (cdr old)))
                     new-line line)
               (let* ((position (position box boxes :test #'eq))
                      (next (and position
                                 (< (1+ position) (length boxes))
                                 (nth (1+ position) boxes))))
                 (when next
                   (setf new (cons (first next) (second next))
                         new-line (nth 7 next))))))
          ((:previous :next)
           (let* ((caret-x (chat-document-box-x-at pane box (cdr old)))
                  (candidates
                    (remove-if-not
                     (lambda (candidate)
                       (if (eq direction :previous)
                           (< (nth 7 candidate) line)
                           (> (nth 7 candidate) line)))
                     boxes)))
             (when candidates
               (let* ((target-line
                        (if (eq direction :previous)
                            (loop for candidate in candidates
                                  maximize (nth 7 candidate))
                            (loop for candidate in candidates
                                  minimize (nth 7 candidate))))
                      (row (remove-if-not
                            (lambda (candidate)
                              (= (nth 7 candidate) target-line))
                            candidates))
                      (nearest
                        (first (sort (copy-list row)
                                     (lambda (a b)
                                       (< (abs (- (nth 3 a) caret-x))
                                          (abs (- (nth 3 b) caret-x))))))))
                 (when nearest
                   (setf new (cons (first nearest) (second nearest))
                         new-line target-line)))))))
        (unless (and (equal old new)
                     (or (null new-line)
                         (eql new-line line)))
          (setf (chat-transcript-document-caret pane) new
                (chat-transcript-document-caret-line pane) new-line)
          (if (or extend (chat-transcript-document-mark pane))
              (unless (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) old))
              (setf (chat-transcript-document-mark pane) nil))
          (setf (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil)
          ;; 光标走出可视区就跟着滚（并停止跟随底部）；界内不动。
          (chat-document-reveal-caret pane)
          ;; 滚动没变、旧/新行都是普通正文时只重画那一行 + 新光标；否则整页重画。
          (unless (and (= old-scroll (chat-transcript-document-scroll pane))
                       (chat-document-fast-caret-move frame pane line old-scroll))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
          t)))))

(defun chat-document-word-char-p (character)
  (and (not (edit:whitespacep character))
       (not (edit:punctuationp character))))

(defun chat-document-move-paragraph (frame direction)
  "Move the character caret to the start of the next/previous message."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-paragraph nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (chat-document-fallback-position pane)))
           (box (chat-document-box-at-position pane old hint))
           (current-line (or (and box (nth 7 box)) hint))
           (index (car old))
           (new nil)
           (new-line nil))
      (ecase direction
        (:forward
         (let ((next (loop for candidate in boxes
                           when (> (first candidate) index)
                             minimize (first candidate))))
           (when next
             (let ((first-box (find-if (lambda (candidate)
                                         (= (first candidate) next))
                                       boxes)))
               (setf new (cons next (second first-box))
                     new-line (nth 7 first-box))))))
        (:backward
         (let ((start (second (find-if (lambda (candidate)
                                        (= (first candidate) index))
                                      boxes))))
           (if (> (cdr old) start)
               (setf new (cons index start)
                     new-line current-line)
               (let ((previous (loop for candidate in boxes
                                     when (< (first candidate) index)
                                       maximize (first candidate))))
                 (when previous
                   (let ((first-box (find-if
                                     (lambda (candidate)
                                       (= (first candidate) previous))
                                     boxes)))
                     (setf new (cons previous (second first-box))
                           new-line (nth 7 first-box)))))))))
      (when new
        (setf (chat-transcript-document-caret pane) new
              (chat-transcript-document-caret-line pane) new-line
              (chat-transcript-document-mark pane) nil
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-document-move-word (frame direction &key extend)
  "Move the character caret by one word forward/backward."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-word nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (chat-document-fallback-position pane)))
           (box (chat-document-box-at-position pane old hint))
           (current-line (or (and box (nth 7 box)) hint))
           (old-scroll (chat-transcript-document-scroll pane))
           (new old)
           (new-line current-line))
      (when box
        (if (chat-document-box-fold-p box)
            ;; 折叠摘要是合成行，不是消息正文：按词移动把它当一个原子，
            ;; 直接跳到相邻的非折叠文字盒，避免把摘要字符算进消息偏移。
            (let* ((line (nth 7 box))
                   (others (remove-if #'chat-document-box-fold-p boxes))
                   (neighbor (if (eq direction :forward)
                                 (find-if (lambda (candidate)
                                            (> (nth 7 candidate) line))
                                          others)
                                 (car (last (remove-if-not
                                             (lambda (candidate)
                                               (< (nth 7 candidate) line))
                                             others))))))
              (when neighbor
                (setf new (cons (first neighbor)
                                (if (eq direction :forward)
                                    (second neighbor)
                                    (third neighbor)))
                      new-line (nth 7 neighbor))))
            (let* ((start-index (position box boxes :test #'eq))
                   (text (nth 8 box))
                   (offset (- (cdr old) (second box))))
              (ecase direction
                (:forward
                 (loop for candidate in (remove-if #'chat-document-box-fold-p
                                                   (subseq boxes start-index))
                       for candidate-text = (nth 8 candidate)
                       for from = (if (eq candidate box) offset 0)
                       do (let ((position from))
                            (loop while (and (< position (length candidate-text))
                                             (not (chat-document-word-char-p
                                                   (char candidate-text position))))
                                  do (incf position))
                            (when (< position (length candidate-text))
                              (loop while (and (< position (length candidate-text))
                                               (chat-document-word-char-p
                                                (char candidate-text position)))
                                    do (incf position))
                              (setf new (cons (first candidate)
                                              (+ (second candidate) position))
                                    new-line (nth 7 candidate))
                              (return)))))
                (:backward
                 (loop for candidate in (reverse
                                         (remove-if #'chat-document-box-fold-p
                                                    (subseq boxes 0 (1+ start-index))))
                       for candidate-text = (nth 8 candidate)
                       for from = (if (eq candidate box) offset (length candidate-text))
                       do (let ((position from))
                            (loop while (and (plusp position)
                                             (not (chat-document-word-char-p
                                                   (char candidate-text (1- position)))))
                                  do (decf position))
                            (when (plusp position)
                              (loop while (and (plusp position)
                                               (chat-document-word-char-p
                                                (char candidate-text (1- position))))
                                    do (decf position))
                              (setf new (cons (first candidate)
                                              (+ (second candidate) position))
                                    new-line (nth 7 candidate))
                              (return))))))))
        (unless (and (equal old new)
                     (or (null new-line) (eql new-line current-line)))
          (setf (chat-transcript-document-caret pane) new
                (chat-transcript-document-caret-line pane) new-line)
          (if (or extend (chat-transcript-document-mark pane))
              (unless (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) old))
              (setf (chat-transcript-document-mark pane) nil))
          (setf (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil)
          ;; 光标走出可视区就跟着滚（并停止跟随底部）；界内不动。
          (chat-document-reveal-caret pane)
          ;; 滚动没变、旧/新行都是普通正文时只重画那一行 + 新光标；否则整页重画。
          (unless (and (= old-scroll (chat-transcript-document-scroll pane))
                       (chat-document-fast-caret-move frame pane current-line old-scroll))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
          t)))))

(defun chat-document-toggle-mark (frame)
  "Document-mode command: anchor a selection at the caret, or clear it.

C-SPC is intentionally unbound (Ctrl+Space switches input methods); use M-x
or Shift+arrows instead."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (existing (and pane (chat-transcript-document-caret pane))))
    (when pane
      (multiple-value-bind (fallback fallback-line)
          (chat-document-fallback-position pane)
        (let ((caret (or existing fallback)))
          (when caret
            (unless existing
              (setf (chat-transcript-document-caret pane) caret
                    (chat-transcript-document-caret-line pane) fallback-line))
            (if (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) nil)
                (setf (chat-transcript-document-mark pane) caret))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
            t))))))

(defun chat-document-select-all (frame)
  "Select the whole visible document text in document mode."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (when boxes
      (let ((first-box (first boxes))
            (last-box (car (last boxes))))
        (setf (chat-transcript-document-mark pane)
              (cons (first first-box) (second first-box))
              (chat-transcript-document-caret pane)
              (cons (first last-box) (third last-box))
              (chat-transcript-document-caret-line pane) (nth 7 last-box)
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-document-move-to-line-edge (frame edge)
  "Move the character caret to the start/end of the current visual line."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (caret (and pane (or (chat-transcript-document-caret pane)
                              (chat-document-fallback-position pane))))
         (box (and pane caret (chat-document-box-at-position
                               pane caret
                               (chat-transcript-document-caret-line pane)))))
    (when box
      (let* ((line (nth 7 box))
             (row (remove-if-not
                   (lambda (candidate)
                     (and (= (first candidate) (first box))
                          (= (nth 7 candidate) line)))
                   (chat-transcript-document-text-boxes pane)))
             (position
               (if (eq edge :start)
                   (cons (first box) (loop for candidate in row
                                           minimize (second candidate)))
                   (cons (first box) (loop for candidate in row
                                           maximize (third candidate))))))
        (setf (chat-transcript-document-caret pane) position
              (chat-transcript-document-caret-line pane) line
              (chat-transcript-document-mark pane) nil
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-transcript-buffer-move (frame direction &key extend)
  "移动面板光标；EXTEND 为真、或已设 mark 时选区跟着长。

方向是 :previous / :next / :left / :right。document 视图按**屏幕行**上下走、按字符
左右走；折行 / 时间行的边界上 `(消息下标 . 偏移)` 会撞车，所以另记屏幕行（见
CHAT-DOCUMENT-MOVE-CARET）。"
  (chat-document-move-caret frame direction :extend extend))

(defun chat-transcript-buffer-select-all (frame)
  "选中整份对话（document 视图的消息级选区）。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (when (and pane (chat-document-select-all frame))
      (return-from chat-transcript-buffer-select-all t))
    (let* ((session (frame-chat-session frame))
           (document (and session (eikonal.chat:chat-session-document session)))
           (count (and document
                       (length (eikonal.document:document-nodes document)))))
      (when (and pane count (plusp count))
        (setf (chat-transcript-document-anchor pane) 0
              (chat-transcript-document-point pane) (1- count))
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-transcript-document-selection-text (pane &optional session)
  "document 模式下选中消息的纯文本；没有选区时当前消息；都没有给 NIL。"
  (let* ((frame (and (null session) (eikonal.clim:pane-frame pane)))
         (session (or session
                      (and (typep frame 'eikonal) (frame-chat-session frame)))))
    (when session
      (let* ((document (eikonal.chat:chat-session-document session))
             (nodes (coerce (eikonal.document:document-nodes document) 'list))
             (range (or (chat-document-selection-range pane)
                        (let ((point (chat-transcript-document-point pane)))
                          (and point (cons point point))))))
        (when range
          (with-output-to-string (out)
            (loop for index from (car range) to (cdr range)
                  do (let ((node (nth index nodes)))
                       (when node
                         (write-string (eikonal.document:node-plain-text node) out)
                         (unless (= index (cdr range))
                           (write-string (format nil "~%~%") out)))))))))))

(defun chat-transcript-current-line-text (pane view line)
  (and view line
       (aref (chat-transcript-buffer-view-lines view)
             (max 0 (min line (1- (length (chat-transcript-buffer-view-lines
                                           view))))))))

(defun chat-transcript-buffer-copy (frame)
  "把选区（没有选区时当前消息）放进系统剪贴板。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (text (and pane
                    (or (chat-document-character-selection-text pane)
                        (chat-transcript-document-selection-text pane)))))
    (if (and text (plusp (length text)))
        (progn
          ;; 进全局 kill ring：C-c C-w 复制出来的正文随后可以在输入框或编辑区 C-y
          ;; 粘回去。环变化钩子顺手把它发布到系统剪贴板（见 DELETE-TABLE.LISP）。
          (base:kill-ring-push text)
          (mini:display-message "已复制 ~d 字。" (length text))
          t)
        (progn
          (mini:display-message "没有可复制的内容。")
          nil))))

(defun chat-transcript-buffer-item-key (item)
  "折叠项的稳定身份（过程串取第一条消息）。"
  (if (consp item) (first item) item))

(defun chat-transcript-buffer-item-line (view item)
  "ITEM（消息或过程串）在 VIEW 里的摘要行；找不到给 NIL。"
  (let ((key (chat-transcript-buffer-item-key item))
        (intervals (chat-transcript-buffer-view-intervals view)))
    (loop for interval across intervals
          for fold-item = (getf interval :fold-item)
          for message = (getf interval :message)
          when (or (and fold-item
                        (eq (chat-transcript-buffer-item-key fold-item) key))
                   (eq message key))
            return (getf interval :start-line))))

(defun chat-transcript-buffer-toggle-fold-at-point (frame)
  "Tab / 点击：翻光标所在行（或点中的消息）的折叠框；不是折叠行就什么也不做。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (caret (and pane (chat-transcript-document-caret pane)))
         (fold (and caret (chat-document-fold-item-at pane (car caret)))))
    (cond
      (fold
       (toggle-chat-fold-item (getf fold :item))
       (when (eikonal.clim:sheet-grafted-p pane)
         (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
       t)
      (t
       (let* ((session (frame-chat-session frame))
              (index (and pane (chat-transcript-document-point pane)))
              (message (and session (integerp index)
                            (nth index (eikonal.chat:chat-session-messages session)))))
         (when (and message (eikonal.chat:chat-message-default-fold-p message))
           (toggle-chat-message message)
           (when (eikonal.clim:sheet-grafted-p pane)
             (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
           t))))))

(defun chat-document-node-at-y (pane y)
  "Y（document 坐标系，从内容顶部算）落在哪个 message-node 的框里。"
  (let ((boxes (chat-transcript-document-boxes pane)))
    (find-if (lambda (box)
               (destructuring-bind (index node x box-y width height) box
                 (declare (ignore index node x width))
                 (and (<= box-y y) (< y (+ box-y height)))))
             boxes)))

(defun chat-document-node-at-pane-y (pane pane-y)
  "把窗格坐标 PANE-Y 换成 document 坐标，返回命中的消息节点下标。"
  (let ((box (chat-document-node-at-y
              pane
              (+ (- pane-y +chat-transcript-vertical-margin+)
                 (chat-transcript-document-scroll pane)))))
    (and box (first box))))

(defun chat-document-text-box-at (pane x y)
  "Text box under pane coordinates (X, Y); Y is document-space after scroll."
  (find-if (lambda (box)
             (destructuring-bind (index start end box-x box-y width height line text &optional link) box
               (declare (ignore index start end width line text link))
               (and (<= box-x x (+ box-x width))
                    (<= box-y y (+ box-y height)))))
           (chat-transcript-document-text-boxes pane)))

(defun chat-document-position-at (pane x y)
  "Pane coordinates -> (values (MESSAGE-INDEX . OFFSET) VISUAL-LINE), or NIL.

第二个值是该文字盒所在的屏幕行；点击/拖动要把它存进 DOCUMENT-CARET-LINE，
否则折行边界上的同一偏移分不清是上一行末尾还是下一行开头。"
  (let ((box (chat-document-text-box-at
              pane x
              (+ (- y +chat-transcript-vertical-margin+)
                 (chat-transcript-document-scroll pane)))))
    (when box
      (destructuring-bind (index start end box-x box-y width height line text
                           &optional link)
          box
        (declare (ignore end box-y height link))
        (if (chat-document-box-fold-p box)
            (values (cons index -1) line)
            (let ((char (chat-document-box-column-at-x pane box x)))
              (values (cons index (+ start char)) line)))))))

(defun chat-document-position< (first second)
  (or (< (car first) (car second))
      (and (= (car first) (car second))
           (< (cdr first) (cdr second)))))

(defun chat-document-character-selection-text (pane)
  "Text between DOCUMENT-MARK and DOCUMENT-CARET, or NIL."
  (let ((mark (chat-transcript-document-mark pane))
        (caret (chat-transcript-document-caret pane)))
    (when (and mark caret (not (equal mark caret)))
      (let* ((start (if (chat-document-position< mark caret) mark caret))
             (end (if (chat-document-position< mark caret) caret mark))
             (boxes (sort (copy-list (chat-transcript-document-text-boxes pane))
                          (lambda (a b)
                            (or (< (first a) (first b))
                                (and (= (first a) (first b))
                                     (< (second a) (second b)))))))
             (previous-line nil)
             (previous-index nil)
             (result '()))
        (dolist (box boxes)
          (destructuring-bind (index start-offset end-offset x y width height line text &optional link) box
            (declare (ignore x y width height link))
            (when (and (not (chat-document-box-fold-p box))
                       (>= index (car start))
                       (<= index (car end)))
              (let* ((local-start (if (= index (car start))
                                       (max start-offset (cdr start))
                                       start-offset))
                     (local-end (if (= index (car end))
                                     (min end-offset (cdr end))
                                     end-offset)))
                (when (< local-start local-end)
                  (when (and result
                           (or (not (eql index previous-index))
                               (not (eql line previous-line))))
                    (push (string #\Newline) result))
                  (push (subseq text (- local-start start-offset)
                                (- local-end start-offset))
                        result)
                  (setf previous-line line
                        previous-index index))))))
        (when result
          (apply #'concatenate 'string (nreverse result)))))))

(defun chat-document-draw-character-selection (pane mark caret scroll)
  "Outline the text between MARK and CARET (both (INDEX . OFFSET))."
  (let ((start (if (chat-document-position< mark caret) mark caret))
        (end (if (chat-document-position< mark caret) caret mark)))
    (dolist (box (chat-transcript-document-text-boxes pane))
      (destructuring-bind (index box-start box-end x y width height line text &optional link) box
        (declare (ignore line text link))
        (when (and (not (chat-document-box-fold-p box))
                   (>= index (car start))
                   (<= index (car end)))
          (let* ((local-start (if (= index (car start))
                                  (max box-start (cdr start))
                                  box-start))
                 (local-end (if (= index (car end))
                                (min box-end (cdr end))
                                box-end)))
            (when (< local-start local-end)
              (let* ((runs (gethash box
                                   (chat-transcript-document-text-box-runs pane)))
                     (from (max 0 (min (- local-start box-start) (length text))))
                     (to (max 0 (min (- local-end box-start) (length text))))
                     (x1 (+ x (chat-transcript-text-width pane text runs 0 from)))
                     (x2 (+ x (chat-transcript-text-width pane text runs 0 to)))
                     (top (+ y (- +chat-transcript-vertical-margin+ scroll))))
                (eikonal.clim:draw-rectangle*
                 pane x1 top x2 (+ top height)
                 :ink (chat-transcript-selection-ink) :filled t)))))))))

(defun chat-document-caret-geometry (pane caret scroll)
  "document 字符光标的实心方块几何。

返回 (LEFT TOP RIGHT BOTTOM CHARACTER BASELINE STYLE)，光标不在可见文本盒里时给 NIL。
CARET 是 (消息下标 . 字符偏移)；SCROLL 是 document 像素滚动量。

几何和旧的分页视图保持一致：宽度按**这一个字**的实际排版步进量，行尾取一个空格宽；
上下各留一点边（10% / 5%），不是一根 1 像素竖线。"
  (let* ((line (chat-transcript-document-caret-line pane))
         (candidates (chat-document-text-boxes-at-position pane caret))
         (box (chat-document-preferred-text-box candidates caret line)))
    (when box
      (destructuring-bind (index box-start box-end x y width height line text
                           &optional link)
          box
        (declare (ignore index box-end line link))
        (let* ((runs (gethash box (chat-transcript-document-text-box-runs pane)))
               (offset (max 0 (min (- (cdr caret) box-start) (length text))))
               (style (or (chat-transcript-run-style-at runs offset)
                          *info-pane-text-style*))
               (ink (or (and runs (chat-transcript-run-ink-at runs offset))
                        eikonal.clim:+black+))
               (character (and (< offset (length text)) (char text offset)))
               ;; 点击/选区/光标都用同一套 run-aware 前缀宽度。以前这里按整盒宽度
               ;; 缩放，点击却按字符数比例，粗体、代码和汉字混排时两者对不上。
               (left (+ x (chat-transcript-text-width pane text runs 0 offset)))
               (cell (max 2 (round (chat-transcript-char-width
                                    pane (or character #\Space) style))))
               (screen-top (+ y (- +chat-transcript-vertical-margin+ scroll)))
               (top (+ screen-top (round (* height 0.10))))
               (bottom (+ screen-top height (- (round (* height 0.05)))))
               (baseline (+ screen-top
                            (or (ignore-errors
                                  (eikonal.clim:text-style-ascent style pane))
                                (round (* height 0.8))))))
          (list left top (+ left cell) bottom character baseline style ink))))))

(defun chat-document-visible-caret (frame pane)
  "聊天窗格该不该画自己的方块光标。

焦点在输入框/编辑区时，`FRAME-CHAT-TRANSCRIPT-ACTIVE` 是 NIL；面板只是被动视图，
再画一根方块就等于说「字会打到这里」。输入框那边的 `CARET-SHOWN-P` 已经按同一个
开关灭掉自己的光标，这里必须对称，否则 POST 之后两处各亮一根。"
  (and (typep frame 'eikonal)
       (frame-chat-transcript-active frame)
       (chat-transcript-document-caret pane)))

(defun chat-document-draw-caret (pane caret scroll)
  "画 document 的实心方块光标（与编辑区 / 输入框同一档大小与反白方式）。

画成一条输出记录（不只是直接画）：方向键移动时要能把它删掉、把旧格子底下的记录
重放回来 —— 见 CHAT-DOCUMENT-FAST-CARET-MOVE。"
  (let ((geometry (chat-document-caret-geometry pane caret scroll)))
    (when geometry
      (destructuring-bind (left top right bottom character baseline style ink) geometry
        (declare (ignore ink))
        (let ((record
                (eikonal.clim:with-output-to-output-record
                    (pane 'chat-transcript-cursor-record)
                  (eikonal.clim:draw-rectangle* pane left top right bottom
                                                :ink (chat-transcript-cursor-ink)
                                                :filled t)
                  (when character
                    (eikonal.clim:with-drawing-options
                        (pane :ink eikonal.clim:+white+ :text-style style)
                      (eikonal.clim:draw-text* pane (string character) left baseline))))))
          (eikonal.clim:stream-add-output-record pane record)
          (setf (chat-transcript-document-caret-drawn pane) geometry
                (chat-transcript-document-caret-record pane) record))))))

(defun chat-document-fast-caret-move (frame pane old-line old-scroll)
  "只动光标那一小格：删旧记录、重放旧格子、画新方块；不重放整页。

以前只放行「纯白背景的正文行」：碰到用户气泡、代码卡、折叠摘要、时间行就退回整页
重画。实测一页要 40ms 上下，思考时那口钟还在整页重画，方向键连按就是一顿一顿的
（用户 2026-10-26 报）。现在旧格子用 REPAINT-SHEET 重放：气泡/代码卡的底色记录与
正文的 run 记录都会按这一格裁剪着重画，所以任何行都只需要那一格。

返回 T 表示已经画完；NIL 表示需要调用方走整页重画。"
  (let ((new (chat-transcript-document-caret pane))
        (new-line (chat-transcript-document-caret-line pane))
        (scroll (chat-transcript-document-scroll pane))
        (old (chat-transcript-document-caret-drawn pane))
        (record (chat-transcript-document-caret-record pane)))
    (when (and (eikonal.clim:sheet-grafted-p pane)
               new new-line old-line old record
               (= old-scroll scroll)
               (null (frame-user-question frame))
               (null (chat-transcript-document-mark pane))
               (null (chat-transcript-document-anchor pane))
               (null (chat-transcript-document-point pane))
               (chat-document-caret-geometry pane new scroll))
      (let ((old-box (multiple-value-list
                      (eikonal.clim:bounding-rectangle* record))))
        (eikonal.clim:delete-output-record
         record (eikonal.clim:stream-output-history pane) nil)
        (setf (chat-transcript-document-caret-record pane) nil)
        ;; 先把反白方块擦回底色，再重放这一格（裁剪到格子里）：正文、气泡底色、
        ;; 代码卡边框都来自原来的记录，不需要知道这一行是什么。
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (eikonal.clim:draw-rectangle*
           pane (first old-box) (second old-box) (third old-box) (fourth old-box)
           :ink (or (ignore-errors (eikonal.clim:medium-background pane))
                    eikonal.clim:+white+)
           :filled t))
        (eikonal.clim:repaint-sheet
         pane
         (eikonal.clim:make-rectangle*
          (first old-box) (second old-box) (third old-box) (fourth old-box)))
        (chat-document-draw-caret pane new scroll)
        (eikonal.clim:stream-finish-output pane)
        t))))

(defun chat-document-selection-range (pane)
  "document 模式的消息下标区间 (START . END)，没有选区给 NIL。"
  (let ((anchor (chat-transcript-document-anchor pane))
        (point (chat-transcript-document-point pane)))
    (when (and anchor point)
      (cons (min anchor point) (max anchor point)))))

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，frame 造出来时就建好（见 GUI.LISP 的 frame 槽）。"
  (frame-chat-pane-lock frame))

(defmacro with-chat-pane-lock ((frame) &body body)
  "在 FRAME 的面板锁下运行 BODY。

对话区、状态行、问题选择框共用同一把不递归的锁；用这个宏把「拿哪把锁」收在一处，
调用点只写语义。锁**不递归**：持锁时不要再调会拿同一把锁的刷新函数。
"
  `(eikonal.clim.sys:with-lock-held ((chat-pane-lock ,frame))
     ,@body))

(defvar *chat-pane-drawing* nil
  "面板正在重画时绑成 T：避免重画路径里再触发一次状态行刷新。")

(defun chat-transcript-scrolled-up-p (frame)
  "读者是不是**翻在旧消息上**（不在最新一页）。"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (and pane (not (chat-transcript-document-follow-p pane)))))

(defun refresh-chat-buffer-pane (frame &key follow)
  "重画 FRAME 的聊天窗格；FOLLOW 为真时回到最新一页。

这块窗格不在 FRAME:WINDOWS 里（它不是编辑窗口），显示内容变了必须显式重画。
"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (when follow
        ;; 跟底：新消息来了要回到最新一页。滚轮往上翻过一次（或方向键把光标挪出
        ;; 可视区，见 CHAT-DOCUMENT-REVEAL-CARET）之后，新消息全长在屏幕下面，最后
        ;; 一行的顶上一两像素被窗格底边切着 —— 用户 2026-10-26 报的那条残线。
        (setf (chat-transcript-document-follow-p pane) t))
      (let ((*chat-pane-drawing* t))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
      ;; 顶上状态栏跟着这条会话走（身份 / 模式 / 回合状态）。
      (ignore-errors (refresh-ai-status-bar frame)))
    pane))

(defun refresh-chat-transcript (frame &key follow)
  "刷新聊天窗格与 `C-c C-f` 的纯文本镜像。

视图按会话指纹缓存，刷新一次只重排
变化了的那一页。FOLLOW 为真时回到最新一页。"
  (setf (frame-chat-refresh-queued frame) nil)
  (ignore-errors (maybe-enable-chat-transcript-surface frame))
  (when (fboundp 'update-chat-transcript-buffer)
    (update-chat-transcript-buffer frame))
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when pane
      (setf (chat-transcript-buffer-view pane) nil
            (chat-transcript-buffer-view-stamp pane) nil)
      (refresh-chat-buffer-pane frame :follow follow)))
  (ignore-errors (chat-transcript-surface-refresh frame))
  frame)

(defun refresh-chat-transcript-live (frame)
  "新内容到了：重画聊天窗格（保留 / 跟底由调用方决定）。"
  (refresh-chat-transcript frame))

(defun append-chat-transcript-message (frame message)
  "刚追加了一条消息：刷新聊天窗格并回到最新一页。"
  (declare (ignore message))
  (refresh-chat-buffer-pane frame :follow t))

;;; ---------------------------------------------------------------------------
;;; 实时思考 / 回答那一行：只重画它
;;; ---------------------------------------------------------------------------
;;;
;;; 模型每吐一片，实时行就变一次。以前这条路是「重建整个视图 + 整页重画」：长会话
;;; 一页要几十毫秒，思考时那口钟 0.25 秒来一次，方向键就没有不卡的时候（用户
;;; 2026-10-26 报）。现在视图只给它留一行**占位**，文字按会话当前正文单独画成一条
;;; **可删除的记录**；刷新 = 删记录、铺回这一行底色、再画一条新的。

(defun chat-document-live-text (pane session)
  "实时行现在要显示的整行文字（label + 正文最后一行）；没有实时正文给 NIL。"
  (let* ((answer (and session (eikonal.chat:chat-session-live-answer session)))
         (answer-p (and answer (plusp (length answer))))
         (text (and session
                    (if answer-p
                        answer
                        (eikonal.chat:chat-session-live-reasoning session)))))
    (when (and text (plusp (length text)))
      (format nil "~a · ~a"
              (if answer-p "回答（实时）" "思考（实时）")
              (or (ignore-errors (chat-live-reasoning-line pane text)) "")))))

(defun chat-document-fit-text (pane text width style)
  "把 TEXT 截到 WIDTH 像素以内，末尾补 `…`（实时行只占一个屏幕行）。"
  (let ((used 0)
        (end 0))
    (loop while (< end (length text))
          for char = (char text end)
          for char-width = (or (ignore-errors
                                (chat-transcript-char-width pane char style))
                               0)
          while (<= (+ used char-width) width)
          do (incf used char-width)
             (incf end))
    (if (< end (length text))
        (concatenate 'string (subseq text 0 end) "…")
        text)))

(defun chat-document-draw-live-line (pane box session)
  "把实时行直接画到 PANE 上（不进输出历史）；BOX 是视图里给它留的那一屏幕行。

**不造输出记录**：这一行每 0.25 秒就要变一次，记录删/加在树上出过一次 NIL entry
的问题（真窗口探针里崩在 DELETE-OUTPUT-RECORD 上）；直接画反而简单，下一次整页重画
或下一拍就把它补回来。"
  (let ((text (and box session (chat-document-live-text pane session))))
    (when (and text box)
      (let* ((left (nth 2 box))
             (top (nth 4 box))
             (bottom (nth 5 box))
             (ascent (nth 10 box))
             (meta (nth 8 box))
             (style *info-pane-text-style*)
             (ink (chat-fold-ink))
             (right (or (ignore-errors
                          (round (eikonal.clim:bounding-rectangle-width pane)))
                        0))
             (text (chat-document-fit-text pane text (max 1 (- right left)) style)))
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (let ((category (getf meta :icon)))
            (when category
              (chat-draw-category-icon
               pane category
               (+ +chat-transcript-side-margin+ (or (getf meta :icon-x) 0))
               (+ top (round (- (- bottom top) +chat-icon-box+) 2)))))
          (eikonal.clim:with-drawing-options (pane :ink ink :text-style style)
            (eikonal.clim:draw-text* pane text left (+ top ascent))))
        (setf (chat-transcript-document-live-box pane) box)
        t))))

(defun chat-document-repaint-live-line (frame pane)
  "只重画实时那一行；返回 T 表示不用整页重画（画了，或它在屏幕外）。

布局里还没有实时行、或它该消失了（实时正文清空）时给 NIL —— 调用方整页重画一次，
把这一行加进来 / 删掉。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (live (and session (chat-document-live-text pane session)))
         (present (chat-transcript-document-live-present-p pane)))
    (cond
      ((null live)
       (not present))
      ((not present) nil)
      (t
       (let ((box (chat-transcript-document-live-box pane)))
         (when box
           (let* ((top (nth 4 box))
                  (bottom (nth 5 box))
                  (right (or (ignore-errors
                               (round (eikonal.clim:bounding-rectangle-width pane)))
                             0)))
             (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
               (eikonal.clim:draw-rectangle*
                pane 0 top right bottom
                :ink (or (ignore-errors (eikonal.clim:medium-background pane))
                         eikonal.clim:+white+)
                :filled t))
             (if (chat-document-draw-live-line pane box session)
                 (progn (eikonal.clim:stream-finish-output pane) t)
                 nil)))
         t)))))

(defun refresh-live-reasoning (frame)
  "实时思考/回答行变了：只重画那一行（布局里还没有这一行时整页重画一次）。"
  (when (and (typep frame 'eikonal)
             (chat-transcript-buffer-shown-p frame))
    (let ((pane (frame-chat-buffer-pane frame)))
      (unless (chat-document-repaint-live-line frame pane)
        (refresh-chat-buffer-pane frame)))))

;;; ---------------------------------------------------------------------------
;;; 鼠标
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "左键：落光标（Shift 时从落点拉选区）；拖动开始选区；点折叠摘要翻框。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (pointer-x (eikonal.clim:pointer-event-x event))
         (pointer-y (eikonal.clim:pointer-event-y event))
         (shift (logtest (eikonal.clim:event-modifier-state event)
                         eikonal.clim.internals::+shift-key+)))
    (multiple-value-bind (position line)
        (chat-document-position-at pane pointer-x pointer-y)
      (when position
        (setf (chat-transcript-document-caret pane) position
              (chat-transcript-document-caret-line pane) line)
        (if shift
            (unless (chat-transcript-document-mark pane)
              (setf (chat-transcript-document-mark pane) position))
            (setf (chat-transcript-document-mark pane) position))
        (setf (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil
              (chat-transcript-buffer-dragging-p pane) t)
        (chat-transcript-buffer-focus frame)
        ;; 点折叠摘要行：光标落上去的同时翻框（和 Tab 一致，见 README）。拖选
        ;; 摘要行文字用 Shift，那一路不翻。
        (let ((fold (and (not shift)
                         (chat-document-fold-item-at pane (car position)))))
          (when fold
            (toggle-chat-fold-item (getf fold :item))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
        t)
      (let ((index (chat-document-node-at-pane-y pane pointer-y)))
        (cond
          ((null index)
           (setf (chat-transcript-document-anchor pane) nil
                 (chat-transcript-document-point pane) nil))
          (shift
           (unless (chat-transcript-document-anchor pane)
             (setf (chat-transcript-document-anchor pane) index))
           (setf (chat-transcript-document-point pane) index))
          (t
           (setf (chat-transcript-document-anchor pane) index
                 (chat-transcript-document-point pane) index)))
        ;; 点角色行/空白是消息级选择。字符光标落在**这条消息的第一个文字盒**上，
        ;; 而不是让 focus 把它补到整段对话末尾 —— 否则点完消息按方向键会从末尾走。
        (multiple-value-bind (position line)
            (chat-document-message-caret pane index)
          (setf (chat-transcript-document-mark pane) nil
                (chat-transcript-document-caret pane) position
                (chat-transcript-document-caret-line pane) line
                (chat-transcript-buffer-dragging-p pane) t))
        (chat-transcript-buffer-focus frame)
        t))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-motion-event))
  "按住左键拖：point 跟着鼠标走，选区从按下的那一格长出来。"
  (when (chat-transcript-buffer-dragging-p pane)
    (multiple-value-bind (position line)
        (chat-document-position-at
         pane
         (eikonal.clim:pointer-event-x event)
         (eikonal.clim:pointer-event-y event))
      (if position
          (setf (chat-transcript-document-caret pane) position
                (chat-transcript-document-caret-line pane) line)
          (let ((index (chat-document-node-at-pane-y
                        pane (eikonal.clim:pointer-event-y event))))
            (when index
              (setf (chat-transcript-document-point pane) index))))
      (eikonal.clim:redisplay-frame-pane (eikonal.clim:pane-frame pane)
                                         pane :force-p t))
    t))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-button-release-event))
  "松开左键：结束拖动。"
  (declare (ignore event))
  (setf (chat-transcript-buffer-dragging-p pane) nil)
  t)

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim.extensions:pointer-scroll-event))
  "滚轮：按像素滚；一格 45px。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (button (eikonal.clim:pointer-event-button event))
         (delta (cond ((= button eikonal.clim:+pointer-wheel-up+) -45)
                      ((= button eikonal.clim:+pointer-wheel-down+) 45)
                      (t 0))))
    (when (/= delta 0)
      (let* ((pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height pane)))
                              0))
             (limit (max 0 (- (+ (chat-transcript-document-content-height pane)
                                 (* 2 +chat-transcript-vertical-margin+))
                              pane-height)))
             (scroll (max 0 (min limit
                                 (+ (chat-transcript-document-scroll pane) delta)))))
        (setf (chat-transcript-document-scroll pane) scroll
              (chat-transcript-document-follow-p pane) (>= scroll limit))
        (refresh-chat-buffer-pane frame)))
    t))

(defun chat-scroll-transcript-to-bottom (frame)
  "把聊天面板回到最新一条（状态行 `↓` / M-x 命令共用）。

surface 在时滚到底并把光标放到文档末尾；否则退回旧窗格（删除旧窗格后这条分支消失）。"
  (when (typep frame 'eikonal)
    (let ((pane (frame-chat-transcript-surface-pane frame)))
      (if (and pane (document-surface-session pane))
          (let* ((session (document-surface-session pane))
                 (document (eikonal.base:session-document session)))
            (setf (eikonal.base:view-state-caret
                   (eikonal.base:session-view-state session))
                  (eikonal.document:document-end-position document)
                  (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
            (chat-transcript-surface-scroll-bottom pane)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
          (refresh-chat-buffer-pane frame :follow t)))
    (refresh-chat-status frame)))

(defun buffer-anchor (buffer)
  "BUFFER 这个标签页的 AI 锚点目录。

有 filepath 就按它是目录还是文件算（目录对象挂它自己，文件对象按继承规则找最靠根的
祖先会话）；没有 filepath 的临时缓冲区挂在进程当前目录下。"
  (let ((object (buffer-object buffer)))
    (if object
        (eikonal.chat:chat-anchor-for-path (base:object-path object) (base:object-kind object))
        (uiop:ensure-directory-pathname (uiop:getcwd)))))

(defun buffer-chat-session (buffer)
  "BUFFER 这个标签页的那条会话：按它的锚点目录取（同一个锚点共享同一条对话）。"
  (eikonal.chat:chat-session-for-anchor (buffer-anchor buffer)))

;;; 当前页面正文、输入框、读一行与发送：见 chat-input.lisp。
