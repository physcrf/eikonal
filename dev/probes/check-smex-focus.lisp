;;; check-smex-focus.lisp --- FM1.4 第一片：M-x 选中项是 list cursor。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-smex-focus.lisp
;;;
;;; 不跑完整 M-x 读键循环（那还是 read-gesture + 迷你缓冲），只验：
;;;   * smex-session 不再存裸 index；`smex-session-selected` 从 cursor 派生；
;;;   * 候选重建后 cursor/navigable 同步，按名字保住旧选中项；
;;;   * 上下移动用 eikonal.focus:cursor-move（wrap）。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((session (eikonal.smex:smex-session-for-frame :focus-probe :create t)))
  (eikonal.smex:smex-session-reset session 'probe-table "M-x ")
  (check "reset 后没有选中项" (= -1 (eikonal.smex:smex-session-selected session)))
  (setf (eikonal.smex:smex-session-candidates session)
        (list (eikonal.smex:make-smex-candidate "alpha" 'alpha)
              (eikonal.smex:make-smex-candidate "beta" 'beta)
              (eikonal.smex:make-smex-candidate "gamma" 'gamma)))
  (check "写候选后 cursor/navigable 同步，默认选中 0"
         (= 0 (eikonal.smex:smex-session-selected session)))
  (let* ((cursor (eikonal.smex::smex-session-cursor session))
         (location (eikonal.focus:cursor-location cursor)))
    (check "cursor 的位置是候选 navigable 的 0"
           (= 0 (eikonal.focus:location-position location)))
    (check "navigable 有 3 行"
           (= 3 (length (eikonal.focus:list-navigable-rows
                         (eikonal.focus:location-navigable location)))))
    (check "第一行 label 是 alpha"
           (string= "alpha"
                    (eikonal.focus:list-row-label
                     (eikonal.focus:navigable-item-at
                      (eikonal.focus:location-navigable location) 0)))))
  (setf (eikonal.smex:smex-session-selected session) 2)
  (check "setf selected 2 后派生值仍是 2"
         (= 2 (eikonal.smex:smex-session-selected session)))
  (let ((cursor (eikonal.smex::smex-session-cursor session)))
    (eikonal.focus:cursor-move
     cursor
     (eikonal.focus:make-move-operation :unit :item :direction :next))
    (check "从 2 往下一项 wrap 到 0"
           (= 0 (eikonal.smex:smex-session-selected session)))
    (eikonal.focus:cursor-move
     cursor
     (eikonal.focus:make-move-operation :unit :item :direction :prev))
    (check "从 0 往上一项 wrap 到 2"
           (= 2 (eikonal.smex:smex-session-selected session))))
  ;; 冻结当前选中 beta，重建后按名字保住。
  (setf (eikonal.smex:smex-session-selected session) 1)
  (eikonal.smex::smex-session-rebuild session :preserve-name "beta")
  (check "重建后按名字保住 beta（索引 1）"
         (= 1 (eikonal.smex:smex-session-selected session)))
  (eikonal.smex::smex-session-rebuild session :preserve-name "gamma")
  (check "重建后按名字保住 gamma（索引 2）"
         (= 2 (eikonal.smex:smex-session-selected session)))
  ;; reset 回到空列表 + -1。
  (eikonal.smex:smex-session-reset session 'probe-table "M-x ")
  (check "reset 后 navigable 为空且 selected 回 -1"
         (and (= -1 (eikonal.smex:smex-session-selected session))
              (let* ((cursor (eikonal.smex::smex-session-cursor session))
                     (location (eikonal.focus:cursor-location cursor)))
                (zerop (length (eikonal.focus:list-navigable-rows
                                (eikonal.focus:location-navigable location))))))))

(format t "~&@@@ SMEX-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SMEX-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SMEX-FOCUS-FAILED~%") (uiop:quit 1)))
