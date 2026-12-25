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
;;; 判据：2026-12-23 的 drop=+4 太高（底边比正文低 1px），回到 +3（18px 方框）；
;;; 上移不超过方框的 12%，额外下移不超过 5px。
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
       (drop eikonal.editor.chat:+chat-status-whale-drop+)
       (expected (- 4 (max 1 (round (* box 0.06))))))
  ;; 2026-12-16 用户仍报「还是偏低」：实测底边齐平要方框上移方框的 6%（18px 方框 -1px）。
  ;; 2026-12-22 用户报「稍微高了一点」：在前一档上再下移 1px（18px 方框 0）。
  ;; 2026-12-23 用户仍报偏高：墨迹中心再下移 4px（18px 方框 +4）。
  ;; 2026-12-25 用户又报太靠下：回退 1px（18px 方框 +3），底边与正文齐平。
  (check "鲸鱼下沉量 = 2026-12-23 的 +4 回退 1px（18px 方框 +3）"
         (= drop expected)
         (format nil "drop=~d expected=~d box=~d" drop expected box))
  (check "鲸鱼下沉量在合理范围（最多下移 5px，上移不超过方框的 12%）"
         (and (<= drop 5) (>= drop (- (round (* box 0.12)))))
         (format nil "drop=~d box=~d" drop box)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-WHALE-DROP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-WHALE-DROP-FAILED~%") (uiop:quit 1)))
