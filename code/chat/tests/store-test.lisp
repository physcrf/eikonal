;;;; PS1.0 --- chat store: round-trip, truncation, failure visibility.
;;;;
;;;; Every test points EIKONAL_STATE_DIR at a fresh temporary directory, so the
;;;; store never reads or writes the user's real chats.  This is a pure layer
;;;; suite: eikonal.chat does not load CLIM, so `make test` can run it before the
;;;; editor is loaded.
(in-package #:eikonal.chat.tests)

(in-suite :chat-store)

(defun temp-state-directory ()
  (let ((directory
          (merge-pathnames
           (format nil "eikonal-chat-store-~a-~a/"
                   (get-universal-time) (random 1000000))
           (uiop:temporary-directory))))
    (ensure-directories-exist directory)
    directory))

(defmacro with-state-directory ((variable) &body body)
  "Run BODY with EIKONAL_STATE_DIR = a fresh directory; delete it afterwards.

Also snapshot and restore the global chat registry/store state.  Some store tests call
CHAT-STORE-LOAD-SESSION-FILES, which registers the loaded session in *CHAT-SESSIONS*
(and may mark it dirty in the store).  If that temp-anchored session survives the
test, the next CHAT-STORE-SAVE after the macro restores EIKONAL_STATE_DIR writes it
into the user's real ~/.eikonal.d/chats (as workspace-<hash>/round-trip.sexp plus a
workspace record) — exactly what happened when the chat tests ran in the live image.
Restore the registry before restoring EIKONAL_STATE_DIR so a concurrent save cannot
see the test sessions under the real state directory."
  `(let* ((,variable (temp-state-directory))
          (old (uiop:getenv "EIKONAL_STATE_DIR"))
          (old-sessions (copy-list eikonal.chat::*chat-sessions*))
          (old-dirty-p eikonal.chat::*chat-store-dirty-p*)
          (old-loaded-p eikonal.chat::*chat-store-loaded-p*)
          (old-dirty (make-hash-table :test #'eq)))
     (bt:with-lock-held (eikonal.chat::*chat-store-dirty-lock*)
       (maphash (lambda (session value)
                  (setf (gethash session old-dirty) value))
                eikonal.chat::*chat-store-dirty-sessions*))
     (unwind-protect
          (progn
            (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring ,variable))
            ,@body)
       ;; Restore global chat state before EIKONAL_STATE_DIR, so any save that runs
       ;; while the env is being restored cannot write test sessions into the real
       ;; state directory.
       (bt:with-lock-held (eikonal.chat::*chat-sessions-lock*)
         (setf eikonal.chat::*chat-sessions* old-sessions))
       (bt:with-lock-held (eikonal.chat::*chat-store-dirty-lock*)
         (clrhash eikonal.chat::*chat-store-dirty-sessions*)
         (maphash (lambda (session value)
                    (setf (gethash session
                                   eikonal.chat::*chat-store-dirty-sessions*)
                          value))
                  old-dirty))
       (setf eikonal.chat::*chat-store-dirty-p* old-dirty-p
             eikonal.chat::*chat-store-loaded-p* old-loaded-p)
       (if old
           (setf (uiop:getenv "EIKONAL_STATE_DIR") old)
           (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
       ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
       (ignore-errors (uiop:delete-directory-tree ,variable :validate t)))))

(defun make-session-with-messages (&key (id "round-trip") anchor)
  (let ((session (make-chat-session :id id :anchor anchor)))
    (chat-append-message session :user "你好" :timestamp 100)
    (chat-append-message session :assistant "world" :timestamp 101)
    session))

;;; --- round-trip ------------------------------------------------------------

(test store-round-trip-preserves-messages-and-roles
  (with-state-directory (state)
    (let* ((session (make-session-with-messages
                     :anchor (merge-pathnames "workspace/" state)))
           (path (chat-session-pathname session)))
      (is (eikonal.chat::chat-store-write-session session))
      (is (probe-file path))
      (is (string= "sexp" (pathname-type path)))
      (multiple-value-bind (count sessions)
          (eikonal.chat::chat-store-load-session-files (list path))
        (is (= 1 count))
        (let ((loaded (first sessions)))
          (is (string= "round-trip" (chat-session-id loaded)))
          (is (= 2 (chat-session-message-count loaded)))
          (is (equal '(:user :assistant)
                     (mapcar #'chat-message-role
                             (chat-session-messages loaded))))
          (is (equal '("你好" "world")
                     (mapcar #'chat-message-text
                             (chat-session-messages loaded)))))))))

;;; --- truncation ------------------------------------------------------------

(test store-truncates-at-the-character-limit-with-a-marker
  (let* ((limit eikonal.chat::+chat-store-message-text-limit+)
         (text (make-string (1+ limit) :initial-element #\中))
         (truncated (eikonal.chat::chat-store-truncate-text text)))
    (is (> (length truncated) limit))
    (is (string= (subseq text 0 limit) (subseq truncated 0 limit)))
    (is (search "已截断" truncated))
    (is (search (format nil "原文 ~d 字" (length text)) truncated))))

(test store-truncation-never-splits-a-cjk-character
  (with-state-directory (state)
    (let* ((limit eikonal.chat::+chat-store-message-text-limit+)
           (session (make-chat-session
                     :id "huge" :anchor (merge-pathnames "workspace/" state)))
           (huge (make-string (1+ limit) :initial-element #\中)))
      (chat-append-message session :user huge)
      (is (eikonal.chat::chat-store-write-session session))
      (let ((file-text (uiop:read-file-string (chat-session-pathname session))))
        (is (search "已截断" file-text))
        ;; The in-memory message still has the full text; only the file copy is
        ;; truncated.
        (is (= (length huge)
               (length (chat-message-text
                        (first (chat-session-messages session))))))
        ;; A broken character split would not read back as a v2 record.
        (is (= 2 (getf (eikonal.chat::chat-store-read-form
                        (chat-session-pathname session))
                       :version)))))))

;;; --- broken files and permissions -----------------------------------------

(test store-skips-a-broken-file-without-crashing
  (with-state-directory (state)
    (let ((path (merge-pathnames "workspace/broken.sexp"
                                 (eikonal.chat::chat-store-directory))))
      (ensure-directories-exist path)
      (with-open-file (out path :direction :output :if-exists :supersede)
        (write-string "(not a session" out))
      (multiple-value-bind (count sessions)
          (eikonal.chat::chat-store-load-session-files (list path))
        (is (= 0 count))
        (is (null sessions))))))

(test store-session-file-is-private-and-leaves-no-temp-file
  (with-state-directory (state)
    (let* ((session (make-session-with-messages
                     :anchor (merge-pathnames "workspace/" state)))
           (path (chat-session-pathname session)))
      (is (eikonal.chat::chat-store-write-session session))
      (is (= #o600 (logand #o777 (sb-posix:stat-mode (sb-posix:stat (namestring path))))))
      (is (null (directory (merge-pathnames ".chats-*.tmp"
                                            (uiop:pathname-directory-pathname path))))))))

;;; --- deleting the store does not resurrect old sessions --------------------

(test deleting-chats-directory-loads-zero-and-stays-deleted
  (with-state-directory (state)
    (let* ((session (make-session-with-messages
                     :anchor (merge-pathnames "workspace/" state)))
           (chats (eikonal.chat::chat-store-directory)))
      (is (eikonal.chat::chat-store-write-session session))
      (is (probe-file chats))
      (uiop:delete-directory-tree chats :validate t)
      (is (zerop (eikonal.chat::chat-store-load :force t)))
      (is (not (uiop:directory-exists-p chats))))))

;;; --- extension and workspace record ----------------------------------------

(test store-session-files-are-sexp-and-record-is-excluded
  (with-state-directory (state)
    (let* ((anchor (merge-pathnames "workspace/" state))
           (session (make-session-with-messages :anchor anchor))
           (directory (eikonal.chat::chat-workspace-directory anchor)))
      (is (eikonal.chat::chat-store-write-session session))
      (is (eikonal.chat::chat-store-write-workspace-record anchor))
      (is (string= "sexp" (pathname-type (chat-session-pathname session))))
      (let ((files (eikonal.chat::chat-store-list-session-files directory)))
        (is (= 1 (length files)))
        (is (string= (namestring (chat-session-pathname session))
                     (namestring (first files))))
        (is (notany (lambda (path)
                      (string= "workspace.sexp" (file-namestring path)))
                    files)))
      ;; A leftover `.lisp` session is no longer part of the directory listing.
      (let ((old (merge-pathnames "old.lisp" directory)))
        (with-open-file (out old :direction :output :if-exists :supersede
                                 :if-does-not-exist :create
                                 :external-format :utf-8)
          (write-string "(:version 2 :session nil)" out))
        (is (= 1 (length (eikonal.chat::chat-store-list-session-files
                          directory))))))))

(test store-rejects-the-workspace-record-id
  (is (not (eikonal.chat::chat-session-id-safe-p "workspace")))
  (signals error
    (chat-session-pathname (make-chat-session :id "workspace"))))

;;; --- waiting tool ----------------------------------------------------------

(test tool-wait-state-clears-and-notifies
  (let ((session (make-chat-session :anchor (uiop:temporary-directory)))
        (seen '()))
    (let ((eikonal.chat::*chat-live-updated-hook*
            (lambda (ignored-session kind)
              (declare (ignore ignored-session))
              (push kind seen))))
      (is (null (eikonal.chat:chat-session-waiting-tool session)))
      (is (null (eikonal.chat:chat-session-waiting-tool-preview session)))
      (is (equal "bash" (eikonal.chat:chat-session-note-tool-wait
                         session "bash" :preview "ls -la")))
      (is (equal "bash" (eikonal.chat:chat-session-waiting-tool session)))
      (is (equal "ls -la" (eikonal.chat:chat-session-waiting-tool-preview session)))
      ;; Repeating the same tool name and preview does not notify again.
      (is (equal "bash" (eikonal.chat:chat-session-note-tool-wait
                         session "bash" :preview "ls -la")))
      ;; A different command for the next pending bash call does notify (live pane text
      ;; must switch to the new command).
      (is (equal "bash" (eikonal.chat:chat-session-note-tool-wait
                         session "bash" :preview "pwd")))
      (is (equal "pwd" (eikonal.chat:chat-session-waiting-tool-preview session)))
      (is (null (eikonal.chat:chat-session-clear-tool-wait session)))
      (is (null (eikonal.chat:chat-session-waiting-tool session)))
      (is (null (eikonal.chat:chat-session-waiting-tool-preview session)))
      (is (equal '(:tool-wait :tool-wait :clear-tool-wait) (nreverse seen))))))

(test live-reasoning-start-tracks-current-step
  (let ((session (make-chat-session :anchor (uiop:temporary-directory))))
    (is (null (eikonal.chat:chat-session-live-reasoning-start session)))
    (eikonal.chat:chat-session-note-live-reasoning session "thinking")
    (let ((start (eikonal.chat:chat-session-live-reasoning-start session)))
      (is (integerp start))
      ;; More chunks of the same reasoning step keep the same start time.
      (eikonal.chat:chat-session-note-live-reasoning session " more")
      (is (eql start (eikonal.chat:chat-session-live-reasoning-start session))))
    ;; Once answer text starts streaming, the thinking step's timer ends.
    (eikonal.chat:chat-session-note-live-answer session "answer")
    (is (null (eikonal.chat:chat-session-live-reasoning-start session)))
    (eikonal.chat:chat-session-clear-live-reasoning session)
    (is (null (eikonal.chat:chat-session-live-reasoning-start session)))))

(test live-output-at-tracks-visible-chunks
  (let ((session (make-chat-session :anchor (uiop:temporary-directory))))
    (is (null (eikonal.chat:chat-session-live-output-at session)))
    (eikonal.chat:chat-session-note-live-reasoning session "thinking")
    (let ((first (eikonal.chat:chat-session-live-output-at session)))
      (is (integerp first))
      (is (<= 0 (- (get-internal-real-time) first)
              internal-time-units-per-second))
      (sleep 0.02)
      (eikonal.chat:chat-session-note-live-reasoning session " more")
      (is (> (eikonal.chat:chat-session-live-output-at session) first)))
    ;; Whitespace-only deltas are not visible output and must not reset the clock.
    (let ((before (eikonal.chat:chat-session-live-output-at session)))
      (eikonal.chat:chat-session-note-live-reasoning session "   ")
      (is (eql before (eikonal.chat:chat-session-live-output-at session))))
    (sleep 0.02)
    (let ((before (eikonal.chat:chat-session-live-output-at session)))
      (eikonal.chat:chat-session-note-live-answer session "answer")
      (is (> (eikonal.chat:chat-session-live-output-at session) before)))))

(test live-projection-length-suffix-and-snapshot
  "实时投影按分片存；读长度 O(1)、读尾巴只复制需要的部分、整串是独立快照。"
  (let ((session (make-chat-session :anchor (uiop:temporary-directory))))
    (is (zerop (eikonal.chat:chat-session-live-reasoning-length session)))
    (is (string= "" (eikonal.chat:chat-session-live-reasoning-suffix session 8)))
    ;; 追加返回新长度，不再返回整串。
    (is (= 8 (eikonal.chat:chat-session-note-live-reasoning session "thinking")))
    (is (= 13 (eikonal.chat:chat-session-note-live-reasoning session " more")))
    (is (string= "thinking more"
                 (eikonal.chat:chat-session-live-reasoning session)))
    (is (string= " more"
                 (eikonal.chat:chat-session-live-reasoning-suffix session 5)))
    (is (string= "ing more"
                 (eikonal.chat:chat-session-live-reasoning-suffix session 8)))
    (is (string= "thinking more"
                 (eikonal.chat:chat-session-live-reasoning-suffix session 99)))
    ;; 整串是快照，之后的追加不会改它。
    (let ((snapshot (eikonal.chat:chat-session-live-reasoning session)))
      (is (= 14 (eikonal.chat:chat-session-note-live-reasoning session "!")))
      (is (string= "thinking more" snapshot))
      (is (string= "thinking more!"
                   (eikonal.chat:chat-session-live-reasoning session))))
    ;; 空白分片不接。
    (is (= 14 (eikonal.chat:chat-session-note-live-reasoning session "   ")))
    (is (= 14 (eikonal.chat:chat-session-live-reasoning-length session)))
    ;; 结束清空投影。
    (eikonal.chat:chat-session-clear-live-reasoning session)
    (is (zerop (eikonal.chat:chat-session-live-reasoning-length session)))
    (is (string= "" (eikonal.chat:chat-session-live-reasoning-suffix session 8))))
  ;; 回答走同一条长度/尾巴接口；第一片开头换行沿用旧行为去掉。
  (let ((session (make-chat-session :anchor (uiop:temporary-directory))))
    (is (zerop (eikonal.chat:chat-session-live-answer-length session)))
    (is (= 5 (eikonal.chat:chat-session-note-live-answer session (format nil "~2%alpha"))))
    (is (= 10 (eikonal.chat:chat-session-note-live-answer session " beta")))
    (is (string= "alpha beta" (eikonal.chat:chat-session-live-answer session)))
    (is (string= "beta"
                 (eikonal.chat:chat-session-live-answer-suffix session 4)))
    (is (string= "alpha beta"
                 (eikonal.chat:chat-session-live-answer-suffix session 99)))
    (eikonal.chat:chat-session-clear-live-answer session)
    (is (zerop (eikonal.chat:chat-session-live-answer-length session)))))

(test tool-argument-preview-covers-lisp-tools
  (is (equal "(+ 1 2)"
             (eikonal.chat:chat-tool-arguments-preview
              "{\"op\":\"eval\",\"form\":\"(+ 1 2)\",\"package\":\"CL-USER\"}")))
  (is (equal "eikonal"
             (eikonal.chat:chat-tool-arguments-preview
              "{\"op\":\"load-system\",\"system\":\"eikonal\"}")))
  (is (equal "foo"
             (eikonal.chat:chat-tool-arguments-preview
              "{\"op\":\"describe\",\"name\":\"foo\"}")))
  (is (equal "state"
             (eikonal.chat:chat-tool-arguments-preview
              "{\"op\":\"state\"}"))))

;;; --- runner ----------------------------------------------------------------

(defun run-chat-store-tests ()
  (let ((results (run :chat-store)))
    (explain! results)
    (results-status results)))
