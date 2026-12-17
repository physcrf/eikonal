;;; check-display-formula-akk-right.lisp --- 公式 (2)：光标在 a_k 的下标 k 上按右键。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-display-formula-akk-right.lisp
;;;
;;; 用户 2026-12-17：mnd.eikon 公式 (2) 里面 a_k，光标如果在 k 前面按右会直接跳到右边
;;; 括号外面。
;;;
;;; 取 mnd.eikon 公式 (2) 的表达式：
;;;   X̂ = ∑_k W_k ( â_k† b̂ + b̂† â_k ) .
;;; 契约：
;;;   * 括号内最后一个内容叶是 a_k 的下标 k（path (4 1 4 1)）；
;;;   * 在它上面按右先停在 delim 组格 path (4)（光标在右括号之后，仍在数学环境里），
;;;     而不是直接落到括号外的句点 (5)；
;;;   * 再按一次右才到句点，再按右（算符格第二落点）仍停句点，再按右才退出公式；
;;;   * 从括号外的句点往左也是先回组格，再进组内最后一叶。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.math.quantum" :silent t))

(eikonal.base:define-mode probe-akk-right-mode
    (:description "Probe formula (2) subscript right caret" :lighter "PAR"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-akk-right-mode))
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

(defun formula-two ()
  "mnd.eikon 公式 (2)：X̂ = ∑_k W_k ( â_k† b̂ + b̂† â_k ) ."
  (eikonal.math:make-math-formula
   (eikonal.math:seq
    (eikonal.math:accent :hat #\X)
    #\=
    (eikonal.math:big #\∑ #\k)
    (eikonal.math:sub #\W #\k)
    (eikonal.math:delim
     "("
     (eikonal.math:seq
      (eikonal.math:sup (eikonal.math:sub (eikonal.math:accent :hat #\a) #\k) #\†)
      (eikonal.math:accent :hat #\b)
      #\+
      (eikonal.math:sup (eikonal.math:accent :hat #\b) #\†)
      (eikonal.math:sub (eikonal.math:accent :hat #\a) #\k))
     ")")
    #\.)
   :style :display))

(defun formula-two-document ()
  "文字 + 行间公式 (2) + 文字。"
  (let ((formula (formula-two)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (declare (ignore y))
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :width w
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

(defun outside-p (caret path)
  "文档位置在公式节点 1 的边界上，且不在公式编辑格里（PATH 为 NIL）。"
  (and caret
       (null path)
       (= 1 (getf caret :index))
       (zerop (getf caret :offset))))

(defun walk-right (session pane)
  "从文字「x」往右走，回 (values 进入公式后的 (PATH . STEP) 列表 退出步)。"
  (seed-caret session pane 0 0)
  (let ((entries nil)
        (entered nil)
        (exit nil))
    (dotimes (i 80)
      (let ((s (probe-step session pane :right)))
        (cond ((second s)
               (setf entered t)
               (push (cons (second s) s) entries))
              (entered
               (setf exit s)
               (return)))))
    (values (nreverse entries) exit)))

(multiple-value-bind (document formula) (formula-two-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-akk-right-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "formula (2) subscript right caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (entries (walk-right session pane))
                  (paths (mapcar #'car entries))
                  (k-pos (position '(4 1 4 1) paths :test #'equal))
                  (after-k (and k-pos (subseq paths (1+ k-pos)
                                               (min (length paths) (+ k-pos 5)))))
                  (after-k-step (and k-pos (cdr (nth (1+ k-pos) entries))))
                  (k-step (and k-pos (cdr (nth k-pos entries)))))
             (format t "~&@@@ k 之后的编辑格序列=~s~%" after-k)
             (check "走到括号内 a_k 的下标 k（math-variable）"
                    (and k-pos
                         (search "MATH-VARIABLE" (or (third k-step) "")))
                    (and k-step (brief (first k-step))))
             (check "k 后面按右先停在 a_k 的脚本格 (4 1 4)（仍在数学环境里）"
                    (and after-k
                         (equal '(4 1 4) (first after-k))
                         (null (getf (first after-k-step) :side)))
                    (format nil "k 之后的编辑格序列=~s" after-k))
             (check "脚本格再按右停在 delim 组格 (4)"
                    (and after-k (equal '(4) (second after-k)))
                    (format nil "k 之后的编辑格序列=~s" after-k))
             (check "组格再按右才到括号外的句点 (5)"
                    (and after-k (equal '(5) (third after-k)))
                    (format nil "k 之后的编辑格序列=~s" after-k))
             (let* ((exit (nth-value 1 (walk-right session pane)))
                    (next (press pane :right)))
               (check "从组格到句点再到公式右缘边界"
                      (and exit
                           (outside-p (first exit) (second exit))
                           (eq :after (getf (first exit) :side)))
                      (and exit (format nil "~a path=~s"
                                        (brief (first exit)) (second exit))))
               (check "从公式右缘再按右键才走到下一段"
                      (and next (= 2 (getf next :index))
                           (zerop (getf next :offset))
                           (null (getf next :side)))
                      (brief next))
               ;; 往左对称：句点 -> 组格 -> 组内最后一叶 k。
               (let* ((letters (loop repeat 12
                                     collect (second (probe-step session pane :left))))
                      (p4 (position '(4) letters :test #'equal)))
                 (format t "~&@@@ 左序列：~s~%" letters)
                 (check "句点往左：先回 delim 组格 (4)，再到脚本格 (4 1 4)，再进下标 k（(4 1 4 1)）"
                        (and p4
                             (member '(5) (subseq letters 0 p4) :test #'equal)
                             (equal '(4 1 4) (nth (1+ p4) letters))
                             (equal '(4 1 4 1) (nth (+ p4 2) letters)))
                        (format nil "左序列=~s" letters))))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ AKK-RIGHT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ AKK-RIGHT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ AKK-RIGHT-FAILED~%") (uiop:quit 1)))
