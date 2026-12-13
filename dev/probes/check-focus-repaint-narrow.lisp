;;; 焦点切换的重画范围：文档窗格只该排光标那一块，不该整块窗格重画。
;;;
;;; 2026-12-13 用户报「ESC 开聊天面板之后按 M-方向键，卡一下光标才动」：活窗口实测
;;; 一次焦点切换里编辑区整块重画 106ms、对话转录 40ms、两个 info 窗格 22ms。
;;; 这里验的是**契约**：`DOCUMENT-SURFACE-REPAINT-FOCUS-PANE` 对普通文档窗格必须答
;;; `:CARET`（只排光标那一块），而且排完之后 decoration 层仍然是「恰好一条 :caret、
;;; 没有旧的高亮记录」—— 窄重画不能把光标状态弄丢。
;;;
;;; 注：离屏子进程里 `REDISPLAY-FRAME-PANE` 不重录输出记录，所以这里的重画量只能看
;;; 契约，不能看记录数；毫秒数要重启后在真窗口里用 `editor-act input` 的 elapsed 验。
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(ql:quickload "eikonal.editor" :silent t)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%"
          (if ok "通过" "失败") name detail)
  (finish-output))

(defun text-of (thing)
  (and thing (princ-to-string thing)))

(defun record-children (record)
  (ignore-errors
    (coerce (eikonal.clim:output-record-children record) 'list)))

(defun old-highlights (record &optional acc)
  "内容 history 里残留的旧 caret/selection 高亮记录（必须没有）。"
  (let ((acc (or acc '())))
    (when (and (typep record 'eikonal.typesetting.clim:typeset-highlight-record)
               (member (eikonal.typesetting.clim:typeset-highlight-record-role record)
                       '(:caret :caret-inactive :preview-caret :selection)))
      (push record acc))
    (dolist (child (record-children record))
      (when child
        (setf acc (old-highlights child acc))))
    acc))

(defun caret-decorations (pane)
  (remove-if-not (lambda (decoration)
                   (eq (eikonal.clim:decoration-role decoration) :caret))
                 (eikonal.clim:pane-decorations pane)))

(defun text-lines (n)
  (with-output-to-string (out)
    (loop for i from 1 to n
          do (format out "line ~d: alpha beta gamma delta epsilon~%" i))))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string (text-lines 200)))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "focus repaint")))
    (unwind-protect
         (progn
           (check "编辑器窗格与版面就绪"
                  (loop repeat 100
                        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
                        when (and pane
                                  (eikonal.editor.surface:document-surface-layout pane))
                          return t
                        do (sleep 0.02)))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
             (eikonal.editor.surface:document-surface-goto-position
              pane (eikonal.document:make-document-position 1 2))
             (eikonal.editor.surface:document-surface-refresh pane)
             (check "编辑窗格挂在窗口上"
                    (eikonal.clim:sheet-grafted-p pane)
                    (format nil "grafted=~s" (eikonal.clim:sheet-grafted-p pane)))
             (check "光标有矩形（窄重画的前提）"
                    (and (eikonal.editor.surface:document-surface-caret-rect pane) t))
             ;; ① 契约：焦点切换对文档窗格走窄重画。
             (let ((decision (handler-case
                                 (eikonal.editor.surface::document-surface-repaint-focus-pane
                                  pane)
                               (error (condition) (text-of condition)))))
               (check "焦点切换走光标窄重画（:CARET）"
                      (eq decision :caret)
                      (format nil "decision=~s" decision)))
             ;; ② 窄重画之后光标状态没丢：恰好一条 :caret decoration，内容里没有旧高亮。
             (eikonal.editor.surface:refresh-focus-panes frame nil pane)
             (check "焦点切换后 decoration 层恰好一条 :caret"
                    (= 1 (length (caret-decorations pane)))
                    (format nil "n=~d" (length (caret-decorations pane))))
             (check "焦点切换后内容 history 里没有旧的高亮记录"
                    (null (old-highlights (eikonal.clim:stream-output-history pane))))
             ;; ③ 不是文档窗格的 sheet 交回调用方。
             (let ((other (handler-case (eikonal.clim:frame-panes frame)
                            (error () nil))))
               (check "非文档窗格交回调用方整块重画"
                      (null (handler-case
                                (eikonal.editor.surface::document-surface-repaint-focus-pane
                                 other)
                              (error (condition) (text-of condition))))
                      (format nil "other=~s" (and other (type-of other)))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(handler-case (probe)
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 失败 探针自身中断  ~a~%" (text-of condition))))

(format t "~&@@@ 焦点重画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-REPAINT-NARROW-OK~%") (finish-output) (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-REPAINT-NARROW-FAILED~%") (finish-output) (uiop:quit 1)))
