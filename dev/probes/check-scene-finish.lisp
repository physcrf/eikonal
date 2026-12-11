;;; check-scene-finish.lisp --- editor {op:"scene"} and editor {op:"finish"}.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-scene-finish.lisp
;;;
;;; 1. SCENE names the target: image id/boot mode, window, focus, composer
;;;    card/input geometry (ring, inner, region, expanded, task-bar).
;;; 2. SCENE-TEXT puts those facts in one block.
;;; 3. FINISH accepts a complete L3 UI claim with a real screenshot, and rejects
;;;    an L2 UI claim, an L3 claim without a restart, a missing screenshot, and
;;;    missing fields.
;;;
;;; Manual probe; not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *scene* nil)
(defvar *scene-text* nil)
(defvar *shot* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

;;; ---------------------------------------------------------------------------
;;; finish: build the JSON object the tool would receive
;;; ---------------------------------------------------------------------------

(defun finish-args (&key (bug "probe bug")
                         (kind "ui")
                         (level "L3")
                         (reproduced "cold start; focus input; type x")
                         (restarted t)
                         (before "parent: 4 corner pixels missing")
                         (after "HEAD: 16/16 checks pass")
                         (probe-name "check-composer-corners.lisp")
                         (probe-parent "red: 4 missing pixels")
                         (probe-head "green: 16/16")
                         (screenshot nil))
  (list "bug" bug
        "kind" kind
        "level" level
        "reproduced" reproduced
        "restarted" restarted
        "before" before
        "after" after
        "probe_name" probe-name
        "probe_parent" probe-parent
        "probe_head" probe-head
        "screenshot" screenshot))

(defun finish-verdict (args)
  (multiple-value-list
   (eikonal.chat.harness::%editor-finish-verdict args)))

(defun accepted-p (args)
  (first (finish-verdict args)))

(defun reason-text (args)
  (let ((reasons (third (finish-verdict args))))
    (format nil "~{~a~^; ~}" reasons)))

;;; ---------------------------------------------------------------------------

(unwind-protect
     (progn
       (check "editor 的 op 表含 paint-trace"
              (assoc "paint-trace"
                     eikonal.chat.harness::+editor-read-ops+
                     :test #'string=))
       (check "paint-trace 的定义在"
              (fboundp 'eikonal.chat.harness::%editor-tool-paint-trace-definition))
       (check "editor 的 op 表含 scene/finish/verify"
              (every (lambda (op)
                       (member op
                               (mapcar #'car
                                       eikonal.chat.harness::+editor-read-ops+)
                               :test #'string=))
                     '("scene" "finish" "verify")))
       (check "scene/finish/verify 定义都在"
              (every #'fboundp
                     '(eikonal.chat.harness::%editor-tool-scene-definition
                       eikonal.chat.harness::%editor-tool-finish-definition
                       eikonal.chat.harness::%editor-tool-verify-definition
                       eikonal.chat.harness::%editor-tool-verify-run-definition)))
       (check "editor-act 的 op 表含 verify-run"
              (assoc "verify-run"
                     eikonal.chat.harness::+editor-act-ops+
                     :test #'string=))
       (let ((allow (getf (eikonal.chat.harness::%verifier-tool-filter) :allow)))
         (check "verifier 的 tool-filter 是严格只读"
                (and (find "editor" allow :test #'string=)
                     (find "run-probe" allow :test #'string=)
                     (not (find "editor-act" allow :test #'string=))
                     (not (find "write" allow :test #'string=))
                     (not (find "edit" allow :test #'string=))
                     (not (find "bash" allow :test #'string=)))
                (format nil "~s" allow)))
       (check "verify-run 对不完整 claim 不 spawn"
              (search "cannot build a verifier prompt"
                      (eikonal.chat.harness::%editor-verify-run-text
                       (finish-args :bug nil) nil)))
       (check "verify-run 依赖的 subagent API 在"
              (and (fboundp 'eikonal.harness.native.subagent:subagent-runtime-start)
                   (fboundp 'eikonal.harness.native.tool-subagent:settle-foreground-run)))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scene-finish probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       ;; --- scene ---------------------------------------------------------
       (setf *scene*
             (eikonal.editor.platform:editor-call-on-frame
              *frame*
              (lambda ()
                (eikonal.editor.platform::platform-scene *frame*))
              :seconds 10))
       (setf *scene-text*
             (eikonal.editor.platform::platform-scene-text *scene*))
       (let* ((image (getf *scene* :image))
              (window (getf *scene* :window))
              (composer (getf *scene* :composer)))
         (check "scene 有 image identity"
                (and image (getf image :image-id) (getf image :boot-mode))
                (format nil "~s" (and image (list :id (getf image :image-id)
                                                  :mode (getf image :boot-mode)))))
         (check "scene 有窗口尺寸"
                (and window
                     (plusp (or (getf window :width) 0))
                     (plusp (or (getf window :height) 0)))
                (format nil "~s" window))
         (check "scene 有 composer 几何"
                (and composer
                     (or (getf composer :ring) (getf composer :region)))
                (format nil "~s" composer))
         (let ((frame (getf *scene* :frame)))
           (check "scene 有帧几何（sheet + overflow）"
                  (and frame
                       (getf (getf frame :sheet) :width)
                       (plusp (getf (getf frame :sheet) :width)))
                  (format nil "~s" (and frame (getf frame :sheet)))))
         (check "scene-text 含 Frame 行"
                (search "Frame: sheet=" *scene-text*)
                nil)
         (check "scene-text 含 Image/Window/Composer"
                (and (search "Image:" *scene-text*)
                     (search "Window:" *scene-text*)
                     (search "Composer:" *scene-text*))
                (subseq *scene-text* 0 (min 240 (length *scene-text*))))
         (let ((summary
                 (eikonal.editor.platform:platform-ui-summary-text
                  (eikonal.editor.platform:editor-call-on-frame
                   *frame*
                   (lambda ()
                     (eikonal.editor.platform::platform-ui-state
                      *frame* :records nil :trace 0))
                   :seconds 10))))
           (check "turn prompt 的 UI 块含 Image 行"
                  (and (search "Image: mode=" summary)
                       (search "hot=no" summary))
                  (subseq summary 0 (min 160 (length summary))))))
       ;; --- screenshot (finish needs a real path) --------------------------
       (let* ((dir (merge-pathnames "../.scratch/lead-scene/"
                                    (uiop:getcwd)))
              (_ (ensure-directories-exist dir))
              (path (merge-pathnames "scene.ppm" dir)))
         (declare (ignore _))
         (setf *shot* (eikonal.editor.platform::frame-screenshot
                       *frame* :path path :format :ppm))
         ;; finish requires the .scene.sexp sidecar (EV1).  The snapshot tool
         ;; writes it; a direct FRAME-SCREENSHOT call must do the same or the
         ;; probe tests a state the agent cannot produce.
         (eikonal.editor.platform::platform-write-screenshot-scene
          (getf *shot* :path) *scene*)
         (check "真窗口截图写出" (probe-file (getf *shot* :path))
                (format nil "~s" *shot*)))
       ;; --- finish: accepted / rejected ------------------------------------
       (let ((shot (getf *shot* :path)))
         ;; The screenshot-evidence gate is testable without an execution
         ;; context: hand it the live scene directly.  This is where the
         ;; window/frame checks (2026-12-11) live.
         (let ((current (eikonal.editor.platform:editor-call-on-frame
                         *frame*
                         (lambda () (eikonal.editor.platform::platform-scene *frame*))
                         :seconds 10)))
           (multiple-value-bind (info reasons)
               (eikonal.chat.harness::%finish-screenshot-evidence shot nil current)
             (check "finish 截图证据：同窗口通过" (and info (null reasons)) reasons))
           (let ((other (copy-tree current)))
             (setf (getf (getf other :window) :width) 9999)
             (multiple-value-bind (info reasons)
                 (eikonal.chat.harness::%finish-screenshot-evidence shot nil other)
               (check "finish 截图证据：窗口不一致被拒"
                      (and (null info) reasons)
                      reasons))))
         ;; The full verdict resolves the current scene through an execution
         ;; context; an offscreen probe has no bridge, so only assert the
         ;; accept path when one exists.
         (if (eikonal.chat:editor-bridge-active-p)
             (check "finish 接受完整的 L3 UI 声明"
                    (accepted-p (finish-args :screenshot shot))
                    (reason-text (finish-args :screenshot shot)))
             (format t "~&@@@ 跳过 finish 接受路径（离屏探针没有 execution context/bridge；活窗用 editor {op:finish} 验收）~%"))
         (check "finish 拒绝 L2 UI 声明"
                (not (accepted-p (finish-args :level "L2" :screenshot shot)))
                (reason-text (finish-args :level "L2" :screenshot shot)))
         (check "finish 拒绝 L3 但没有重启"
                (not (accepted-p (finish-args :restarted nil :screenshot shot)))
                (reason-text (finish-args :restarted nil :screenshot shot)))
         (check "finish 拒绝不存在的截图"
                (not (accepted-p (finish-args :screenshot "/no/such/file.png")))
                (reason-text (finish-args :screenshot "/no/such/file.png")))
         (check "finish 拒绝缺字段"
                (not (accepted-p (finish-args :bug nil)))
                (format nil "~s" (second (finish-verdict (finish-args :bug nil)))))
         (check "finish 接受纯层的 L2 声明（不要求截图）"
                (accepted-p (finish-args :kind "pure" :level "L2" :restarted nil))
                (reason-text (finish-args :kind "pure" :level "L2" :restarted nil)))
         (let ((verify (eikonal.chat.harness::%editor-verify-text
                        (finish-args :screenshot shot))))
           (if (eikonal.chat:editor-bridge-active-p)
               (check "verify 生成 fresh-context 验收 prompt"
                      (and (search "You are a verifier" verify)
                           (search "VERDICT: PASS|FAIL" verify)
                           (search "check-composer-corners.lisp" verify)
                           (search "cold start" verify))
                      (subseq verify 0 (min 300 (length verify))))
               (format t "~&@@@ 跳过 verify 生成路径（没有 execution context）~%"))
           (check "verify 拒绝不完整的声明"
                  (search "cannot build a verifier prompt"
                          (eikonal.chat.harness::%editor-verify-text
                           (finish-args :bug nil :screenshot shot)))
                  nil))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (when (and *shot* (getf *shot* :path))
    (ignore-errors (delete-file (getf *shot* :path)))))

(format t "~&@@@ SCENE-FINISH：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ SCENE-FINISH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SCENE-FINISH-FAILED~%") (uiop:quit 1)))
