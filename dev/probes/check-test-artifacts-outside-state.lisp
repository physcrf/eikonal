;;; check-test-artifacts-outside-state.lisp --- screenshots/logs must not go to ~/.eikonal.d.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-test-artifacts-outside-state.lisp
;;;
;;; User 2026-12-16: ~/.eikonal.d still contained screenshots and test logs.
;;; This probe pins the convention: temporary test/probe artifacts go under
;;; /tmp (usually /tmp/eikonal/); runtime diagnostics go to <tmp>/eikonal/logs/.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-root*
  (merge-pathnames (format nil "eikonal-artifacts-probe-~d-~d/"
                           (get-universal-time) (random 1000000))
                   (uiop:temporary-directory)))
(ensure-directories-exist *probe-root*)
(defparameter *probe-workspace* (merge-pathnames "workspace/" *probe-root*))
(defparameter *probe-state* (merge-pathnames "state/" *probe-root*))
(defparameter *probe-cache* (merge-pathnames "cache/" *probe-root*))
(defparameter *probe-temp* (merge-pathnames "tmp/" *probe-root*))
(ensure-directories-exist *probe-workspace*)
(ensure-directories-exist *probe-temp*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *probe-state*)
      (uiop:getenv "XDG_CACHE_HOME") (namestring *probe-cache*)
      (uiop:getenv "TMPDIR") (namestring *probe-temp*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun under-p (path root)
  (let ((path (uiop:ensure-pathname path))
        (root (uiop:ensure-directory-pathname root)))
    (and (uiop:subpathp path root) t)))

(check "诊断目录在 /tmp，不在用户状态目录"
       (let ((directory (eikonal.chat:chat-diagnostic-directory)))
         (and (under-p directory *probe-temp*)
              (not (under-p directory *probe-state*))
              (not (search "/.eikonal.d/" (namestring directory))))))

(check "默认截图路径在 /tmp/eikonal/screenshots，不在状态目录"
       (let ((path (namestring
                    (eikonal.editor.platform:default-screenshot-path :png))))
         (and (search "/eikonal/screenshots/screenshot-" path)
              (under-p path *probe-temp*)
              (not (search "/.eikonal.d/" path)))))

(check "截图路径允许 /tmp 与会话工作区，拒绝状态目录"
       (let ((temp (merge-pathnames "eikonal/screenshots/shot.png"
                                    *probe-temp*))
             (workspace (merge-pathnames ".scratch/screenshots/shot.png"
                                         *probe-workspace*))
             (state (merge-pathnames "screenshots/shot.png"
                                     (merge-pathnames ".eikonal.d/"
                                                      (user-homedir-pathname)))))
         (and (eikonal.editor.platform::%screenshot-path-allowed-p
               temp *probe-workspace*)
              (eikonal.editor.platform::%screenshot-path-allowed-p
               workspace *probe-workspace*)
              (not (eikonal.editor.platform::%screenshot-path-allowed-p
                    state *probe-workspace*)))))

(check "run-probe 的 worktree/state 临时根在 /tmp"
       (under-p (eikonal.chat.harness::%probe-state-root) *probe-temp*))

(check "eval/版面/启动诊断都写到 /tmp 日志目录"
       (let ((paths (list (eikonal.editor.platform:eval-log-path)
                          (eikonal.editor.chat::chat-dump-layout-file)
                          (eikonal.editor.base::startup-frame-state-file))))
         (every (lambda (path)
                  (and (under-p path (eikonal.chat:chat-diagnostic-directory))
                       (not (under-p path *probe-state*))))
                paths)))

(check "每回合收尾清单包含测试产物路径规则"
       (some (lambda (line)
               (and (stringp line)
                    (search "/tmp" line)
                    (search "~/.eikonal.d/" line)))
             eikonal.chat.harness::+finishing-checklist+))

(check "模式证据段包含测试产物路径规则"
       (let ((text (concatenate 'string
                                eikonal.chat.harness::+mode-evidence-text+
                                eikonal.chat.harness::+mode-lite-evidence-text+)))
         (and (search "/tmp" text)
              (search "~/.eikonal.d/" text))))

(format t "~&@@@ ARTIFACT-PATH：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(ignore-errors (uiop:delete-directory-tree *probe-root* :validate t))
(if (zerop *failures*)
    (progn (format t "~&@@@ ARTIFACT-PATH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ARTIFACT-PATH-FAILED~%") (uiop:quit 1)))
