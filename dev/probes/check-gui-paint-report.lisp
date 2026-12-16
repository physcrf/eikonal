;;; check-gui-paint-report.lisp --- GE1.1：一次给出「画了什么 / 推了什么 / 差集」。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-gui-paint-report.lisp
;;;
;;; 2026-12-14 的残影排查每一轮都要手挂 `%NOTIFY-IMAGE-UPDATED` 与
;;; `CAPTURE-MIRROR-FRAME` 的 wrapper，再手拼「画了整块、只推了一条带」。这条探针
;;; 用同一份 fixture 验证新报告：200 条消息的转录区，滚一下，然后只排一条 14x30 的
;;; `:REFRESH` damage（残影票里的真实手势）并 flush。
;;;
;;; 判据（同一份探针在 HEAD 与基线 `7a03ed10` 上跑）：
;;;   A. 窄带 :REFRESH 之后，**整块窗格必须仍在「已推或待推」的范围里**：HEAD 的
;;;      整块刷新会把整个窗格标脏（pending 覆盖窗格）→ 绿；基线只标那条带 → 红。
;;;   B. HEAD 上报告 `:UNPRESENTED` 必须为空，且 `:PENDING` 覆盖窗格。
;;;   C. 记录器默认关，`enable:true` 之后才开。
;;;
;;; 基线跑法：eikonal `7a03ed10` 的 detached worktree + 同一份探针（报告不存在时
;;; 自动跳过 B/C，只验 A）。手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-paint-report-probe-state/"
                                     (uiop:temporary-directory)))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
;;; --- 可选：用旧 clim 跑基线（CLIM_REV=<rev>） --------------------------------

(defun probe-clim-worktree (rev)
  "把工作区里 eikonal.clim 的 REV 检出到临时 worktree（缓存复用），返回目录。"
  (let* ((workspace (let ((override (uiop:getenv "EIKONAL_WORKSPACE")))
                      (if (and override (plusp (length override)))
                          (uiop:ensure-directory-pathname override)
                          (uiop:pathname-parent-directory-pathname
                           (truename (merge-pathnames
                                      "../../" (directory-namestring *load-truename*)))))))
         (clim (merge-pathnames "eikonal.clim/" workspace))
         (dir (merge-pathnames (format nil "eikonal-clim-~a/" rev)
                               (uiop:temporary-directory))))
    (unless (probe-file (merge-pathnames "eikonal.clim.asd" dir))
      (when (uiop:directory-exists-p dir)
        (uiop:delete-directory-tree dir :validate t))
      (let ((output (uiop:run-program
                     (list "git" "-C" (namestring clim)
                           "worktree" "add" "--detach" (namestring dir) rev)
                     :output '(:string :stripped t) :error-output :output
                     :ignore-error-status t)))
        (unless (probe-file (merge-pathnames "eikonal.clim.asd" dir))
          (error "不能检出 eikonal.clim ~a 的 worktree：~a" rev output))))
    dir))

(defun probe-register-clim-worktree (rev)
  "把 REV 的 clim worktree 的 asd 目录放到 asdf 中央仓库最前面。"
  (let* ((dir (probe-clim-worktree rev))
         (directories (cl-user::asd-directories dir)))
    (dolist (directory directories)
      (pushnew directory asdf:*central-registry* :test #'equal))
    (format t "~&@@@ 参考：clim ~a 从 worktree ~a 加载（~d 个 asd 目录）~%"
            rev (namestring dir) (length directories))
    dir))

(let ((rev (uiop:getenv "CLIM_REV")))
  (when (and rev (plusp (length rev)))
    (probe-register-clim-worktree (string-trim " " rev))))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun probe-frame-mirror (frame)
  (let ((top (and frame (eikonal.clim:frame-top-level-sheet frame))))
    (and top
         (or (eikonal.clim:sheet-direct-mirror top)
             (let ((ancestor (eikonal.clim:sheet-mirrored-ancestor top)))
               (and ancestor (eikonal.clim:sheet-direct-mirror ancestor)))))))

(defun probe-pane-window-rect (pane)
  "PANE 的 sheet 区域映射到窗口坐标的圆整矩形。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle*
       (eikonal.clim:transform-region
        (eikonal.clim:sheet-native-transformation pane)
        (eikonal.clim:sheet-region pane)))
    (list (round x1) (round y1) (round x2) (round y2))))

