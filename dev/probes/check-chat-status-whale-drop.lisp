;;; check-chat-status-whale-drop.lisp --- 状态行鲸鱼的下沉量不能超过行首图标的基线
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-status-whale-drop.lisp
;;;
;;; 用户 2026-12-15 报：「思考的时候，鲸鱼尾巴的位置有点靠下」。
;;;
;;; 状态行鲸鱼（+CHAT-STATUS-WHALE-DROP+）在 2026-11-04 被按方框的 0.28 多往下挪了一截
;;; （18px 方框 ≈ 5px），而行首图标只挪 CHAT-ICON-BASELINE-DROP（方框的 11%，≈ 2px）。
;;; 鲸鱼墨迹上下留白不对称，多出来的那 3px 把整条尾巴压到状态行正文基线下面。
;;;
;;; 判据：鲸鱼的下沉量必须等于行首图标那条基线（不再额外往下压），且不超过方框的 12%。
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
       (baseline (eikonal.editor.chat::chat-icon-baseline-drop))
       (expected (max 0 (1- baseline))))
  ;; 2026-12-16 用户仍报「稍微靠下了一点」：再少沉 1px 才落在状态行正文的视觉中线上。
  (check "鲸鱼下沉量 = 行首图标基线 - 1px"
         (= drop expected)
         (format nil "drop=~d expected=~d baseline=~d box=~d"
                 drop expected baseline box))
  (check "鲸鱼下沉量不超过方框的 12%"
         (<= drop (round (* box 0.12)))
         (format nil "drop=~d box=~d" drop box)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-WHALE-DROP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-WHALE-DROP-FAILED~%") (uiop:quit 1)))
