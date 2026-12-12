;;; check-document-motion-fuzz.lisp --- DC1 D6：纯层运动 fuzz + 性能。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-motion-fuzz.lisp
;;;
;;; 固定 seed 的 1000 步随机操作（随机 fixture × 随机单位/方向 × move/delete）：
;;;
;;;   * 目标总是合法 canonical gap；
;;;   * forward 严格递增、backward 严格递减；
;;;   * 到边界只报 DOCUMENT-CURSOR-BOUNDARY-ERROR，位置不变；
;;;   * delete 只删一段连续文本，光标仍合法，文本长度严格变短；
;;;   * 不会无限循环（每步都受 item 距离约束，1000 步有硬上限）。
;;;
;;; 然后记录 1MB 文档上 10k 次 item 移动与 word/paragraph 移动的 p50/p95
;;; （性能是记录项，不是门禁；断言只钉住「不会慢到不可用」的数量级）。
;;;
;;; 红前基线：移动单位大多 NO-APPLICABLE-METHOD，delete 也不可用；修后本文件
;;; 应全绿并打印性能数字。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defpackage #:document-motion-fuzz-probe
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing)
                    (#:buf #:eikonal.buffer)))

(in-package #:document-motion-fuzz-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; 固定 seed 的 LCG（不依赖 *RANDOM-STATE* 的可移植性）
;;; ---------------------------------------------------------------------------

(defvar *seed* 20261212)

(defun reset-seed (&optional (seed 20261212))
  (setf *seed* seed))

(defun random-below (limit)
  (setf *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648))
  (mod (floor *seed* 65536) limit))

(defun random-elt (sequence)
  (elt sequence (random-below (length sequence))))

;;; ---------------------------------------------------------------------------
;;; Fixtures
;;; ---------------------------------------------------------------------------

(defparameter *fuzz-alphabet*
  (coerce "abcXYZ 123.,;:!?。！？你好世界\t" 'vector))

(defun random-text (length)
  (with-output-to-string (out)
    (dotimes (index length)
      (declare (ignore index))
      (write-char (random-elt *fuzz-alphabet*) out))))

(defun make-object-document ()
  "a [OBJ] b\\nc [OBJ] d：inline object 在行内/行首的 fixture。"
  (make-instance 'buf:text-document
                 :nodes (list (doc:make-text-run "a")
                              (doc:make-inline-object "OBJ")
                              (doc:make-text-run "b")
                              (doc:make-line-break)
                              (doc:make-text-run "c")
                              (doc:make-inline-object "OBJ")
                              (doc:make-text-run "d"))))

(defun make-fuzz-documents ()
  (let ((documents '()))
    (dotimes (index 6)
      (declare (ignore index))
      (push (buf:make-text-document-from-string
             (random-text (+ 1 (random-below 120))))
            documents))
    (push (make-object-document) documents)
    (nreverse documents)))

;;; ---------------------------------------------------------------------------
;;; 位置工具
;;; ---------------------------------------------------------------------------

(defun document-start (document)
  (doc:document-position-canonical document (doc:make-document-position 0 0)))

(defun document-end (document)
  (doc:document-position-canonical
   document (doc:make-document-position (doc:document-node-count document) 0)))

(defun all-gaps (document)
  (let ((gaps '()))
    (loop for gap = (document-start document)
          then (doc:document-gap-next document gap)
          while gap
          do (push gap gaps))
    (nreverse gaps)))

(defun canonical-p (document position)
  (doc:position= position (doc:document-position-canonical document position)))

(defun text-length (document)
  (length (doc:document-plain-text document)))

(defun deleted-block-p (before after)
  "AFTER 是否等于 BEFORE 删掉一段连续文本；返回 (values ok prefix suffix)。"
  (let ((limit (min (length before) (length after))))
    (let ((prefix 0))
      (loop while (and (< prefix limit)
                       (char= (char before prefix) (char after prefix)))
            do (incf prefix))
      (let ((suffix 0))
        (loop while (and (< (+ suffix prefix) (length after))
                         (< (+ suffix prefix) (length before))
                         (char= (char before (- (length before) 1 suffix))
                                (char after (- (length after) 1 suffix))))
              do (incf suffix))
        (values (and (= (+ prefix suffix) (length after))
                     (> (length before) (length after)))
                prefix suffix)))))

;;; ---------------------------------------------------------------------------
;;; 1. fuzz：1000 步 move/delete
;;; ---------------------------------------------------------------------------

(defparameter *fuzz-units*
  (list edit:item edit:line edit:semi-line edit:line-boundary
        edit:buffer edit:semi-buffer edit:buffer-boundary
        edit:word edit:sentence edit:paragraph))

(defun random-direction ()
  (if (zerop (random-below 2)) :forward :backward))

(defun fuzz-move-step (document position unit direction step fail)
  "执行一次 move；返回 :moved/:boundary/:no-op/:error。"
  (let ((cursor (buf:make-document-cursor document position)))
    (handler-case
        (progn
          (edit:move cursor unit direction)
          (let ((after (buf:document-cursor-position cursor)))
            (cond
              ((not (and (doc:document-position-valid-p document after)
                         (canonical-p document after)))
               (funcall fail step :invalid-target
                        (list unit direction position after))
               :invalid)
              ((doc:position-same-gap-p document position after)
               ;; 夹取单位（buffer/line-boundary/...）在端点是 no-op。
               (unless (member unit (list edit:buffer edit:semi-buffer
                                          edit:buffer-boundary edit:line-boundary))
                 (funcall fail step :unexpected-no-op
                          (list unit direction position)))
               :no-op)
              (t
               (unless (if (eq direction :forward)
                           (doc:position< position after)
                           (doc:position< after position))
                 (funcall fail step :not-monotonic
                          (list unit direction position after)))
               :moved))))
      (buf:document-cursor-boundary-error () :boundary)
      (condition (condition)
        (funcall fail step :move-condition (list unit direction condition))
        :error))))

(defun fuzz-delete-step (document position unit direction step fail)
  "执行一次 delete；返回 :deleted/:boundary/:error。"
  (let ((cursor (buf:make-document-cursor document position))
        (before (doc:document-plain-text document)))
    (handler-case
        (progn
          (edit:delete cursor unit direction)
          (let ((after (doc:document-plain-text document)))
            (when (< (length after) (length before))
              (multiple-value-bind (ok ignored-prefix ignored-suffix)
                  (deleted-block-p before after)
                (declare (ignore ignored-prefix ignored-suffix))
                (unless ok
                  (funcall fail step :delete-not-a-block
                           (list unit direction before after)))))
            (unless (doc:document-position-valid-p
                     document (buf:document-cursor-position cursor))
              (funcall fail step :delete-invalid-cursor
                       (list unit direction))))
          :deleted)
      (buf:document-cursor-boundary-error ()
        (unless (string= before (doc:document-plain-text document))
          (funcall fail step :boundary-changed-text (list unit direction)))
        :boundary)
      (condition (condition)
        (funcall fail step :delete-condition (list unit direction condition))
        :error))))

(defparameter *fuzz-delete-units*
  (list edit:item edit:line edit:word edit:sentence edit:paragraph))

(defun run-fuzz (steps &key (seed 20261212))
  (reset-seed seed)
  (let ((documents (make-fuzz-documents))
        (failures '())
        (moves 0)
        (deletes 0)
        (boundaries 0))
    (flet ((fail (step kind detail)
             (push (list step kind detail) failures)))
      (dotimes (step steps)
        (let ((document (random-elt documents)))
          (when (< (text-length document) 3)
            (setf documents (make-fuzz-documents)))
          (let ((gaps (all-gaps document)))
            (when gaps
              (let ((position (random-elt gaps))
                    (unit (random-elt *fuzz-units*))
                    (direction (random-direction)))
                (if (< (random-below 10) 8)
                    (progn
                      (incf moves)
                      (when (eq (fuzz-move-step document position unit direction
                                                step #'fail)
                                :boundary)
                        (incf boundaries)))
                    (progn
                      (incf deletes)
                      (setf unit (random-elt *fuzz-delete-units*))
                      (when (eq (fuzz-delete-step document position unit direction
                                                  step #'fail)
                                :boundary)
                        (incf boundaries)))))))))
      (when failures
        (format t "~&@@@ fuzz 失败明细（最多 20 条）：~%")
        (dolist (failure (subseq failures 0 (min 20 (length failures))))
          (format t "~&@@@   ~s~%" failure)))
      (check (format nil "fuzz ~d 步（seed ~d）：0 失败" steps seed)
             (null failures)
             (format nil "~d 个失败：~s" (length failures)
                     (subseq failures 0 (min 5 (length failures)))))
      (format t "~&@@@   move=~d delete=~d boundary=~d~%"
              moves deletes boundaries))))

(run-fuzz 1000)

;;; ---------------------------------------------------------------------------
;;; 2. 性能：1MB 文档、10k item 移动、word/paragraph p50/p95
;;; ---------------------------------------------------------------------------

(defun make-big-document (&key (lines 2000) (line-length 500) (blank-every 5))
  "约 1MB 的 text-document；每 BLANK-EVERY 行插一个空行，让 paragraph 单位
不必每次扫到文档尾。"
  (buf:make-text-document-from-string
   (with-output-to-string (out)
    (dotimes (line lines)
      (unless (zerop line)
        (write-char #\Newline out)
        (when (and (plusp blank-every) (zerop (mod line blank-every)))
          (write-char #\Newline out)))
      (dotimes (column line-length)
        (write-char (if (zerop (mod (+ line 1) 17))
                        #\a
                        (char "abcdefghij " (mod (+ column line) 11)))
                    out))))))

(defun percentile (sorted fraction)
  (let ((index (min (1- (length sorted))
                    (floor (* fraction (length sorted))))))
    (nth index sorted)))

(defun measure (document unit count &key (seed 42) (batch 100))
  "从文档开头反复走 UNIT 到边界再回开头。

SBCL 的 GET-INTERNAL-REAL-TIME 单次分辨率不够逐次计时，所以每 BATCH 次取一次
墙钟再除，样本是「每次移动的微秒数」。返回 (values p50µs p95µs total-ms)。"
  (reset-seed seed)
  (let ((cursor (buf:make-document-cursor document (document-start document)))
        (samples '()))
    (let ((started (get-internal-real-time)))
      (loop repeat (ceiling count batch)
            do (let ((begin (get-internal-real-time)))
                 (dotimes (index batch)
                   (declare (ignore index))
                   (handler-case
                       (edit:move cursor unit :forward)
                     (buf:document-cursor-boundary-error ()
                       (setf (buf:document-cursor-position cursor)
                             (document-start document)))))
                 (push (/ (* 1000000.0 (- (get-internal-real-time) begin))
                          (* batch internal-time-units-per-second))
                       samples)))
      (let ((total-ms (round (* 1000.0 (- (get-internal-real-time) started)
                                (/ internal-time-units-per-second))))
            (sorted (sort samples #'<)))
        (values (round (percentile sorted 0.5))
                (round (percentile sorted 0.95))
                total-ms)))))

(let* ((document (make-big-document))
       (bytes (length (doc:document-plain-text document))))
  (format t "~&@@@   1MB 文档：~d 字符 / ~d 行~%"
          bytes (buf:text-document-line-count document))
  (destructuring-bind (p50 p95 total)
      (multiple-value-list (measure document edit:item 10000))
    (check "1MB / 10k item 移动 p95 < 100µs"
           (< p95 100)
           (format nil "p50=~dµs p95=~dµs 总=~dms" p50 p95 total))
    (format t "~&@@@   item：p50=~dµs p95=~dµs（10k 次，~dms）~%"
            p50 p95 total))
  (destructuring-bind (p50 p95 total)
      (multiple-value-list (measure document edit:word 2000))
    (check "1MB / 2k word 移动 p95 < 5ms"
           (< p95 5000)
           (format nil "p50=~dµs p95=~dµs 总=~dms" p50 p95 total))
    (format t "~&@@@   word：p50=~dµs p95=~dµs（2k 次，~dms）~%"
            p50 p95 total))
  (destructuring-bind (p50 p95 total)
      (multiple-value-list (measure document edit:paragraph 1000))
    (check "1MB / 1k paragraph 移动 p95 < 20ms"
           (< p95 20000)
           (format nil "p50=~dµs p95=~dµs 总=~dms" p50 p95 total))
    (format t "~&@@@   paragraph：p50=~dµs p95=~dµs（1k 次，~dms）~%"
            p50 p95 total)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ document motion fuzz 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-MOTION-FUZZ-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-MOTION-FUZZ-FAILED~%")
           (uiop:quit 1)))
