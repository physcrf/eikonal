;;; check-table-cell-up-down.lisp --- 表格单元格里按 ↑/↓ 不许原地转圈（UP1，2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-table-cell-up-down.lisp
;;;
;;; 用户报：光标走到表格里「截图」两个字处，按 ↑/↓ 进入循环（A→B→A），屏幕上的光标块
;;; 来回跳。现场在活窗口里逐位置试 `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`（SIDE :NEXT），
;;; 80 个位置里 17 个「向下还是同一索引」。
;;;
;;; 判据按**版面几何**：内容行 y + 列 x。同一索引里可以有多个 offset 落点（`1217:0` 与
;;; `1217:1` 文档位置不同、屏幕上还是同一格），所以按位置/索引/亲和判重会放过它；屏幕格
;;; 不变才是用户看到的「卡住」。表格一行有多个单元格、单元格的 y 相同，所以「按 ↓ 却在
;;; 同一行里换格」也是错：y 不变就不是往下走。
;;;
;;; 三条：
;;;   1. 逐位置扫描（表格 + 表格前后的文字）：↓/↑ 的落点不许和起点同一屏幕格；
;;;   2. 同上扫描：落点的行 y 必须真的变了（纵向移动只换行，不横着走）；
;;;   3. 真实路径 `DOCUMENT-SURFACE-MOVE-CARET`：从「截图」那一格连按 5 次 ↓/↑，
;;;      每一步都要换格。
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
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane
                       (eikonal.editor.surface:document-surface-session pane))))))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (sleep 0.2))

;;; ---------------------------------------------------------------------------
;;; 合成文档：表格前文字 + 两行两列的表格（单元格文字长短不一）+ 表格后文字
;;; ---------------------------------------------------------------------------
;;;
;;; 「截图」那一格是**第二列**的短文字：从它按 ↓，命中的目标行仍然落在同一个屏幕格上
;;; —— 这就是现场里 `1217:0 → 1217:1` 的来回（同一索引、只挪一个 offset）。第三行的第二
;;; 格是长文字，会在单元格里折行。

(defun %cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun %row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'%cell texts)))

(defun table-cell-document ()
  (eikonal.document:make-simple-document
   :nodes (list
           (eikonal.document:make-text-run "before")
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :table
            (list (%row "name" "截图")
                  (%row "alpha" "beta")
                  (%row "a" "much longer cell text that has to wrap")))
           (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "after"))))

;;; ---------------------------------------------------------------------------
;;; 版面几何：位置 → 屏幕格（内容行 y + 列 x）
;;; ---------------------------------------------------------------------------

(defun %stop-cell (layout position affinity)
  "POSITION（AFFINITY 决定软换行边界落在哪一侧）的屏幕格：(values X Y) 或 NIL。"
  (when position
    (multiple-value-bind (x y)
        (eikonal.typesetting:layout-stop-geometry layout position affinity)
      (when (and x y)
        (values (coerce x 'double-float) (coerce y 'double-float))))))

(defun %cell= (a b &key (tolerance 0.5))
  "两个屏幕格 (X Y) 是否同一格。"
  (and a b
       (<= (abs (- (first a) (first b))) tolerance)
       (<= (abs (- (second a) (second b))) tolerance)))

(defun %row= (a b &key (tolerance 0.5))
  "两个屏幕格是否在同一内容行上。"
  (and a b
       (<= (abs (- (second a) (second b))) tolerance)))

(defun %caret-pane (position)
  (and position
       (list (eikonal.document:document-position-index position)
             (eikonal.document:document-position-offset position))))

(defun %put (pane session position)
  (eikonal.base:session-set-caret session position)
  (setf (eikonal.editor.surface::document-surface-caret-affinity pane) nil)
  position)

;;; ---------------------------------------------------------------------------
;;; 采样：版面上每个能停光标的缝隙
;;; ---------------------------------------------------------------------------

