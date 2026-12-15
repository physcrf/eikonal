;;; check-heading-number-caret.lisp --- 章节编号（行首生成前缀）像普通字符一样逐个能盖住。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-heading-number-caret.lisp
;;;
;;; 用户 2026-12-15（第二次）：章节编号光标应该也能覆盖才对，比如章节 2，光标往左应该先
;;; 覆盖 2，然后再到章节 1 末尾；就和普通字符一样，只是不能修改而已。
;;;
;;; 契约：
;;;   * 前缀的**可见字符**（数字、点、圆点）每个都是一个停靠位，光标块盖住那个字符；
;;;     空白格（编号后的空格）不单独停一格（盖住它只有几像素宽，看着像没动）。
;;;   * "2 " 一个停靠位（2）：文字开头按左 → 盖住 2；再按左 → 离开前缀回到上一节末尾；
;;;     盖住 2 时按右 → 文字开头，不跳步。
;;;   * "1.1 " 三个停靠位（1、.、1）：文字开头按左 → 盖最右的 1，再左 → .，再左 → 最左的 1，
;;;     再左 → 离开前缀回到上一节末尾；往右逐个回到文字开头。
;;;   * 停在前缀里时文档位置不变（行首），所以不会改到编号。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-heading-number-mode
    (:description "Probe heading number caret" :lighter "PHN"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-heading-number-mode))
  '(:text.edit :selection :copy :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :path (and caret (eikonal.document:document-position-path caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
            :x x))))

(defun brief (caret)
  (format nil "path=~s off=~s prefix=~s x=~,2f"
          (getf caret :path) (getf caret :offset) (getf caret :prefix)
          (or (getf caret :x) -1)))

(defun same-p (a b)
  (and (equalp (getf a :path) (getf b :path))
       (= (getf a :offset) (getf b :offset))))

