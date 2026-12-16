;;; check-probe-cache.lisp --- EM3 S4: parent worktrees are cached per commit.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-probe-cache.lisp
;;;
;;; EM3 S4：`run-probe {rev}` 原来每次重建 detached worktree + 冷编译（实测 46s）；
;;; revision 不变时没有理由再建。这里真跑两次同一个 rev：
;;;   - 第一次 `reused NIL`（建），第二次 `reused T`（复用）且 built-p T；
;;;   - 第二次更快（同 checkout、同 fasl）；
;;;   - `%probe-prune-worktrees :force t` 真的删掉缓存，`git worktree list` 不再列出。
;;;
;;; 手动探针，不进 `make test`。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-probe-cache-probe/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "TMPDIR") (namestring *state*))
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

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))

(defun probe-line (text)
  (or (first (uiop:split-string (or text "") :separator '(#\Newline))) ""))

(defun line-sha (line)
  "REV 摘要行里的完整 SHA（`rev <sha> (...) ...'）。"
  (let* ((at (search "rev " line))
         (start (and at (+ at 4)))
         (end (and start (position #\Space line :start start))))
    (and start end (subseq line start end))))

(defun line-elapsed-ms (line)
  "REV 摘要行里的 `<n>ms'。"
  (let ((part (find-if (lambda (piece) (search "ms" piece))
                       (uiop:split-string line :separator '(#\;)))))
    (and part (parse-integer part :junk-allowed t))))

(let* ((first-text (eikonal.chat.harness::%run-dev-probe
                    "check-caret-spelling.lisp" nil 300000 :rev "HEAD^"))
       (first-line (probe-line first-text))
       (first-ms (line-elapsed-ms first-line))
       (second-text (eikonal.chat.harness::%run-dev-probe
                     "check-caret-spelling.lisp" nil 300000 :rev "HEAD^"))
       (second-line (probe-line second-text))
       (second-ms (line-elapsed-ms second-line))
       (sha (line-sha first-line)))
  (format t "~&first:  ~a~%second: ~a~%" first-line second-line)
  (check "第一次为建 worktree（reused NIL）"
         (and (search "reused NIL" first-line) (search "built-p T" first-line) t)
         first-line)
  (check "第二次复用同一 worktree（reused T）"
         (and (search "reused T" second-line) (search "built-p T" second-line) t)
         second-line)
  (check "两次指的是同一个 commit"
         (and sha (search sha second-line) t)
         (format nil "sha=~a second=~a" sha second-line))
  (check "第二次更快（复用 fasl，不再冷编译）"
         (and first-ms second-ms (< second-ms first-ms))
         (format nil "first=~ams second=~ams" first-ms second-ms))
  (check "两次探针都是绿的"
         (and (eikonal.chat.harness::%probe-pass-p first-text)
              (eikonal.chat.harness::%probe-pass-p second-text)))
  (let ((cache-dir (merge-pathnames (format nil "~a/" sha)
                                    (eikonal.chat.harness::%probe-worktree-root))))
    (check "缓存目录在 prune 前存在"
           (uiop:directory-exists-p cache-dir)
           (format nil "~s" cache-dir))
    (let ((summary (eikonal.chat.harness::%probe-prune-worktrees :force t)))
      (format t "~&prune: ~a~%" summary)
      (check "prune 报告删掉了缓存"
             (and (search "removed 1" summary) t)
             summary))
    (check "prune 后缓存目录消失"
           (not (uiop:directory-exists-p cache-dir))
           (format nil "~s" cache-dir))
    (let ((list (uiop:run-program
                 (list "git" "-C" (namestring (uiop:ensure-directory-pathname *root*))
                       "worktree" "list" "--porcelain")
                 :output '(:string :stripped t) :ignore-error-status t)))
      (check "git worktree list 不再列出缓存"
             (not (search sha list))
             list))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ PROBE-CACHE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