(defun %add-line-positions (line add)
  (let ((start (eikonal.typesetting:line-box-start-position
                (eikonal.typesetting:content-line-line line))))
    (when start
      (funcall add start)))
  (dolist (box (eikonal.typesetting:content-line-boxes line))
    (when (eikonal.typesetting:text-box-document-p box)
      (let* ((path (eikonal.typesetting:text-box-path box))
             (from (eikonal.typesetting:text-box-start box))
             (count (1- (length (eikonal.typesetting:text-box-offsets box)))))
        (loop for offset from 0 to count
              do (funcall add (eikonal.document:make-document-position-path
                               path (+ from offset))))))))

(defun %sample-positions (layout)
  "版面上每个能停光标的缝隙：每个内容行的每个文字盒的每个 offset（含盒尾）。"
  (let ((positions '())
        (seen (make-hash-table :test #'equal)))
    (flet ((add (position)
             (let ((key (%caret-pane position)))
               (unless (gethash key seen)
                 (setf (gethash key seen) t)
                 (push position positions)))))
      (loop for line across (eikonal.typesetting:layout-content-lines layout)
            do (%add-line-positions line #'add)))
    (nreverse positions)))

;;; ---------------------------------------------------------------------------
;;; 一步纵向移动的分类
;;; ---------------------------------------------------------------------------
;;;
;;; `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 返回 (values INDEX OFFSET SIDE POSITION X)；
;;; 落点的屏幕格要用返回的 SIDE 作亲和算，那才是屏幕上画出来的那一格。

(defun %probe-move (pane session layout position direction)
  "把光标放到 POSITION 后按 DIRECTION 走一步。

返回值：(values 类别 起点屏幕格 落点屏幕格 起点位置 落点位置)。类别是
`:no-move`（没有下一行）、`:same-cell`（屏幕格没动）、`:flat-row`（行 y 没变，
横向换格）或 `:ok`。"
  (%put pane session position)
  (let ((from (multiple-value-list (%stop-cell layout position nil))))
    (multiple-value-bind (index offset side landing)
        (eikonal.editor.surface::%document-surface-move-display-row
         pane direction nil)
      (declare (ignore offset))
      (if (null index)
          (values :no-move from nil position nil)
          (let* ((to (multiple-value-list (%stop-cell layout landing side)))
                 (dy (- (second to) (second from))))
            (cond ((%cell= from to) (values :same-cell from to position landing))
                  ((if (eq direction :down) (minusp dy) (plusp dy))
                   (values :wrong-way from to position landing))
                  ((%row= from to) (values :flat-row from to position landing))
                  (t (values :ok from to position landing))))))))

;;; ---------------------------------------------------------------------------
;;; 1+2. 逐位置扫描 ↓ / ↑
;;; ---------------------------------------------------------------------------

(defun %scan-one (pane session layout position direction state)
  "扫一个位置的一个方向，结果记进 STATE（plist）。"
  (multiple-value-bind (kind from to start landing)
      (%probe-move pane session layout position direction)
    (let ((down-p (eq direction :down)))
      (ecase kind
        (:same-cell
         (incf (getf state (if down-p :down-stuck :up-stuck)))
         (when (< (length (getf state :samples)) 10)
           (push (list direction kind start from landing to)
                 (getf state :samples))))
        (:flat-row
         (incf (getf state (if down-p :down-flat :up-flat)))
         (when (< (length (getf state :samples)) 10)
           (push (list direction kind start from landing to)
                 (getf state :samples))))
        (:wrong-way
         (incf (getf state (if down-p :down-wrong :up-wrong)))
         (when (< (length (getf state :samples)) 10)
           (push (list direction kind start from landing to)
                 (getf state :samples))))
        (:ok
         (incf (getf state (if down-p :down-ok :up-ok))))
        (:no-move
         (incf (getf state (if down-p :down-none :up-none)))))
      (when (and landing
                 (= (eikonal.document:document-position-index landing)
                    (eikonal.document:document-position-index position)))
        (incf (getf state (if down-p :down-same-index :up-same-index)))))))

(defun probe-scan ()
  (let* ((session (eikonal.base:make-document-session
                   (table-cell-document) :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "table cell up/down")))
    (unwind-protect
        (progn
          (check "表格 frame/session 就绪" (wait-session frame))
          (let* ((pane (frame-pane frame))
                 (session (eikonal.editor.surface:document-surface-session pane))
                 (layout (eikonal.editor.surface:document-surface-layout pane))
                 (lines (eikonal.typesetting:layout-content-lines layout))
                 (positions (%sample-positions layout))
                 (state (list :down-stuck 0 :up-stuck 0
                              :down-flat 0 :up-flat 0
                              :down-wrong 0 :up-wrong 0
                              :down-ok 0 :up-ok 0
                              :down-none 0 :up-none 0
                              :down-same-index 0 :up-same-index 0
                              :samples '())))
            (check "表格版面有内容行" (plusp (length lines))
                   (format nil "lines=~d positions=~d"
                           (length lines) (length positions)))
            (dolist (position positions)
              (dolist (direction '(:down :up))
                (%scan-one pane session layout position direction state)))
            (format t "~&@@@ 位置数 = ~d：同一屏幕格 ↓~d ↑~d，反向 ↓~d ↑~d，~
不换行 ↓~d ↑~d，正常 ↓~d ↑~d，走不动 ↓~d ↑~d（诊断：同一索引 ↓~d ↑~d）~%"
                    (length positions)
                    (getf state :down-stuck) (getf state :up-stuck)
                    (getf state :down-wrong) (getf state :up-wrong)
                    (getf state :down-flat) (getf state :up-flat)
                    (getf state :down-ok) (getf state :up-ok)
                    (getf state :down-none) (getf state :up-none)
                    (getf state :down-same-index) (getf state :up-same-index))
            (dolist (sample (reverse (getf state :samples)))
              (format t "~&@@@   ~a ~a：~a @(~,1f ~,1f) → ~a @(~,1f ~,1f)~%"
                      (first sample) (second sample)
                      (third sample)
                      (first (fourth sample)) (second (fourth sample))
                      (fifth sample)
                      (first (sixth sample)) (second (sixth sample))))
            (check "表格里 ↓ 落点不原地" (zerop (getf state :down-stuck))
                   (format nil "stuck-down=~d" (getf state :down-stuck)))
            (check "表格里 ↑ 落点不原地" (zerop (getf state :up-stuck))
                   (format nil "stuck-up=~d" (getf state :up-stuck)))
            (check "表格里 ↓ 一定换行" (zerop (getf state :down-flat))
                   (format nil "flat-row-down=~d" (getf state :down-flat)))
            (check "表格里 ↑ 一定换行" (zerop (getf state :up-flat))
                   (format nil "flat-row-up=~d" (getf state :up-flat)))
            (check "表格里 ↓ 方向朝下" (zerop (getf state :down-wrong))
                   (format nil "wrong-way-down=~d" (getf state :down-wrong)))
            (check "表格里 ↑ 方向朝上" (zerop (getf state :up-wrong))
                   (format nil "wrong-way-up=~d" (getf state :up-wrong)))))
      (close-frame frame))))

;;; ---------------------------------------------------------------------------
;;; 3. 真实路径：从「截图」那一格连按 ↓ / ↑，每一步都换格
;;; ---------------------------------------------------------------------------

(defun %rightmost-position-on-first-table-row (layout positions)
  "表格第一行最靠右的那一格（合成文档里就是「截图」那一格）的位置。

按几何挑，不查文字：表格第一行 = 比「before」那行更靠下的最小行 y；同一 y 上最右的
停靠位置就是第二列。
"
  (let ((row-y nil))
    (dolist (position positions)
      (multiple-value-bind (x y) (%stop-cell layout position nil)
        (declare (ignore x))
        (when (and y (> y 0.5) (or (null row-y) (< y row-y)))
          (setf row-y y))))
    (let ((best nil)
          (best-x nil))
      (dolist (position positions)
        (multiple-value-bind (x y) (%stop-cell layout position nil)
          (when (and x y row-y (<= (abs (- y row-y)) 0.5)
                     (or (null best-x) (> x best-x)))
            (setf best position best-x x))))
      best)))

(defun %caret-cell (pane layout)
  "光标现在的屏幕格：LIST (X Y) 或 NIL。"
  (let ((cell (multiple-value-list
               (%stop-cell layout
                           (eikonal.editor.surface:document-surface-caret pane)
                           (eikonal.editor.surface:document-surface-caret-affinity
                            pane)))))
    (and (first cell) cell)))

(defun %walk (pane session layout direction times)
  "按 DIRECTION 连走 TIMES 步：(values 原地步数 方向不对的步数 走不动步数 轨迹)。

原地 = 位置/亲和都变了但屏幕格没变；方向不对 = 换格了却没有严格落在 DIRECTION 那边
（按 ↓ 却往上）；走不动 = 文档头/尾，位置和亲和都没动，不算错。
"
  (let ((stuck 0)
        (wrong 0)
        (blocked 0)
        (trace '()))
    (dotimes (i times)
      (let* ((position-before (eikonal.editor.surface:document-surface-caret pane))
             (affinity-before
               (eikonal.editor.surface:document-surface-caret-affinity pane))
             (cell-before (%caret-cell pane layout)))
        (eikonal.editor.surface:document-surface-move-caret pane direction)
        (let* ((position-after (eikonal.editor.surface:document-surface-caret pane))
               (affinity-after
                 (eikonal.editor.surface:document-surface-caret-affinity pane))
               (cell-after (%caret-cell pane layout))
               (moved (not (and position-before position-after
                                (eikonal.document:position= position-before
                                                            position-after)
                                (eql affinity-before affinity-after)))))
          (push (list cell-before cell-after) trace)
          (cond
            ((not moved) (incf blocked))
            ((%cell= cell-before cell-after) (incf stuck))
            ((and cell-before cell-after
                  (let ((dy (- (second cell-after) (second cell-before))))
                    (if (eq direction :down) (<= dy 0) (>= dy 0))))
             (incf wrong))))))
    (values stuck wrong blocked (nreverse trace))))

(defun %report-walk (label trace)
  (dolist (step trace)
    (format t "~&@@@   ~a (~,1f ~,1f) → (~,1f ~,1f)~%"
            label
            (first (first step)) (second (first step))
            (first (second step)) (second (second step)))))

(defun probe-live-path ()
  (let* ((session (eikonal.base:make-document-session
                   (table-cell-document) :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "table cell live")))
    (unwind-protect
        (progn
          (check "表格真实路径 frame/session 就绪" (wait-session frame))
          (let* ((pane (frame-pane frame))
                 (session (eikonal.editor.surface:document-surface-session pane))
                 (layout (eikonal.editor.surface:document-surface-layout pane))
                 (start (%rightmost-position-on-first-table-row
                         layout (%sample-positions layout))))
            (check "找得到「截图」那一格" (not (null start))
                   (format nil "start=~a" (%caret-pane start)))
            (when start
              (%put pane session start)
              (multiple-value-bind (stuck wrong blocked trace)
                  (%walk pane session layout :down 5)
                (%report-walk "↓" trace)
                (check "「截图」格里连按 ↓ 5 次每步换格" (zerop stuck)
                       (format nil "stuck-down=~d blocked=~d" stuck blocked))
                (check "「截图」格里连按 ↓ 5 次每步朝下" (zerop wrong)
                       (format nil "wrong-way-down=~d" wrong)))
              (%put pane session start)
              (multiple-value-bind (stuck wrong blocked trace)
                  (%walk pane session layout :up 5)
                (%report-walk "↑" trace)
                (check "「截图」格里连按 ↑ 5 次每步换格" (zerop stuck)
                       (format nil "stuck-up=~d blocked=~d" stuck blocked))
                (check "「截图」格里连按 ↑ 5 次每步朝上" (zerop wrong)
                       (format nil "wrong-way-up=~d" wrong))))))
      (close-frame frame))))

;;; ---------------------------------------------------------------------------

(probe-scan)
(probe-live-path)

(format t "~&@@@ 表格单元格 ↑/↓ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ TABLE-CELL-UP-DOWN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TABLE-CELL-UP-DOWN-FAILED~%") (uiop:quit 1)))
