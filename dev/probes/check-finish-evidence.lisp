;;; check-finish-evidence.lisp --- EV1: finish writes verifiable evidence.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-finish-evidence.lisp
;;;
;;; The old finish gate only checked that a screenshot path existed.  Yesterday's
;;; screenshot, another window's screenshot, or a blank PNG all passed, and the
;;; commit had no link back to the claim.  Now:
;;;   * editor-snapshot writes <png>.scene.sexp (scene image id, window/focus,
;;;     pane rects, composer ring, mtime, sha256);
;;;   * finish requires the PNG to be newer than the turn start, its sha256 to
;;;     match the sidecar, and the sidecar's image id to match the current scene;
;;;   * an accepted claim writes <git-common-dir>/eikonal-evidence/<turn-id>.json;
;;;   * dev/finish-check.sh --evidence prints the commit trailer, --audit checks
;;;     the trailer can still find its evidence.
;;;
;;; Manual probe, not part of `make test'.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *png* (merge-pathnames ".scratch/ev1-finish.png" (uiop:getcwd)))
(defvar *frame* nil)
(defvar *process* nil)

(unwind-protect
     (progn
       (ensure-directories-exist *png*)
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "ev1 finish evidence"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (let* ((frame *frame*)
              (scene (eikonal.editor.platform:platform-scene frame))
              (side (progn (eikonal.editor.platform:frame-screenshot
                            frame :path *png* :format :png)
                           (eikonal.editor.platform::platform-write-screenshot-scene
                            *png* scene))))
         (check "截图 sidecar 带 scene/sha/mtime"
                (and (getf side :sidecar) (getf side :sha256) (getf side :mtime))
                (format nil "~s" side))
         (multiple-value-bind (info reasons)
             (eikonal.chat.harness::%finish-screenshot-evidence
              (namestring *png*) (get-universal-time) scene)
           (check "本回合截图通过" (and info (null reasons))
                  (format nil "info=~s reasons=~s" info reasons)))
         (multiple-value-bind (info reasons)
             (eikonal.chat.harness::%finish-screenshot-evidence
              (namestring *png*) (+ (get-universal-time) 3600) scene)
           (check "旧图（mtime < 回合开始）被拒"
                  (and (null info)
                       (some (lambda (reason) (search "older than turn" reason)) reasons))
                  (format nil "reasons=~s" reasons)))
         (multiple-value-bind (info reasons)
             (eikonal.chat.harness::%finish-screenshot-evidence
              (namestring *png*) (get-universal-time)
              (list :image (list :image-id "another-window")))
           (check "另一窗口的截图被拒"
                  (and (null info)
                       (some (lambda (reason) (search "does not match current scene"
                                                       reason))
                             reasons))
                  (format nil "reasons=~s" reasons)))
         (with-open-file (out *png* :direction :output :if-exists :append)
           (write-string "tampered" out))
         (multiple-value-bind (info reasons)
             (eikonal.chat.harness::%finish-screenshot-evidence
              (namestring *png*) (get-universal-time) scene)
           (check "截图被改后 sha256 不匹配"
                  (and (null info)
                       (some (lambda (reason) (search "sha256" reason)) reasons))
                  (format nil "reasons=~s" reasons))))
       ;; A pure claim needs no screenshot but must still leave evidence on disk.
       (let* ((bug (format nil "ev1-probe-~d" (get-universal-time)))
              (args (list "bug" bug "kind" "pure" "level" "L1"
                          "reproduced" "probe" "before" "red" "after" "green"
                          "probe_name" "check-finish-evidence.lisp"
                          "probe_parent" "red" "probe_head" "green"))
              (verdict (multiple-value-list
                        (eikonal.chat.harness::%editor-finish-verdict args)))
              (text (or (fourth verdict) ""))
              (line (find-if (lambda (candidate) (search "evidence: " candidate))
                             (uiop:split-string text :separator '(#\Newline))))
              (path (and line
                         (string-trim " "
                                      (subseq line (length "evidence: "))))))
         (check "pure finish 仍写 evidence 文件"
                (and (first verdict) path (probe-file path))
                (format nil "verdict=~s evidence=~s" verdict path))
         (when (and path (probe-file path))
           (check "evidence 文件 0600"
                  (= #o600 (logand (sb-posix:stat-mode
                                    (sb-posix:stat path))
                                   #o777))
                  (format nil "~o" (logand (sb-posix:stat-mode
                                            (sb-posix:stat path))
                                           #o777)))
           (let ((trailer (uiop:run-program
                           (list (namestring
                                  (merge-pathnames "dev/finish-check.sh"
                                                   (eikonal.editor.platform:platform-eikonal-root)))
                                 "--evidence" path)
                           :output '(:string :stripped t)
                           :ignore-error-status t)))
             (check "finish-check --evidence 生成 trailer"
                    (and trailer (search "Evidence: scene=" trailer))
                    trailer))
           (ignore-errors (delete-file path)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ FINISH-EVIDENCE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FINISH-EVIDENCE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FINISH-EVIDENCE-FAILED~%") (uiop:quit 1)))
