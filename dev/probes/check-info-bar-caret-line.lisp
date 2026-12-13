;;; check-info-bar-caret-line.lisp --- 底栏行号段不许踩到别的包里的同名符号（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-info-bar-caret-line.lisp
;;;
;;; 报告的状态：树文档（`.eikon` / `.md`）页面每重画一次底栏，终端就刷一行
;;;   `重画窗格 INFO-PANE: The function EIKONAL.EDITOR.BASE::DOCUMENT-SURFACE-RESOLVE-CARET is undefined.`
;;; 光标动一下就重画一次，整窗因此卡顿。
;;;
;;; 根因在 `GUI.LISP` 的 `DOCUMENT-SURFACE-CARET-LINE-NUMBER`：它写的是不带包前缀的
;;; `DOCUMENT-SURFACE-RESOLVE-CARET`，而 GUI.LISP 的包是 `EIKONAL.EDITOR.BASE`，
;;; 解析器把这一行读成了 BASE 包里**新造的同名符号**（未定义），而不是
;;; `EIKONAL.EDITOR.SURFACE` 里那个真正的解析入口。
;;;
;;; 探针检查两件事：
;;;   1. 真的调用一次取行号的入口（就是底栏调的那个函数），不许报错；
;;;   2. BASE 包里不许存在自己的同名影子符号 —— 只有两处都过，底栏才真的恢复。
;; 用探针自己的位置找 dev/：`run-probe --rev` 会把探针拷进 worktree，
;; 写死主仓库绝对路径的话，rev 半场其实测的还是主仓库（绿得没有意义）。
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (unless ok (incf *failures*)))

(defun text-of (condition)
  (and condition (princ-to-string condition)))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (format nil "alpha~%beta~%gamma~%")))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "info bar caret line")))
    (unwind-protect
         (let ((pane (loop repeat 150
                           for p = (eikonal.editor.base::document-editor-editor-pane frame)
                           when (and p (eikonal.editor.surface:document-surface-layout p))
                             return p
                           do (sleep 0.02))))
           (check "编辑器窗格与版面就绪" (not (null pane)))
           ;; ① 影子符号：BASE 包里若有同名符号，它必须就是 SURFACE 那个。
           (let ((shadow (find-symbol "DOCUMENT-SURFACE-RESOLVE-CARET"
                                      "EIKONAL.EDITOR.BASE"))
                 (real (find-symbol "DOCUMENT-SURFACE-RESOLVE-CARET"
                                    "EIKONAL.EDITOR.SURFACE")))
             (check "BASE 包里没有同名影子符号"
                    (or (null shadow) (eq shadow real))
                    (format nil "shadow=~s real=~s" shadow real)))
           ;; ② 真的走一次底栏取行号的路径。
           (when pane
             (eikonal.editor.surface:document-surface-goto-position
              pane (eikonal.document:make-document-position 1 1))
             (eikonal.editor.surface:document-surface-refresh pane)
             (let ((condition nil)
                   (line :none))
               (handler-case
                   (setf line (eikonal.editor.base::document-surface-caret-line-number pane))
                 (error (c) (setf condition c)))
               (check "取光标视觉行不报错"
                      (null condition)
                      (text-of condition))
               (check "视觉行是从 1 起的整数"
                      (or (null line) (and (integerp line) (plusp line)))
                      (format nil "line=~s" line)))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(handler-case (probe)
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 失败 探针自身中断~@[  ~a~]~%" (text-of condition))))

(format t "~&@@@ 底栏行号探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ INFO-BAR-CARET-LINE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INFO-BAR-CARET-LINE-FAILED~%") (uiop:quit 1)))
