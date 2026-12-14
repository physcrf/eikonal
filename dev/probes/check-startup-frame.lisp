;;; check-startup-frame.lisp --- 冷启动守卫：离屏起一个完整 editor frame，等 panes，退出。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-startup-frame.lisp
;;;   CLIM_REV=235463e ... # 反证：用旧 clim 的 worktree 跑（见下）
;;;
;;; GE1.2（2026-12-14）。2026-12-14 10:40 的启动崩溃只有一个暴露面：冷启动造 pane
;;; 时 `(setf sheet-region)` 撞上 CLIM 的一元 `note-sheet-region-changed`，报
;;; `invalid number of arguments: 1`，frame 起不来。`make smoke` 本来会撞上
;;; （`make-editor-frame` → `generate-panes`），但 smoke 不在日常回路，`repair-verify`
;;; 也不默认跑它。这条探针只做一件事：**起 frame → 等 panes → 退出**，给
;;; `repair-verify` 当 GUI/启动类改动的默认回归。
;;;
;;; 只验「起得来」，不验像素；启动首帧的底色/版面仍按活窗口 L3 验收。
;;;
;;; 反证（父红/头绿）：设置 CLIM_REV=<rev> 时，探针把 `../eikonal.clim` 的该 rev 检出
;;; 到一个 worktree，并把它注册在 asdf 中央仓库前面。这样同一个探针跑在「当前
;;; eikonal + 旧 clim」上。GE1.2 的基线是 `CLIM_REV=235463e`（当时 eikonal 在
;;; de152230；两者合起来冷启动必崩）。
;;;
;;; 状态目录：EIKONAL_STATE_DIR 已给就用；没给就用临时目录，不写 ~/.eikonal.d/。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-startup-frame-probe-state/"
                                     (uiop:temporary-directory)))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

;;; --- 可选：用旧 clim 跑（反证） ---------------------------------------------

(defun probe-clim-worktree (rev)
  "把工作区里 eikonal.clim 的 REV 检出到临时 worktree（缓存复用），返回目录。

工作区取 bootstrap 的 *WORKSPACE*（EIKONAL_WORKSPACE 优先）：`run-probe {rev:...}`
在 detached worktree 里跑本探针时，副本旁边没有同级 checkout；bootstrap 也是同一个口径。"
  (let* ((workspace (let ((override (uiop:getenv "EIKONAL_WORKSPACE")))
                      (if (and override (plusp (length override)))
                          (uiop:ensure-directory-pathname override)
                          ;; dev/probes/ 往上两级是 checkout，再往上一级是工作区。
                          ;; 不依赖 bootstrap 的内部变量：父提交的旧 bootstrap 未必有。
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
  "把 REV 的 clim worktree 的 asd 目录放到 asdf 中央仓库最前面。

中央仓库（`sysdef-central-registry-search'）排在 source registry 之前，所以
eikonal.clim* 会从这个 worktree 解析；bootstrap 已经按目录注册了工作区里的
clim，但中央仓库命中更早。"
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

;;; --- 探针 -------------------------------------------------------------------

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *frame-error* nil)
(defvar *frame-start* nil)
(defvar *frame-ready* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun probe-ms (start)
  (round (* 1000.0 (- (get-internal-real-time) start))
         internal-time-units-per-second))

(defun frame-ready-p ()
  (and *frame*
       (eikonal.editor.api:editor-window *frame*)
       (ignore-errors (eikonal.clim:frame-panes *frame*))))

(unwind-protect
     (progn
       (setf *frame-start* (get-internal-real-time))
       (eikonal.clim.sys:make-process
        (lambda ()
          ;; 错在 frame 线程里：抓住它，主线程才报得出「为什么没起来」，
          ;; 而不是只等超时。
          (handler-case
              (progn
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
            (error (condition)
              (setf *frame-error* condition))))
        :name "eikonal startup frame probe")
       ;; 先等「就绪或抛错」落地，再判两项；否则会在 frame 线程还没抛之前
       ;; 先报「没有抛错」，把真正的错误藏起来。
       (let ((settled
               (wait-until
                (lambda ()
                  (or *frame-error*
                      (and (frame-ready-p)
                           (setf *frame-ready* (get-internal-real-time)))))
                :seconds 30)))
         (format t "~&@@@ 参考：frame-state=~s window=~s panes=~s error=~@[~a~]~%"
                 (and *frame* (eikonal.clim:frame-state *frame*))
                 (and *frame* (eikonal.editor.api:editor-window *frame*))
                 (and *frame* (eikonal.clim:frame-panes *frame*) t)
                 (and *frame-error* (princ-to-string *frame-error*)))
         (check "editor frame 起来了"
                (and settled (frame-ready-p))
                (format nil "frame=~s window=~s"
                        (and *frame* t)
                        (and *frame* (eikonal.editor.api:editor-window *frame*))))
         (check "冷启动没有抛错"
                (null *frame-error*)
                (and *frame-error* (princ-to-string *frame-error*))))
       (let ((ready (and (null *frame-error*)
                         (wait-until (lambda ()
                                       (and (frame-ready-p)
                                            (eikonal.editor.chat::frame-chat-transcript-surface-pane
                                             *frame*)))
                                     :seconds 30))))
         (check "panes 齐了（含聊天转录窗格）" ready)
         (let ((elapsed (and ready *frame-ready*
                             (probe-ms *frame-start*))))
           (format t "~&@@@ 参考：frame 从起进程到 panes 就绪 ~@[~dms~]~%"
                   (and *frame-ready*
                        (round (* 1000.0 (- *frame-ready* *frame-start*))
                               internal-time-units-per-second)))
           (check "启动（进程 → panes 就绪）< 20s"
                  (and elapsed (< elapsed 20000))
                  (format nil "~@[~dms~] " elapsed))))
       (format t "~&@@@ 参考：探针总耗时 ~dms（含加载/编译）~%" (probe-ms *frame-start*)))
  ;; 收尾：frame 必须退出，进程不留在后台。
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors
      (eikonal.clim:disown-frame (eikonal.clim:frame-manager *frame*) *frame*)))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    ;; 只清掉探针自己造的临时状态目录（用户给了 EIKONAL_STATE_DIR 就不动）。
    (when (and state (search "eikonal-startup-frame-probe-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))

(format t "~&@@@ 冷启动探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STARTUP-FRAME-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STARTUP-FRAME-FAILED~%") (uiop:quit 1)))