(defun seed (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (eikonal.editor.surface:document-surface-move-caret pane direction)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun move-damage (pane direction)
  "移动一步但**不整块刷新**，返回这次排给 DOCUMENT-SURFACE-REPAINT-RECT 的矩形。

进入/离开生成前缀只改 `DOCUMENT-SURFACE-CARET-PREFIX`，文档位置不变：正是增量
重画的 damage 代数最容易漏掉的一格（用户 2026-12-15：从右往左盖不住、离开后旧
块仍留在编号上）。"
  (let ((orig (symbol-function 'eikonal.editor.surface::document-surface-repaint-rect))
        (rects '()))
    (setf (symbol-function 'eikonal.editor.surface::document-surface-repaint-rect)
          (lambda (pane &rest damaged)
            (setf rects (append rects damaged))
            (apply orig pane damaged)))
    (unwind-protect
         (eikonal.editor.surface:document-surface-move-caret pane direction)
      (setf (symbol-function 'eikonal.editor.surface::document-surface-repaint-rect)
            orig))
    rects))

(defun rect-covers-center-p (rect other)
  "OTHER 的中心是否落在 RECT 里（矩形/region 都是窗格坐标）。"
  (and rect other
       (multiple-value-bind (x1 y1 x2 y2)
           (eikonal.clim:bounding-rectangle* other)
         (let ((cx (/ (+ x1 x2) 2))
               (cy (/ (+ y1 y2) 2)))
           (multiple-value-bind (rx1 ry1 rx2 ry2)
               (eikonal.clim:bounding-rectangle* rect)
             (and (<= rx1 cx rx2) (<= ry1 cy ry2)))))))

(defun heading (title level)
  (eikonal.document:make-block
   :heading
   (list (eikonal.document:make-text-run title))
   :attributes (list :level level)))

(defun prefixed-lines (layout)
  "((PREFIX-STRING . LINE-START-POSITION) ...)，按版面顺序。"
  (let ((out nil))
    (loop for line across (eikonal.typesetting:layout-content-lines layout)
          for prefix = (eikonal.typesetting:content-line-prefix line)
          for box = (eikonal.typesetting:content-line-line line)
          when prefix
            do (push (cons (eikonal.typesetting:text-box-string prefix)
                           (eikonal.typesetting:line-box-start-position box))
                     out))
    (nreverse out)))

(handler-case
    (let* ((document (eikonal.file-io:make-tree-document
               :nodes (list (eikonal.document:make-text-run "Before.")
                            (eikonal.document:make-line-break)
                            (heading "First" 1)
                            (eikonal.document:make-line-break)
                            (heading "Sub" 2)
                            (eikonal.document:make-line-break)
                            (heading "Second" 1)
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-text-run "After."))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-heading-number-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "heading number caret")))
  (unwind-protect
       (progn
         (check "frame/session 就绪"
                (wait-until (lambda ()
                              (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                                (and pane
                                     (eikonal.editor.surface:document-surface-session pane)
                                     (eikonal.editor.surface:document-surface-layout pane))))))
         (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                (layout (eikonal.editor.surface:document-surface-layout pane))
                (lines (prefixed-lines layout))
                (one (first lines))
                (multi (second lines))
                (two (third lines)))
           (check "三行标题都有生成前缀：\"1 \" \"1.1 \" \"2 \""
                  (and (= (length lines) 3)
                       (equal (car one) "1 ")
                       (equal (car multi) "1.1 ")
                       (equal (car two) "2 "))
                  (format nil "~s" (mapcar #'car lines)))

           ;; --- "2 "：一个可见字符，一个停靠位 ---
           (when two
             (let* ((start (cdr two))
                    (at-text (seed pane start)))
               (check "章节 2 文字开头：不在前缀里"
                      (and (null (getf at-text :prefix)) (numberp (getf at-text :x)))
                      (brief at-text))
               (let ((cover (press pane :left)))
                 (check "章节 2 按左一次 → 光标盖住编号字符 2（停靠位 0）"
                        (and (eql 0 (getf cover :prefix)) (same-p cover at-text))
                        (brief cover))
                 (check "盖住 2 时 x 确实落在编号上（比文字开头左移 ≥8px）"
                        (and (numberp (getf cover :x)) (numberp (getf at-text :x))
                             (<= (getf cover :x) (- (getf at-text :x) 8)))
                        (format nil "cover-x=~,2f text-x=~,2f"
                                (getf cover :x) (getf at-text :x)))
                 (let ((back (press pane :right)))
                   (check "盖住 2 按右一次 → 回到文字开头"
                          (and (null (getf back :prefix)) (same-p back at-text))
                          (brief back))))
               ;; 再左一次 → 离开前缀，去上一节（"Sub" 标题）末尾
               (seed pane start)
               (press pane :left)
               (let ((prev (press pane :left)))
                 (check "盖住 2 再按左 → 离开前缀，按普通字符移动落到标题前的行间断隙"
                        (and (null (getf prev :prefix))
                             (equalp (getf prev :path) #(5))
                             (eql 0 (getf prev :offset)))
                        (brief prev)))
               ;; 从上一行末尾按右 → 先盖住编号（经过），再右回文字开头
               (seed pane start)
               (press pane :left)
               (press pane :left)
               (let ((enter (press pane :right)))
                 (check "从上一行末尾按右 → 先盖住编号 2（经过，右键不再跳过编号）"
                        (and (eql 0 (getf enter :prefix)) (same-p enter at-text))
                        (brief enter))
                 (let ((out (press pane :right)))
                   (check "盖住 2 再按右 → 回到文字开头"
                          (and (null (getf out :prefix)) (same-p out at-text))
                          (brief out)))))
               ;; 增量重画的 damage 必须覆盖旧/新前缀光标块（位置不变，prefix 变了）
               (handler-case
                   (progn
                     (seed pane (cdr two))
                     (press pane :left)
                     (let* ((old-rect
                              (eikonal.editor.surface::document-surface-caret-rect pane))
                            (rects (move-damage pane :right)))
                       (check "离开前缀按右：damage 覆盖旧编号光标块（离开后编号不再残留被盖住）"
                              (some (lambda (rect)
                                      (rect-covers-center-p rect old-rect))
                                    rects)
                              (format nil "old-rect=~s rects=~d" old-rect (length rects))))
                     (seed pane (cdr two))
                     (let* ((rects (move-damage pane :left))
                            (new-rect
                              (eikonal.editor.surface::document-surface-caret-rect pane)))
                       (check "从文字开头按左进入前缀：damage 覆盖新编号光标块（立刻盖住编号）"
                              (some (lambda (rect)
                                      (rect-covers-center-p rect new-rect))
                                    rects)
                              (format nil "new-rect=~s rects=~d" new-rect (length rects)))))
                 (error (e)
                   (check "前缀增量重画 damage 检查可运行" nil
                          (princ-to-string e))))
               (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))

            ;; --- "1.1 "：三个可见字符，三个停靠位 ---
           (when multi
             (let* ((start (cdr multi))
                    (at-text (seed pane start))
                    (cover (press pane :left)))
               (check "子章节 1.1 按左一次 → 盖住最后的 1（停靠位 2）"
                      (and (eql 2 (getf cover :prefix)) (same-p cover at-text))
                      (brief cover))
               (let* ((dot (press pane :left))
                      (one2 (press pane :left))
                      (x-cover (getf cover :x))
                      (x-dot (getf dot :x))
                      (x-one (getf one2 :x))
                      (x-text (getf at-text :x)))
                 (check "再按左 → 盖住小数点 .（停靠位 1）"
                        (eql 1 (getf dot :prefix))
                        (brief dot))
                 (check "再按左 → 盖住最左的 1（停靠位 0）"
                        (eql 0 (getf one2 :prefix))
                        (brief one2))
                 (check "三个停靠位与文字开头的 x 严格递增：1 < . < 1 < 文字"
                        (and (numberp x-one) (numberp x-dot)
                             (numberp x-cover) (numberp x-text)
                             (< x-one x-dot x-cover x-text))
                        (format nil "~,1f < ~,1f < ~,1f < ~,1f"
                                x-one x-dot x-cover x-text))
                 (let ((prev (press pane :left)))
                   (check "最左的 1 再按左 → 离开前缀，按普通字符移动落到标题前的行间断隙"
                          (and (null (getf prev :prefix))
                               (equalp (getf prev :path) #(3))
                               (eql 0 (getf prev :offset)))
                          (brief prev)))
                 ;; 从停靠位 0 往右逐个回到文字开头
                 (seed pane start)
                 (press pane :left)
                 (press pane :left)
                 (press pane :left)
                 (let* ((r1 (press pane :right))
                        (r2 (press pane :right))
                        (r3 (press pane :right)))
                   (check "从停靠位 0 按右 → 停靠位 1（.）"
                          (eql 1 (getf r1 :prefix))
                          (brief r1))
                   (check "再右 → 停靠位 2（1）"
                          (eql 2 (getf r2 :prefix))
                          (brief r2))
                   (check "再右 → 离开前缀回到文字开头"
                          (and (null (getf r3 :prefix)) (same-p r3 at-text))
                          (brief r3)))))))
         (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ HEADING-NUMBER-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ HEADING-NUMBER-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HEADING-NUMBER-CARET-FAILED~%") (uiop:quit 1)))