(defun probe-mirror-pending (mirror)
  "镜像当前脏区（下次 present 会推的那块）的圆整矩形。"
  (let ((dirty (and mirror
                    (ignore-errors
                      (eikonal.clim.render:image-dirty-region mirror)))))
    (when (and dirty (not (eq dirty eikonal.clim:+nowhere+)))
      (multiple-value-bind (x1 y1 x2 y2)
          (ignore-errors (eikonal.clim:bounding-rectangle* dirty))
        (when (and x1 y1 x2 y2)
          (list (floor x1) (floor y1) (ceiling x2) (ceiling y2)))))))

(defun probe-covered-p (rect cover)
  (and cover
       (<= (first cover) (first rect))
       (<= (second cover) (second rect))
       (>= (third cover) (third rect))
       (>= (fourth cover) (fourth rect))))

(defun probe-report (frame &key enable)
  "Call the in-tree paint report when the image has it (HEAD only)."
  (let ((symbol (find-symbol "PLATFORM-PAINT-REPORT" "EIKONAL.EDITOR.PLATFORM")))
    (when (and symbol (fboundp symbol))
      (funcall (symbol-function symbol) frame :limit 200 :enable enable))))

(defun probe-synthetic-mismatch (frame pane)
  "Force a narrow present while a whole-pane paint is claimed, then read the report.

This is the report's diff-logic unit test (not the historical ghost fixture):
PAINTED is the whole pane, PRESENTED is a 14x30 band, so UNPRESENTED must be the
pane rectangle.  It works because NOTE-SHEET-REGION-PAINTED takes the region to
mark and CAPTURE-MIRROR-FRAME stages exactly the dirty region."
  (let ((painted (probe-pane-window-rect pane))
        (mirror (probe-frame-mirror frame)))
    ;; 先把还没推的整窗脏区推掉（这次 capture 会记一条整帧 present），再清记录器，
    ;; 否则那条整帧 present 会盖住后面的窄带。
    (when mirror
      (ignore-errors
        (funcall (eikonal.editor.platform::%sdl-backend-function
                  "CAPTURE-MIRROR-FRAME" mirror)
                 mirror)))
    (eikonal.clim.render:paint-recorder-clear)
    (eikonal.editor.surface:paint-trace-clear)
    (eikonal.editor.surface::record-paint-event frame pane :refresh :probe-band
                                               (eikonal.clim:sheet-region pane))
    ;; 离屏没有真正的 presenter，CAPTURE-MIRROR-FRAME 会因 fresh 而 stage 整帧；
    ;; 所以这里直接往记录器写一条「窄带 present」（窗口坐标），单测报告的差集逻辑。
    (eikonal.clim.render:note-mirror-paint
     :present mirror (eikonal.clim:make-bounding-rectangle 8 40 22 70) :staged t)
    (let ((report (probe-report frame)))
      (list :painted painted
            :report report
            :unpresented (getf report :unpresented)
            :presented (getf report :presented)))))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-paint-report :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (or (eikonal.editor.chat::frame-chat-session frame)
                       (eikonal.chat:chat-session-for-anchor
                        (eikonal.editor.chat:frame-chat-anchor frame))))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (mirror (cl-user::probe-frame-mirror frame)))
        (setf (eikonal.editor.chat::frame-chat-session frame) chat)
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 200)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :force-follow t)
        (sleep 0.2)
        ;; 先把首帧留下的整窗脏区推掉（stage 一次），否则它会把后面那条窄带
        ;; 并成整窗，测不出「只标了那条带」。
        (when mirror
          (ignore-errors
            (funcall (eikonal.editor.platform::%sdl-backend-function
                      "CAPTURE-MIRROR-FRAME" mirror)
                     mirror)))
        ;; 记录器默认关：先读一次，再显式开。
        (let ((before (cl-user::probe-report frame)))
          (cl-user::probe-report frame :enable t)
          ;; 滚一下，再只排一条 14x30 的 :REFRESH damage（残影手势）。
          (let* ((session (eikonal.editor.surface:document-surface-session pane))
                 (state (and session (eikonal.base:session-view-state session))))
            (when state
              (setf (eikonal.base:view-state-scroll state) 1200)))
          (format t "~&@@@ 参考：flush 前 pending ~s~%" (cl-user::probe-mirror-pending mirror))
          (eikonal.clim:damage-sheet
           pane (eikonal.clim:make-bounding-rectangle 8 8 22 38)
           :role :refresh :source :probe-paint-report)
          (eikonal.clim:flush-damage pane)
          (format t "~&@@@ 参考：flush 后 pending ~s~%" (cl-user::probe-mirror-pending mirror))
          (sleep 0.2)
          (let* ((painted (cl-user::probe-pane-window-rect pane))
                 (pending (cl-user::probe-mirror-pending mirror))
                 (report (cl-user::probe-report frame))
                 ;; 第二个场景（round 7/9 的流式手势）：停跟底、改滚动量，只走
                 ;; display（不排 :refresh）。HEAD 的 display 在滚动量变过时先擦
                 ;; 整块再画；基线 7a03ed10 只把新位置的文字画上去，脏区只剩文字带。
                 (display-pending
                   (progn
                     (when mirror
                       (ignore-errors
                         (funcall (eikonal.editor.platform::%sdl-backend-function
                                   "CAPTURE-MIRROR-FRAME" mirror)
                                  mirror)))
                     (let* ((session (eikonal.editor.surface:document-surface-session pane))
                            (state (and session
                                        (eikonal.base:session-view-state session))))
                       (when state
                         (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
                         (setf (eikonal.base:view-state-scroll state)
                               (max 0 (- (or (eikonal.base:view-state-scroll state) 0)
                                         300)))))
                     (eikonal.editor.surface:document-surface-display frame pane)
                     (cl-user::probe-mirror-pending mirror))))
            (setf cl-user::*out*
                  (list :painted painted
                        :pending pending
                        :covered (cl-user::probe-covered-p painted pending)
                        :display-pending display-pending
                        :display-covered (cl-user::probe-covered-p painted display-pending)
                        :recorder-before before
                        :report report))
            ;; 报告差集逻辑的合成单测（HEAD 才有报告）。
            (when report
              (setf (getf cl-user::*out* :synthetic)
                    (cl-user::probe-synthetic-mismatch frame pane))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "paint report probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-panes *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-paint-report))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "paint-report 探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let ((report (getf *out* :report)))
           (format t "~&@@@ 参考：painted ~s / pending ~s / covered ~s~%"
                   (getf *out* :painted) (getf *out* :pending)
                   (getf *out* :covered))
           (format t "~&@@@ 参考：display-only 场景 pending ~s / covered ~s~%"
                   (getf *out* :display-pending) (getf *out* :display-covered))
           (when report
             (format t "~&@@@ 参考：报告 enabled=~s pending=~s unpresented=~s~%"
                     (getf report :enabled) (getf report :pending)
                     (getf report :unpresented)))
           (check "窄带 :REFRESH 之后整块窗格仍在已推/待推范围里"
                  (getf *out* :covered)
                  (format nil "painted=~s pending=~s"
                          (getf *out* :painted) (getf *out* :pending)))
           (check "display-only 改滚动后整块窗格仍在已推/待推范围里"
                  (getf *out* :display-covered)
                  (format nil "painted=~s pending=~s"
                          (getf *out* :painted) (getf *out* :display-pending)))
           (when report
             (check "报告 enable 之后记录器是开的"
                    (getf report :enabled))
             (check "报告的 UNPRESENTED 为空"
                    (null (getf report :unpresented))
                    (format nil "unpresented=~s" (getf report :unpresented)))
             (check "报告的 PENDING 覆盖整块窗格"
                    (probe-covered-p (getf *out* :painted) (getf report :pending))
                    (format nil "painted=~s report-pending=~s"
                            (getf *out* :painted) (getf report :pending)))
             (check "enable 之前记录器是关的"
                    (null (getf (getf *out* :recorder-before) :enabled))))
           (let ((synthetic (getf *out* :synthetic)))
             (when synthetic
               (format t "~&@@@ 参考：合成窄带 presented=~s unpresented=~s~%"
                       (getf synthetic :presented) (getf synthetic :unpresented))
               (check "合成窄带：报告给出非空 UNPRESENTED"
                      (and (getf synthetic :unpresented)
                           (= 1 (length (getf synthetic :unpresented))))
                      (format nil "unpresented=~s" (getf synthetic :unpresented)))
               (check "合成窄带：两侧矩形都在"
                      (and (getf synthetic :painted) (getf synthetic :presented))
                      (format nil "painted=~s presented=~s"
                              (getf synthetic :painted)
                              (getf synthetic :presented))))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.2))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    (when (and state (search "eikonal-paint-report-probe-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))

(format t "~&@@@ paint-report 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
