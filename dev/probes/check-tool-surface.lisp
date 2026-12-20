;;; check-tool-surface.lisp --- SE2.4: 自述工具数从代码生成，不算第二份。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-tool-surface.lisp
;;;
;;; 检查：
;;;   - documentation/generated/tool-surface.md 的各档数量/lisp-inspect op 数与
;;;     +ACTION-SPACE-* / +LISP-INSPECT-OPS+ 一致；
;;;   - 文档引用生成物而不是手写旧数字；
;;;   - 生成检查在生成物过期时明确报 STALE（退出非零）。
;;; 手动探针，不进 make test。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 4096)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(defvar *tool-surface-file* "documentation/generated/tool-surface.md")
(let ((text (read-text *tool-surface-file*)))
  (dolist (mode '(:editor-read :editor-act :runtime-read :standard :runtime-dev
                  :runtime-dev-lite :repair :document))
    (let ((names (eikonal.chat.harness::action-space-allowed-tools mode)))
      (check (format nil "生成物含 ~a 的当前数量 ~d" mode (length names))
             (search (format nil "| `~a` | ~d |"
                             (string-downcase (symbol-name mode))
                             (length names))
                     text))))
  (check "生成物含 lisp-inspect op 当前数量"
         (search (format nil "`lisp-inspect` ops: ~d"
                         (length eikonal.chat.harness::+lisp-inspect-ops+))
                 text))
  (dolist (name (mapcar #'car eikonal.chat.harness::+lisp-inspect-ops+))
    (check (format nil "生成物含 op ~a" name)
           (search name text))))

(dolist (doc '("documentation/chat.md"
               "documentation/tasks/SE1-self-modification-extension.md"))
  (let ((text (read-text doc)))
    (check (format nil "~a 引用生成物" doc)
           (search "tool-surface.md" text))
    (check (format nil "~a 没有手写旧 op/工具计数" doc)
           (and (not (search "19 个 `lisp-inspect` op" text))
                (not (search "27 个平台工具" text))
                (not (search "24 个平台工具" text))
                t))))

(let* ((harness-contract "../eikonal.harness/docs/platform-contract.md"))
  (when (probe-file harness-contract)
    (let ((text (read-text harness-contract)))
      (check "harness 平台契约引用生成物"
             (search "documentation/generated/tool-surface.md" text))
      (check "harness 平台契约无 27 平台工具旧数"
             (and (not (search "27 个平台工具" text))
                  (not (search "27 个名字" text))
                  t)))))

(defun run-tool-surface (extra-env)
  (let ((command
          (format nil "cd ~s && ~@[~a ~]sbcl --non-interactive --disable-debugger --load dev/tools/tool-surface.lisp 2>&1; echo EXIT:$?"
                  (namestring (uiop:getcwd))
                  extra-env)))
    (uiop:run-program (list "bash" "-lc" command)
                      :output '(:string :stripped t)
                      :ignore-error-status t)))

(let ((out (run-tool-surface "EIKONAL_TOOL_SURFACE_CHECK=1")))
  (check "生成检查对当前生成物通过"
         (and (search "TOOL-SURFACE-OK" out)
              (search "EXIT:0" out)
              t)
         (format nil "~s" out)))

(let* ((tmp (merge-pathnames ".scratch/tool-surface-stale.md" (uiop:getcwd))))
  (ensure-directories-exist tmp)
  (with-open-file (out tmp :direction :output :if-exists :supersede
                           :external-format :utf-8)
    (write-string (read-text *tool-surface-file*) out)
    (terpri out)
    (write-string "stale hand-written count:\n" out))
  (unwind-protect
       (let ((out (run-tool-surface
                   (format nil "EIKONAL_TOOL_SURFACE_CHECK=1 EIKONAL_TOOL_SURFACE_OUT=~s"
                           (namestring tmp)))))
         (check "生成物过期时检查明确报 STALE"
                (and (search "TOOL-SURFACE-STALE" out)
                     (search "EXIT:1" out)
                     t)
                (format nil "~s" out)))
    (ignore-errors (delete-file tmp))))

(format t "~&@@@ 工具面生成物：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
