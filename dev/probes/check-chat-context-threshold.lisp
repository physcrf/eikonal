;;; check-chat-context-threshold.lisp --- 状态行上下文变红阈值跟随后端压缩策略。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-context-threshold.lisp
;;;
;;; 用户 2026-12-15：Eikonal harness 把自动压缩阈值调到 0.2（20%），状态行却写死
;;; 80% 变红，压缩早已介入时界面完全没提示。后端随 turn-context 上报实际阈值，
;;; 状态行优先生效；旧会话/不报阈值的后端退回 80%。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

;; UI 层：上报的阈值优先，缺省回 80。
(check "未上报阈值时 17% 不告急"
       (not (eikonal.editor.chat:chat-context-urgent-p
             (list :used 176650 :window 1000000))))
(check "未上报阈值时 85% 告急（旧行为）"
       (eikonal.editor.chat:chat-context-urgent-p
        (list :used 850000 :window 1000000)))
(check "上报 20% 阈值时 25% 告急（旧显示不会红）"
       (eikonal.editor.chat:chat-context-urgent-p
        (list :used 250000 :window 1000000 :compact-threshold-percent 20)))
(check "上报 20% 阈值时 17% 不告急（不提前红）"
       (not (eikonal.editor.chat:chat-context-urgent-p
             (list :used 176650 :window 1000000 :compact-threshold-percent 20))))
(check "阈值 0 不因缺项 crash，仍按实际百分比判断"
       (not (eikonal.editor.chat:chat-context-urgent-p
             (list :used 0 :window 1000000 :compact-threshold-percent 20))))

;; Harness 层：Eikonal 默认策略（threshold-ratio 0.2）必须报成 20。
(let ((backend (make-instance 'eikonal.chat.harness::harness.chat.backend
                              :profile :standard)))
  (check "Eikonal 默认 harness 压缩阈值上报为 20%"
         (= 20 (eikonal.chat.harness::harness.compact-threshold-percent backend))
         (format nil "~s" (eikonal.chat.harness::harness.compact-threshold-percent backend)))
  (let ((custom (make-instance 'eikonal.chat.harness::harness.chat.backend
                               :profile :standard
                               :config-overrides
                               (list :compaction-policy
                                     (list :threshold-ratio 0.35)))))
    (check "调用方覆盖压缩阈值时上报跟随覆盖值"
           (= 35 (eikonal.chat.harness::harness.compact-threshold-percent custom))
           (format nil "~s" (eikonal.chat.harness::harness.compact-threshold-percent custom)))))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-CONTEXT-THRESHOLD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-CONTEXT-THRESHOLD-FAILED~%") (uiop:quit 1)))
