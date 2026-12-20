;;; check-probe-provenance.lisp --- SE2.2: 探针来源、哈希与自检标记。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-probe-provenance.lisp
;;;
;;; 验证：
;;;   - 同一探针改动前后 SHA256 变化，来源里带路径/作者/本回合改动标记；
;;;   - 本回合新建/改动的探针标成 self-check，不会伪装成独立验收；
;;;   - 探针缺失时查询明确报错，finish 明确 NOT ACCEPTED；
;;;   - finish 摘要与证据把探针来源和 self-check 一眼写出来。
;;; 手动探针，不进 make test。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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
  ok)

(defun write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun delete-evidence-file (text)
  (let ((line (find-if (lambda (line) (search "evidence: " line))
                       (uiop:split-string (or text "") :separator '(#\Newline)))))
    (when line
      (ignore-errors (delete-file (string-trim " " (subseq line (length "evidence: "))))))))

(let ((tmp (merge-pathnames ".scratch/probe-provenance-tmp.lisp" (uiop:getcwd))))
  (write-text tmp "(format t \"@@@ 通过 temp~%\")")
  (let* ((id1 (eikonal.chat.harness::%probe-source-identity
               "probe-provenance-tmp.lisp" :path tmp))
         (sha1 (getf id1 :sha256)))
    (check "探针来源有路径与 SHA256"
           (and sha1 (search "probe-provenance-tmp" (getf id1 :path))))
    (check "本回合新建探针标为 agent/self-check"
           (and (eq :agent (getf id1 :author))
                (eq :self-check (getf id1 :evidence-class))
                (getf id1 :changed-in-turn)
                t))
    (write-text tmp "(format t \"@@@ 通过 temp changed~%\")")
    (let ((id2 (eikonal.chat.harness::%probe-source-identity
                "probe-provenance-tmp.lisp" :path tmp)))
      (check "同一探针改动前后 SHA256 变化"
             (not (string= sha1 (getf id2 :sha256))))
      (check "改动后仍是 self-check"
             (eq :self-check (getf id2 :evidence-class)))))
  (ignore-errors (delete-file tmp)))

(check "探针缺失时来源查询明确报错"
       (handler-case
           (progn
             (eikonal.chat.harness::%probe-source-identity
              "definitely-missing-probe-20261220.lisp")
             nil)
         (error () t)))

(let* ((args (list "bug" "probe-provenance" "kind" "pure" "level" "L1"
                   "reproduced" "r" "before" "b" "after" "a"
                   "probe_name" "definitely-missing-probe-20261220.lisp"
                   "probe_parent" "red" "probe_head" "pass"))
       (verdict (multiple-value-list
                 (eikonal.chat.harness::%editor-finish-verdict args))))
  (check "finish 缺探针时 NOT ACCEPTED"
         (and (null (first verdict))
              (some (lambda (reason) (search "probe source" reason))
                    (third verdict))
              t)
         (format nil "~s" verdict)))

(let* ((args (list "bug" "probe-provenance" "kind" "pure" "level" "L1"
                   "reproduced" "r" "before" "b" "after" "a"
                   "probe_name" "check-probe-provenance.lisp"
                   "probe_parent" "red" "probe_head" "pass"))
       (verdict (multiple-value-list
                 (eikonal.chat.harness::%editor-finish-verdict args)))
       (text (or (fourth verdict) "")))
  (check "finish 接受并标出探针来源与 self-check"
         (and (first verdict)
              (search "probe-source: PROBE-SOURCE:" text)
              (search "evidence-class=self-check" text)
              t)
         (format nil "~s" verdict))
  (delete-evidence-file text))

(format t "~&@@@ 探针来源：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
