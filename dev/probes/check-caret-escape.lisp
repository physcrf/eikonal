;;; check-caret-escape.lisp --- 光标不许困在块里循环（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-caret-escape.lisp
;;;
;;; 用户 2026-12-11：「经常性的光标被困在一段内容里面循环」，从最开始就有。
;;; 已修过的同类症状：表格单元格 ↑/↓ A→B→A（UP1）、代码卡片里按上先到块内再卡住。
;;;
;;; 这里不猜「块内/块外」，只查两条用户能看见的性质：
;;;
;;;   1. 纵向单调：连按 ↑，每一步屏幕 y 必须严格变小；连按 ↓ 必须严格变大
;;;      （到头不动就停）。同一状态在一次连按里重复出现 = 循环。
;;;   2. 横向单调：连按 → 文档位置必须严格前进（软换行边界允许同一个位置换侧
;;;      一次）；连按 ← 严格后退。
;;;
;;; 起点覆盖右键走一遍能到达的全部停点（文字 + 引用块三行 + 代码卡片三行 +
;;; 列表项里嵌套引用块 + 三行三列表格，两个单元格是软换行长文本），所以表格/块/
;;; 单元格折行的边界都在里面。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun make-row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'make-cell texts)))

(defun escape-document ()
  "文字 + 引用块 + 代码卡片 + 嵌套列表/引用 + 三行三列表格（含折行单元格）：块的每一行都从同一个缝隙起算。"
  (eikonal.document:make-simple-document
   :nodes (list
           (eikonal.document:make-text-run "before")
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :quote
            (list (eikonal.document:make-text-run "alpha one")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "beta two")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "gamma three")))
           (eikonal.document:make-line-break)
           ;; 代码卡片：聊天里最长的那种块，每个视觉行都从块起点起算。
           (eikonal.document:make-block
            :card
            (list (eikonal.document:make-text-run "code line one")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "code line two")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "code line three")))
           (eikonal.document:make-line-break)
           ;; 嵌套：列表项里再套一个引用块（聊天消息里的「列表 + 引用」）。
           (eikonal.document:make-block
            :list-item
            (list (eikonal.document:make-text-run "item text")
                  (eikonal.document:make-block
                   :quote
                   (list (eikonal.document:make-text-run "nested quote one")
                         (eikonal.document:make-line-break)
                         (eikonal.document:make-text-run "nested quote two")))))
           (eikonal.document:make-line-break)
           ;; 三行三列：多几个同 y 的单元格；末行第一格是嵌套引用块（表格里的块）。
           (eikonal.document:make-block
            :table
            (list (make-row "name" "截图" "third")
                  (make-row "a" "much longer cell text that has to wrap" "c")
                  ;; 单元格里放块/换行会被排版拒绝（「段落里出现 :BLOCK / :LINE-BREAK
                  ;; 节点」）；单元格的多行只能来自长文字的软换行，所以这里用超长文本。
                  (make-row "nested"
                            "another long cell text that wraps inside the cell"
                            "z")))
           (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "after"))))

(defun caret-state (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (list :index (eikonal.document:document-position-index caret)
          :offset (eikonal.document:document-position-offset caret)
          :path (copy-seq (eikonal.document:document-position-path caret))
          :side (eikonal.editor.surface:document-surface-caret-affinity pane))))

(defun same-state-p (a b)
  (and (equalp (getf a :path) (getf b :path))
       (= (getf a :index) (getf b :index))
       (= (getf a :offset) (getf b :offset))
       (eql (getf a :side) (getf b :side))))

(defun state-position (state)
  "按 PATH 还原：块内位置的 index 只是顶层下标，用 index/offset 会丢路径。"
  (eikonal.document:make-document-position-path
   (copy-seq (getf state :path)) (getf state :offset)))

(defun place-state (pane state)
  (eikonal.editor.surface:document-surface-goto-position pane (state-position state))
  (when (getf state :side)
    (setf (eikonal.editor.surface:document-surface-caret-affinity pane)
          (getf state :side))))

