;;; check-chat-context-threshold.lisp --- 状态行上下文黄/红分级与压缩阈值。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-context-threshold.lisp
;;;
;;; 状态行：达到 20% 标黄，达到 80% 标红，与压缩阈值无关。
;;; 压缩阈值：自开发/修复档保持 0.2，其他动作空间沿用上游默认 0.8。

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

;; UI 层：固定 20% 黄 / 80% 红。
(check "17% 既不算黄也不算红"
       (let ((context (list :used 176650 :window 1000000)))
         (and (not (eikonal.editor.chat:chat-context-warning-p context))
              (not (eikonal.editor.chat:chat-context-urgent-p context)))))
(check "25% 标黄但不标红"
       (let ((context (list :used 250000 :window 1000000)))
         (and (eikonal.editor.chat:chat-context-warning-p context)
              (not (eikonal.editor.chat:chat-context-urgent-p context)))))
(check "79% 标黄但不标红"
       (let ((context (list :used 790000 :window 1000000)))
         (and (eikonal.editor.chat:chat-context-warning-p context)
              (not (eikonal.editor.chat:chat-context-urgent-p context)))))
(check "85% 标红"
       (eikonal.editor.chat:chat-context-urgent-p
        (list :used 850000 :window 1000000)))
(check "上报 20% 压缩阈值不会让 25% 变红"
       (not (eikonal.editor.chat:chat-context-urgent-p
             (list :used 250000 :window 1000000
                   :compact-threshold-percent 20))))
(check "窗口 0 或缺项不告急"
       (and (not (eikonal.editor.chat:chat-context-warning-p
                  (list :used 0 :window 0)))
            (not (eikonal.editor.chat:chat-context-urgent-p nil))))

;; Harness 层：自开发/修复档 0.2，日常档恢复上游默认 0.8。
(let ((self-dev (make-instance 'eikonal.chat.harness::harness.chat.backend
                               :profile :standard :action-space :runtime-dev))
      (daily (make-instance 'eikonal.chat.harness::harness.chat.backend
                            :profile :standard :action-space :standard))
      (custom (make-instance 'eikonal.chat.harness::harness.chat.backend
                             :profile :standard :action-space :runtime-dev
                             :config-overrides
                             (list :compaction-policy
                                   (list :threshold-ratio 0.35)))))
  (check "自开发档压缩阈值是 20%"
         (= 20 (eikonal.chat.harness::harness.compact-threshold-percent self-dev))
         (format nil "~s" (eikonal.chat.harness::harness.compact-threshold-percent self-dev)))
  (check "日常档恢复默认压缩阈值 80%"
         (= 80 (eikonal.chat.harness::harness.compact-threshold-percent daily))
         (format nil "~s" (eikonal.chat.harness::harness.compact-threshold-percent daily)))
  (check "调用方覆盖压缩阈值时上报跟随覆盖值"
         (= 35 (eikonal.chat.harness::harness.compact-threshold-percent custom))
         (format nil "~s" (eikonal.chat.harness::harness.compact-threshold-percent custom))))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-CONTEXT-THRESHOLD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-CONTEXT-THRESHOLD-FAILED~%") (uiop:quit 1)))
