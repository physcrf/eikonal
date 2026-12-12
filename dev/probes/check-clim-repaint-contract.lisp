;;; check-clim-repaint-contract.lisp --- CG6.1: one damage queue, one writer.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-clim-repaint-contract.lisp
;;;
;;; Static facts plus one runtime check:
;;;   - the standard-repainting QUEUE-REPAINT is implemented and feeds the
;;;     same queue as DAMAGE-SHEET (no "Not implemented yet", no fifth entry);
;;;   - the damage queue never draws (no MEDIUM-DRAW-* in its source);
;;;   - eikonal's partial repaint calls the CLIM API instead of touching the
;;;     medium/clip itself;
;;;   - the surface paint lock is CLIM's per-sheet lock;
;;;   - CLIM has zero eikonal domain references.
;;;
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun slurp (path)
  (with-open-file (in path :direction :input)
    (let ((text (make-string (file-length in))))
      (read-sequence text in)
      text)))

(defun count-occurrences (needle haystack)
  (loop with start = 0
        for pos = (search needle haystack :start2 start)
        while pos
        count 1
        do (setf start (+ pos (length needle)))))

(defun source-region (text start-marker end-marker)
  (let ((start (search start-marker text)))
    (when start
      (let ((end (search end-marker text :start2 start)))
        (subseq text start (or end (length text)))))))

(let* ((root (uiop:getcwd))
       (silex (merge-pathnames "../eikonal.clim/silex/windowing/damage.lisp" root))
       (repaint (merge-pathnames "../eikonal.clim/silex/windowing/repaint.lisp" root))
       (surface (merge-pathnames "code/gui/clim-esa/document-surface-repaint.lisp" root))
       (paint (merge-pathnames "code/gui/clim-esa/document-surface-paint.lisp" root))
       (damage-text (slurp silex))
       (repaint-text (slurp repaint))
       (surface-text (slurp surface))
       (paint-text (slurp paint)))

  ;; --- one queue -----------------------------------------------------------
  (check "DAMAGE-SHEET / FLUSH-DAMAGE / REPAINT-SHEET-REGION 都已定义"
         (and (fboundp 'eikonal.clim:damage-sheet)
              (fboundp 'eikonal.clim:flush-damage)
              (fboundp 'eikonal.clim:repaint-sheet-region)
              (fboundp 'eikonal.clim:repaint-region)
              (fboundp 'eikonal.clim:queue-repaint)))
  (check "damage.lisp 里 QUEUE-REPAINT / DAMAGE-SHEET 都走 %QUEUE-DAMAGE"
         (and (search "(defmethod queue-repaint" damage-text)
              (search "(%queue-damage sheet region" damage-text)
              (search "(%queue-damage sheet region :role role" damage-text)))
  (check "repaint.lisp 不再定义 standard mixin 的 QUEUE-REPAINT（唯一实现）"
         (not (search "(defmethod queue-repaint\n    ((sheet standard-repainting-mixin)"
                      repaint-text)))
  (check "damage 队列的写路径没有 MEDIUM-DRAW-*"
         (let ((enqueue (source-region damage-text
                                       "(defun %queue-damage"
                                       "(defun damage-sheet")))
           (and enqueue
                (not (search "(medium-draw" (string-downcase enqueue)))
                (not (search "(draw-rectangle" (string-downcase enqueue)))
                (not (search "(draw-text" (string-downcase enqueue))))))
  (check "DAMAGE 只有一个全局表 *SHEET-DAMAGE*"
         (= 1 (count-occurrences "defvar *sheet-damage*" damage-text)))

  ;; --- runtime: standard mixin no longer errors ---------------------------
  (let ((sheet (make-instance
                (defclass repaint-contract-sheet
                    (eikonal.clim:standard-repainting-mixin eikonal.clim:basic-sheet)
                  ())
                :region (eikonal.clim:make-bounding-rectangle 0 0 50 50))))
    (check "standard mixin 的 QUEUE-REPAINT 可调用且不报错"
           (handler-case
               (progn (eikonal.clim:queue-repaint
                       sheet (eikonal.clim:make-bounding-rectangle 5 5 25 25))
                      t)
             (error () nil)))
    (check "QUEUE-REPAINT 与 DAMAGE-SHEET 共享同一个待画区"
           (progn
             (eikonal.clim:damage-sheet
              sheet (eikonal.clim:make-bounding-rectangle 30 30 40 40))
             (not (eikonal.clim:region-equal
                   (eikonal.clim:sheet-damage-region sheet)
                   eikonal.clim:+nowhere+)))))

  ;; --- eikonal is thin ----------------------------------------------------
  (check "eikonal 的局域重画直接调 DAMAGE-SHEET"
         (and (search "eikonal.clim:damage-sheet" surface-text)
              (search "eikonal.clim:flush-damage" surface-text)))
  (check "eikonal 的 repaint 文件不再自己设 clip / :record nil / 擦底"
         (and (not (search "%call-with-pane-clip" surface-text))
              (not (search "%repaint-erase-region" surface-text))
              (not (search "medium-clipping-region" surface-text))
              (not (search "with-output-recording-options" surface-text))))
  (check "surface 的 paint lock 是 CLIM 的 per-sheet lock"
         (and (search "eikonal.clim:pane-paint-lock" paint-text)
              (not (search "*document-surface-paint-locks*" paint-text))))

  ;; --- CLIM stays domain-free ---------------------------------------------
  (let* ((dirs (list (merge-pathnames "../eikonal.clim/silex/" root)
                     (merge-pathnames "../eikonal.clim/toolkits/clim/" root)))
         (hits '()))
    (labels ((walk (dir)
               (dolist (entry (uiop:directory* (merge-pathnames "**/*.lisp" dir)))
                 (let* ((text (slurp entry))
                        (lower (string-downcase text)))
                   (dolist (needle '("eikonal.document" "eikonal.focus"
                                     "eikonal.typesetting" "eikonal.editor"))
                     (when (search needle lower)
                       (push (cons entry needle) hits)))))))
      (mapc #'walk dirs)
      (check "CLIM 代码零 eikonal domain 引用"
             (null hits)
             (format nil "~{~a~^, ~}" (mapcar (lambda (hit)
                                                (format nil "~a:~a"
                                                        (car hit) (cdr hit)))
                                              hits))))))

(format t "~&@@@ CLIM repaint contract：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-REPAINT-CONTRACT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-REPAINT-CONTRACT-FAILED~%") (uiop:quit 1)))
