;;; check-block-fold-cost.lisp --- 无折叠时 BLOCK-FOLD-RANGES 不做整篇扫描。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-block-fold-cost.lisp
;;;
;;; 2026-12-13 光标快速移动：`BLOCK-FOLD-RANGES` 每次都会
;;; `(%TOP-LEVEL-NODES document)`，把整篇顶层节点 coerce 成 vector，即使一个折叠
;;; 都没有。20k 节点实测 0.47ms/次，而每个光标移动会问不止一次。这里钉住：
;;; 空折叠状态 1000 次查询 <100ms（旧实现 ~472ms），并检查折叠真的生效时仍返回区间。
;;;
;;; 手动探针，不进 make test。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun ms (start)
  (* 1000.0 (/ (- (get-internal-real-time) start)
               internal-time-units-per-second)))

(defun build-doc (paragraphs)
  (let ((nodes '()))
    (dotimes (i paragraphs)
      (push (eikonal.document:make-text-run (format nil "paragraph ~d" i)) nodes)
      (push (eikonal.document:make-line-break) nodes))
    (eikonal.document:make-simple-document
     :nodes (coerce (nreverse nodes) 'vector))))

(let* ((document (build-doc 10000))
       (state (eikonal.fold:make-fold-state :test #'equal :weakness nil))
       (start (get-internal-real-time)))
  (dotimes (i 1000)
    (eikonal.editor.base::block-fold-ranges document state))
  (let ((elapsed (ms start)))
    (format t "~&@@@ 1000 次 block-fold-ranges（无折叠，~d 节点）：~,3fms~%"
            (eikonal.document:document-node-count document) elapsed)
    (check "空折叠状态 1000 次 < 100ms" (< elapsed 100) elapsed)))

;; 语义：真折起来时区间不能消失。用 heading 块 + 两个段落。
(let* ((heading (eikonal.document:make-block
                 :heading
                 (list (eikonal.document:make-text-run "H"))))
       (document (eikonal.document:make-simple-document
                  :nodes (vector heading
                                 (eikonal.document:make-text-run "body")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "more"))))
       (state (eikonal.fold:make-fold-state :test #'equal :weakness nil))
       (key (eikonal.editor.base::block-fold-key heading)))
  (setf (eikonal.fold:fold-expanded-p state key) t)
  (let ((ranges (eikonal.editor.base::block-fold-ranges document state)))
    (check "有折叠时仍返回隐藏区间" (not (null ranges)) ranges)))

(format t "~&@@@ BLOCK-FOLD-COST：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-FOLD-COST-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-FOLD-COST-FAILED~%") (uiop:quit 1)))
