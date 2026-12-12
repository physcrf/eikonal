;;; 并发刷新探针：多个 worker 同时请求重画，frame 线程按事件合并执行；断言
;;; 没有线程错误、队列最终清空、surface 仍然可用、光标记录仍恰好一条。
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (unless ok (incf *failures*)))

(defun record-children (record)
  (ignore-errors
    (coerce (eikonal.clim:output-record-children record) 'list)))

(defun decoration-caret-count (pane)
  (count :caret (eikonal.clim:pane-decorations pane)
         :key #'eikonal.clim:decoration-role :test #'eq))

(defun content-caret-count (record)
  (let ((count (if (and (typep record 'eikonal.typesetting.clim:typeset-highlight-record)
                        (eq (eikonal.typesetting.clim:typeset-highlight-record-role record)
                            :caret))
                   1
                   0)))
    (dolist (child (record-children record))
      (when child (incf count (content-caret-count child))))
    count))

(defun nil-children (record)
  (let ((count 0))
    (dolist (child (record-children record))
      (if (null child)
          (incf count)
          (incf count (nil-children child))))
    count))

(defun pending-count (pane)
  (if (eikonal.clim:region-equal
       (eikonal.clim:sheet-damage-region pane)
       eikonal.clim:+nowhere+)
      0
      1))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (with-output-to-string (out)
                    (dotimes (i 120) (format out "line ~d~%" i)))))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "paint concurrency")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (loop repeat 100
                        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
                        when (and pane
                                  (eikonal.editor.surface:document-surface-layout pane))
                          return t
                        do (sleep 0.02)))
           (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                  (errors '())
                  (errors-lock (eikonal.clim.sys:make-lock "probe errors"))
                  (threads
                    (loop repeat 4
                          collect (bt:make-thread
                                   (lambda ()
                                     (dotimes (i 200)
                                       (handler-case
                                           (eikonal.editor.surface:document-surface-refresh pane)
                                         (error (e)
                                           (eikonal.clim.sys:with-lock-held (errors-lock)
                                             (push e errors))))))
                                   :name "probe refresh"))))
             ;; 主线程同时移动光标；移动/绘制仍由 frame 线程负责，这里只制造
             ;; 队列压力与共享状态竞争。
             (dotimes (i 120)
               (ignore-errors
                 (eikonal.editor.surface:document-surface-move-caret
                  pane (if (evenp i) :right :left)))
               (sleep 0.001))
             (mapc #'bt:join-thread threads)
             (sleep 0.5)
             (check "worker 刷新无异常" (null errors)
                    (format nil "errors=~d first=~a" (length errors) (first errors)))
             (check "damage 队列最终清空" (zerop (pending-count pane))
                    (format nil "pending=~d" (pending-count pane)))
             (let* ((history (eikonal.clim:stream-output-history pane))
                    (history-carets (content-caret-count history))
                    (decorations (decoration-caret-count pane))
                    (nils (nil-children history)))
               (check "后 content history 里 0 条 caret 记录"
                      (zerop history-carets)
                      (format nil "n=~d" history-carets))
               (check "后 decoration 层恰好一条 :caret"
                      (= 1 decorations)
                      (format nil "n=~d" decorations))
               (check "后 history 没有 NIL 子记录" (zerop nils)
                      (format nil "nil=~d" nils)))
             (check "surface 仍可查询 layout"
                    (not (null (eikonal.editor.surface:document-surface-layout pane))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(probe)
(format t "~&@@@ 并发刷新探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ PAINT-CONCURRENCY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PAINT-CONCURRENCY-FAILED~%") (uiop:quit 1)))
