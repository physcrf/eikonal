;;; check-image-repro.lisp --- IM2 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-repro.lisp
;;;
;;; Covers IM2's exit criteria:
;;;   1. a file load and a system load produce an ordered lisp-checkpoint recipe;
;;;   2. a fresh SBCL process loads that recipe and reaches the same generation;
;;;   3. child :replay-session re-evaluates a conversation definition and the
;;;      target form sees it;
;;;   4. :core + :replay-session is refused;
;;;   5. a child that defines a class does not leak it into the main image;
;;;   6. a bounded load history reports :truncated.
;;;
;;; Exits 0 with `@@@ IMAGE-REPRO-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* (merge-pathnames "../../"
                                      (uiop:pathname-directory-pathname
                                       *load-truename*)))
(defparameter *state* (merge-pathnames "_eikonal-fasl/im2-probe-state/" *root*))
(defparameter *fixture* (merge-pathnames "im2-fixture.lisp" *state*))
(defparameter *recipe-file* (merge-pathnames "recipe.sexp" *state*))
(defparameter *recipe-result* (merge-pathnames "recipe-result.sexp" *state*))

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun write-fixture ()
  (with-open-file (out *fixture* :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string "(in-package :cl-user)
(defun im2-loaded-marker () :loaded)
" out))
  (sb-posix:chmod (namestring *fixture*) #o644)
  *fixture*)

(defun recipe-step (step)
  (ecase (getf step :kind)
    (:file (eikonal.editor.platform:platform-lisp-load-file (getf step :name)))
    (:system (eikonal.editor.platform:platform-lisp-load-system (getf step :name)))))

(defun read-sexp (path)
  (when (probe-file path)
    (with-open-file (in path :external-format :utf-8)
      (let ((*read-eval* nil)) (read in nil nil)))))

(defun write-sexp (path value)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-readably* t) (*print-pretty* nil))
      (write value :stream out)
      (terpri out))
    path))

(defun recipe-child-phase ()
  (let* ((recipe (or (read-sexp *recipe-file*) '()))
         (results (mapcar (lambda (step)
                            (handler-case
                                (progn (recipe-step step) :ok)
                              (error (condition) (princ-to-string condition))))
                          recipe))
         (generation (eikonal.editor.platform:platform-image-generation)))
    (write-sexp *recipe-result*
                (list :generation (getf generation :generation)
                      :cold-p (getf generation :cold-p)
                      :steps results))
    (finish "IMAGE-REPRO-RECIPE")))

(defun main-checks ()
  (write-fixture)
  (check "冷 image 代数为 0"
         (zerop (getf (eikonal.editor.platform:platform-image-generation) :generation)))
  (eikonal.editor.platform:platform-lisp-load-file (namestring *fixture*))
  (eikonal.editor.platform:platform-lisp-load-system "eikonal.base")
  (let ((checkpoint (eikonal.editor.platform:platform-image-checkpoint)))
    (check "checkpoint 代数为 2" (= (getf checkpoint :generation) 2)
           (format nil "~s" checkpoint))
    (check "checkpoint recipe 是 file → system"
           (equal (mapcar (lambda (step) (getf step :kind))
                          (getf checkpoint :recipe))
                  '(:file :system))
           (format nil "~s" (getf checkpoint :recipe)))
    (check "checkpoint 不截断且 cold-p 为假"
           (and (not (getf checkpoint :truncated))
                (not (getf checkpoint :cold-p))))
    (write-sexp *recipe-file* (getf checkpoint :recipe)))

  ;; A fresh process loads the recipe and must reach the same generation.
  (when (probe-file *recipe-result*) (delete-file *recipe-result*))
  (multiple-value-bind (output error-output code)
      (uiop:run-program
       (list "sbcl" "--non-interactive" "--disable-debugger"
             "--load" (namestring *load-truename*))
       :environment
       (append (list "IM2_PHASE=recipe"
                     (format nil "EIKONAL_STATE_DIR=~a" (namestring *state*)))
               (remove-if (lambda (entry)
                            (or (search "IM2_PHASE=" entry)
                                (search "EIKONAL_STATE_DIR=" entry)))
                          (sb-ext:posix-environ)))
       :output :string :error-output :string :ignore-error-status t)
    (declare (ignore output))
    (let ((result (read-sexp *recipe-result*)))
      (check "新进程按配方加载成功"
             (and result (eq code 0) (every (lambda (step) (eq step :ok))
                                            (getf result :steps)))
             (format nil "exit=~a err=~a result=~s" code error-output result))
      (check "新进程到达同一代 (2)"
             (and result (= (getf result :generation) 2))
             (format nil "~s" result))))

  ;; Child replay-session: define in the conversation, then use it in a child.
  (eikonal.editor.platform:eval-session-eval-string
   "chat:im2-probe" "(in-package :cl-user)"
   :source :tool :caller :agent :approval :ask)
  (eikonal.editor.platform:eval-session-eval-string
   "chat:im2-probe" "(defun im2-probe-fn () :im2-ok)"
   :source :tool :caller :agent :approval :ask)
  (let ((row (eikonal.editor.platform:platform-eval-child
              "(im2-probe-fn)" :profile :workspace :package :cl-user
              :timeout 90 :replay-session t :replay-limit 20
              :session-id "chat:im2-probe")))
    (check "child :replay-session 求值成功"
           (eq (getf row :status) :ok)
           (format nil "~s" (getf row :condition)))
    (check "child replay 返回 :replay 摘要"
           (and (getf row :replay)
                (plusp (getf (getf row :replay) :count))
                (zerop (getf (getf row :replay) :failed)))
           (format nil "~s" (getf row :replay)))
    (check "目标 form 看到重放定义"
           (search "IM2-OK" (or (getf row :printed) ""))
           (format nil "~s" (getf row :printed))))

  ;; :core + replay is refused.
  (let ((error-text
          (handler-case
              (progn
                (eikonal.editor.platform:platform-eval-child
                 "(+ 1 2)" :profile :core :replay-session t
                 :session-id "chat:im2-probe")
                nil)
            (error (condition) (princ-to-string condition)))))
    (check "core + :replay-session 被拒绝"
           (and error-text (search "REPLAY_NEEDS_WORKSPACE" error-text))
           (format nil "~a" error-text)))

  ;; A class defined in a child does not leak into the main image.
  (let ((row (eikonal.editor.platform:platform-eval-child
              "(defclass im2-child-only () ())" :profile :workspace
              :package :cl-user :timeout 90)))
    (check "child 里定义类成功" (eq (getf row :status) :ok)
           (format nil "~s" (getf row :condition))))
  (check "child 的类没有进入主 image"
         (null (find-class 'im2-child-only nil)))
  (check "主 image 仍能 eval"
         (eq (getf (eikonal.editor.platform:eval-result-plist
                    (eikonal.editor.platform:eval-string "(+ 1 2)" :caller :agent
                                                      :thread :worker))
                   :status)
             :ok))

  ;; Simulated bounded history: generation 65 with 64 records is truncated.
  (let ((saved-loads eikonal.editor.platform:*platform-image-loads*)
        (saved-generation eikonal.editor.platform:*platform-image-generation*))
    (unwind-protect
         (progn
           (setf eikonal.editor.platform:*platform-image-generation* 65
                 eikonal.editor.platform:*platform-image-loads*
                 (loop repeat 64
                       for generation downfrom 65 to 2
                       collect (list :generation generation :kind :file
                                     :name (format nil "old-~a.lisp" generation))))
           (let ((checkpoint (eikonal.editor.platform:platform-image-checkpoint)))
             (check "loads 超限时 :truncated 为真" (getf checkpoint :truncated))
             (check "截断的 recipe 只有 64 条"
                    (= (length (getf checkpoint :recipe)) 64))))
      (setf eikonal.editor.platform:*platform-image-loads* saved-loads
            eikonal.editor.platform:*platform-image-generation* saved-generation))))

(let ((phase (uiop:getenv "IM2_PHASE")))
  (cond
    ((and phase (string= phase "recipe"))
     (recipe-child-phase))
    (t
     (when (uiop:directory-exists-p *state*)
       (uiop:delete-directory-tree *state* :validate t))
     (ensure-directories-exist *state*)
     (unwind-protect
          (main-checks)
       (ignore-errors (uiop:delete-directory-tree *state* :validate t)))
     (finish "IMAGE-REPRO"))))
