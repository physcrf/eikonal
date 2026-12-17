;;; check-display-formula-script-cells.lisp --- 上下标（sup/sub）自己的停靠格。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-display-formula-script-cells.lisp
;;;
;;; 契约（用户 2026-12-17：上下标附近的光标行为）：
;;;   * 脚本节点（sup/sub）是一个复合格，和括号组、分式一样有自己的停靠格：
;;;     格内最后一叶按右先停在脚本格（指数/下标之后），再按右才到外层复合格或
;;;     下一叶；
;;;   * 左右严格互逆：x^a 的 a → 脚本格 → 下一个叶；嵌套 a_{k_i} 的 i → 内层
;;;     脚本格 → 外层脚本格 → 句点；
;;;   * 左对称：句点 → 外层脚本格 → 内层脚本格 → i；脚本格按左回到格内最后一叶。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-script-cells-mode
    (:description "Probe sup/sub script cells" :lighter "PSC"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-script-cells-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun brief (caret)
  (format nil "i=~a o=~a int=~s side=~a x=~,2f w=~a"
          (getf caret :index) (getf caret :offset) (getf caret :internal)
          (getf caret :side) (or (getf caret :x) -1) (getf caret :width)))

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
                  (and pane (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(defun script-formula ()
  "x^a y_b a_{k_i} ."
  (eikonal.math:make-math-formula
   (eikonal.math:seq
    (eikonal.math:sup #\x #\a)
    (eikonal.math:sub #\y #\b)
    (eikonal.math:sub #\a (eikonal.math:sub #\k #\i))
    #\.)
   :style :display))

(defun script-document ()
  "文字 + 行间公式 + 文字。"
  (let ((formula (script-formula)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun local-box (formula path)
  "脚本格里实际画光标用的本地盒（FORMULA-CARET-LOCAL-BOX）：(x top bottom)。"
  (multiple-value-list
   (eikonal.math::formula-caret-local-box formula path 0 nil nil)))

(defun box-brief (box)
  (format nil "(~,0f ~,0f ~,0f)" (first box) (second box) (third box)))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :y y :ascent ascent :descent descent :width w
            :blank (eikonal.editor.surface:document-surface-blank-caret-width
                    pane ascent descent)))))

(defun seed-caret (session pane index offset)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) nil)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*)
        (eikonal.math::*formula-edit-document* *probe-document*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun probe-step (session pane direction)
  "按一次方向键，回 (list caret path node-text)。"
  (let ((caret (press pane direction)))
    (let* ((state (eikonal.math:formula-edit-state-of
                   (eikonal.base:session-view-state session)))
           (node (and state
                      (ignore-errors
                        (eikonal.math::formula-editor-current-node state)))))
      (list caret
            (and state (copy-list (eikonal.math::formula-edit-state-path state)))
            (and node (princ-to-string node))))))

(defun path-index (paths expected)
  "EXPECTED 在 PATHS 里连续出现的起始位置（NIL 没有）。"
  (loop for tail on paths
        for index from 0
        when (equal expected (subseq tail 0 (length expected)))
          do (return index)))

(multiple-value-bind (document formula) (script-document)
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-script-cells-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "formula script cells")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (wait-session frame))
           ;; 光标几何：脚本格的光标画在指数/下标自己那一行，紧跟脚本内容的右缘；
           ;; 旧行为量的是 sup/sub 节点自己的源盒（基的宽度、基线那一行），光标
           ;; 回到基的右缘、跨两行高。
           (let* ((x (local-box formula '(0 0)))
                  (a (local-box formula '(0 1)))
                  (sup-cell (local-box formula '(0)))
                  (y (local-box formula '(1 0)))
                  (b (local-box formula '(1 1)))
                  (sub-cell (local-box formula '(1)))
                  (i (local-box formula '(2 1 1)))
                  (inner-cell (local-box formula '(2 1)))
                  (outer-cell (local-box formula '(2))))
             (format t "~&@@@ BOXES sup=~a a=~a x=~a sub=~a b=~a y=~a i=~a~%"
                     (box-brief sup-cell) (box-brief a) (box-brief x)
                     (box-brief sub-cell) (box-brief b) (box-brief y)
                     (box-brief i))
             (check "上标格 (0) 的光标盒 = 指数 a 的盒（紧跟指数、在指数行）"
                    (and (equal sup-cell a) (= (first sup-cell) (first a)))
                    (format nil "sup-cell=~a a=~a" (box-brief sup-cell) (box-brief a)))
             (check "上标格 (0) 高于基 x：x 在基右缘之后，top 更小"
                    (and (< (second sup-cell) (second x))
                         (> (first sup-cell) (first x)))
                    (format nil "sup-cell=~a x=~a" (box-brief sup-cell) (box-brief x)))
             (check "下标格 (1) 的光标盒 = 下标 b 的盒，且低于基 y"
                    (and (equal sub-cell b)
                         (> (second sub-cell) (second y))
                         (> (first sub-cell) (first y)))
                    (format nil "sub-cell=~a b=~a y=~a"
                            (box-brief sub-cell) (box-brief b) (box-brief y)))
             (check "嵌套脚本 a_{k_i}：外层格 (2) 与内层格 (2 1) 都量到最内层 i"
                    (and (equal outer-cell i) (equal inner-cell i))
                    (format nil "outer=~a inner=~a i=~a"
                            (box-brief outer-cell) (box-brief inner-cell)
                            (box-brief i))))
           (let* ((pane (frame-pane frame))
                  (right-paths nil)
                  (entered nil))
             (seed-caret session pane 0 0)
             ;; 逐格往右，直到离开公式。
             (dotimes (i 80)
               (let ((s (probe-step session pane :right)))
                 (cond ((second s)
                        (setf entered t)
                        (push (second s) right-paths))
                       (entered (return)))))
             (setf right-paths (nreverse right-paths))
             (check "下标 k 后面按右：k → i → 内层脚本格 (2 1) → 外层脚本格 (2) → 句点 (3)"
                    (path-index right-paths
                                '((2 1 0) (2 1 1) (2 1) (2) (3)))
                    (format nil "右序列=~s" right-paths))
             (check "上标 a 后面按右：x → a → 脚本格 (0) → y（不跳格）"
                    (path-index right-paths
                                '((0 0) (0 1) (0) (1 0)))
                    (format nil "右序列=~s" right-paths))
             ;; 上下键：基与上下标之间直上直下（量盒中心会落到隔壁格的脚本，
             ;; 或因为下标太矮而走不动）。
             (flet ((path-after (start direction)
                      ;; 停在 start 叶上要连 INTERNAL 一起看：seed 后公式状态还留着
                      ;; 上一次的路径，光标在对象外面时读到的就是旧路径（假停靠）。
                      (seed-caret session pane 0 0)
                      (loop repeat 80
                            for s = (probe-step session pane :right)
                            until (and (getf (first s) :internal)
                                       (equal (second s) start)))
                      (second (probe-step session pane direction))))
               (let ((x (path-after '(0 0) :up))
                     (a (path-after '(0 1) :down))
                     (y (path-after '(1 0) :down))
                     (b (path-after '(1 1) :up))
                     (k-up (path-after '(2 1 0) :up))
                     (k-down (path-after '(2 1 0) :down))
                     (i-up (path-after '(2 1 1) :up))
                     (cell-down (path-after '(0) :down)))
                 (format t "~&@@@ VERT x^a x:up=~s a:down=~s | y_b y:down=~s b:up=~s | k:up=~s k:down=~s i:up=~s | cell(0):down=~s~%"
                         x a y b k-up k-down i-up cell-down)
                 (check "上标：基 x 按上到指数 a，指数 a 按下回到基 x"
                        (and (equal x '(0 1)) (equal a '(0 0)))
                        (format nil "x:up=~s a:down=~s" x a))
                 (check "下标：基 y 按下到下标 b，下标 b 按上回到基 y"
                        (and (equal y '(1 1)) (equal b '(1 0)))
                        (format nil "y:down=~s b:up=~s" y b))
                 (check "嵌套 a_{k_i}：k 按下到 i、按上到外层基 a；i 按上回到 k"
                        (and (equal k-down '(2 1 1))
                             (equal k-up '(2 0))
                             (equal i-up '(2 1 0)))
                        (format nil "k:up=~s k:down=~s i:up=~s" k-up k-down i-up))
                 (check "上标脚本格 (0) 按下回到基 x"
                        (equal cell-down '(0 0))
                        (format nil "cell(0):down=~s" cell-down)))))
             ;; 先把光标走到公式后面，再往左逐格回走。
             (let ((pane (frame-pane frame)))
             (seed-caret session pane 0 0)
             (let ((entered nil))
               (dotimes (i 80)
                 (let ((s (probe-step session pane :right)))
                   (cond ((second s) (setf entered t))
                         (entered (return))))))
             (press pane :right)
             (let ((left-paths nil))
               (dotimes (i 40)
                 (let* ((s (probe-step session pane :left))
                        (path (second s)))
                   (when path (push path left-paths))
                   (when (and (> i 20) (null path))
                     (return))))
               (setf left-paths (nreverse left-paths))
               (check "句点往左：句点 → 外层脚本格 (2) → 内层脚本格 (2 1) → i → k（与右键互逆）"
                      (path-index left-paths
                                  '((3) (2) (2 1) (2 1 1) (2 1 0)))
                      (format nil "左序列=~s" left-paths))
               (check "脚本格 (0) 按左回到上标最后一叶 a"
                      (path-index left-paths '((0) (0 1)))
                      (format nil "左序列=~s" left-paths)))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ SCRIPT-CELLS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ SCRIPT-CELLS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SCRIPT-CELLS-FAILED~%") (uiop:quit 1)))