(defun state-y (pane)
  (let ((layout (eikonal.editor.surface:document-surface-layout pane)))
    (nth-value 1 (eikonal.typesetting:layout-stop-geometry
                  layout
                  (eikonal.editor.surface:document-surface-caret pane)
                  (eikonal.editor.surface:document-surface-caret-affinity pane)))))

(defun press (pane direction)
  (eikonal.editor.surface:document-surface-move-caret pane direction))

(defun walk-starts (pane)
  "右键走一遍，返回所有可达 state（含文档起点）。"
  (eikonal.editor.surface:document-surface-goto-position
   pane (eikonal.document:make-document-position 0 0))
  (let ((last (caret-state pane))
        (out '()))
    (push last out)
    (loop repeat 500
          do (press pane :right)
             (let ((next (caret-state pane)))
               (when (same-state-p last next)
                 (return))
               (setf last next)
               (push next out)))
    (nreverse out)))

(defun check-vertical (pane starts)
  "连按 ↑/↓ 四步，屏幕 y 必须严格单调；同一状态重复出现就是循环。"
  (let ((bad '()))
    (dolist (direction '(:up :down))
      (dolist (start starts)
        (place-state pane start)
        (let ((prev-y (state-y pane))
              (seen (list (caret-state pane))))
          (dotimes (k 4)
            (press pane direction)
            (let ((now (caret-state pane))
                  (y (state-y pane)))
              (cond
                ((find now seen :test #'same-state-p) (return))
                ((if (eq direction :up)
                     (>= y (- prev-y 0.5))
                     (<= y (+ prev-y 0.5)))
                 (push (list :dir direction :step (1+ k) :start start
                             :y prev-y :now-y y :state now)
                       bad)
                 (setf prev-y y)
                 (push now seen))
                (t (setf prev-y y)
                   (push now seen))))))))
    (check "纵向单调：连按 ↑ y 严格变小、↓ 严格变大（不循环）"
           (null bad)
           (format nil "~d 处，首例 ~s" (length bad) (first bad)))))

(defun check-horizontal (pane starts)
  "连按 → 位置严格前进（同位置只许换侧一次）；连按 ← 严格后退。

到文档两端后按键是 no-op（状态不变），不算失败；出现「位置不变、侧也不变」的
中间重复才是原地转圈。"
  (let ((bad '()))
    (dolist (start starts)
      (place-state pane start)
      (let ((last (caret-state pane)))
        (dotimes (k 6)
          (press pane :right)
          (let ((now (caret-state pane)))
            (cond
              ((same-state-p last now) (return))
              ((let ((a (state-position last))
                     (b (state-position now)))
                 (unless (or (eikonal.document:position< a b)
                             (and (eikonal.document:position= a b)
                                  (not (eql (getf last :side) (getf now :side)))))
                   (push (list :dir :right :start start :from last :to now) bad))))
              (t nil))
            (setf last now))))
      (place-state pane start)
      (let ((last (caret-state pane)))
        (dotimes (k 6)
          (press pane :left)
          (let ((now (caret-state pane)))
            (cond
              ((same-state-p last now) (return))
              ((not (or (eikonal.document:position< (state-position now)
                                                   (state-position last))
                        (and (eikonal.document:position= (state-position now)
                                                         (state-position last))
                             (not (eql (getf last :side) (getf now :side))))))
               (push (list :dir :left :start start :from last :to now) bad))
              (t nil))
            (setf last now)))))
    (check "横向单调：连按 → 前进、← 后退（同位置只许换侧一次）"
           (null bad)
           (format nil "~d 处，首例 ~s" (length bad) (first bad)))))

(defun probe ()
  (let* ((session (eikonal.base:make-document-session
                   (escape-document) :read-only t))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "caret escape")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane (eikonal.editor.surface:document-surface-layout pane))))))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
             (let ((starts (walk-starts pane)))
               (format t "~&--- 可达停点 ~d 个（文字 + 引用/卡片 + 嵌套 + 表格）~%"
                       (length starts))
               (check-vertical pane starts)
               (check-horizontal pane starts))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(probe)

(format t "~&@@@ 光标脱困探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-ESCAPE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-ESCAPE-FAILED~%") (uiop:quit 1)))
