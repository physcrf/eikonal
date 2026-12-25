;;; check-chat-status-whale-drop.lisp --- 状态行鲸鱼的下沉量不能超过行首图标的基线
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-status-whale-drop.lisp
;;;
;;; 用户 2026-12-15 报：「思考的时候，鲸鱼尾巴的位置有点靠下」。
;;; 用户 2026-12-22 报：「深度求索中的鲸鱼尾巴位置稍微高了一点」。
;;; 用户 2026-12-23 仍报：「eikonal 的鲸鱼尾巴位置还是偏高」。
;;; 用户 2026-12-25 报：「鲸鱼尾巴位置又太靠下了，怎么感觉它的位置在滑动」。
;;;
;;; 状态行鲸鱼（+CHAT-STATUS-WHALE-DROP+）在 2026-11-04 被按方框的 0.28 多往下挪了一截
;;; （18px 方框 ≈ 5px），而行首图标只挪 CHAT-ICON-BASELINE-DROP（方框的 11%，≈ 2px）。
;;; 鲸鱼墨迹上下留白不对称，多出来的那 3px 把整条尾巴压到状态行正文基线下面。
;;;
;;; 2026-12-25 最终把鲸鱼从「按窗格高度居中」改成「按正文行盒居中」：窗格高度按正文
;;; 字号，文字用界面档字号/主题字体，二者本来就不重合（真实配置下 drop=+3 时鲸鱼
;;; 比正文低 4px）。drop 现在只是额外的光学微调，默认必须为 0。
;;;
;;; 注意：本探针只锁常量。量实际墨迹必须加载与真实窗口相同的用户字体配置（例如
;;; ~/.eikonal.d/config.lisp）；不带它的离屏 frame 字体不同，2026-12-25 就因此给出过
;;; 与实际窗口相反的结论。
;;;
;;; 手动探针，不进 make test。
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

(let* ((box eikonal.editor.chat:+chat-icon-box+)
       (drop eikonal.editor.chat:+chat-status-whale-drop+))
  (check "鲸鱼按正文行盒居中，不再叠历史下沉量（drop=0）"
         (zerop drop)
         (format nil "drop=~d box=~d" drop box)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-WHALE-DROP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-WHALE-DROP-FAILED~%") (uiop:quit 1)))
