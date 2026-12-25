;;; RD8.4 完整论文（~7398 节点 / 2552 公式）基准探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-rd8-paper.lisp
;;;
;;; 默认打开仓库外的 ../main_v2.eikon（可用 EIKONAL_RD8_PAPER 覆盖；图片资产从
;;; 论文旁的 figs/ 解析，不把论文/图片加进仓库）。记录：
;;;   - 首次打开耗时、节点/公式计数；
;;;   - 顶部第一个 display 公式（一个四行 array，压力样本）的键入 band/total；
;;;   - 一个 40..120 字符的普通 display 公式的键入、Tab 结构命令（sqrt）；
;;;   - 含公式正文段（公式前后的 text-run）键入；
;;;   - band 次数/高度、full/fallback、按键 alloc/GC。
;;;
;;; 这是“规模基准”，不是核心门禁：band/total p95 与 30ms 目标并列报告，若规模
;;; 布局本身仍慢（论文每键约 40MB 分配、几乎每键一次 GC），按 RD8.4 记入任务页
;;; 与路线图另立切片，不在本切片里暗改布局算法。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (dolist (system '("eikonal.editor" "eikonal.editor.api" "eikonal.eikon"
                    "eikonal.eikon.generic" "eikonal.math" "eikonal.image"
                    "eikonal.ebib.page" "eikonal.pdf"))
    (ql:quickload system :silent t)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 2000))
        until (funcall predicate)
        do (sleep 0.0005))
  (funcall predicate))

(defun percentile (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (index (min (1- (length sorted))
                     (max 0 (floor (* p (length sorted)))))))
    (nth index sorted)))
(defun median (values) (percentile values 0.5))

(defun ms-since (start)
  (* 1000.0 (/ (- (get-internal-real-time) start)
               internal-time-units-per-second)))

(defparameter *paper*
  (or (uiop:getenv "EIKONAL_RD8_PAPER")
      "/home/crf/.quicklisp/local-projects/main_v2.eikon"))
(unless (probe-file *paper*)
  (format t "~&@@@ 论文基准跳过：找不到 ~a（用 EIKONAL_RD8_PAPER 指定）~%"
          *paper*)
  (uiop:quit 0))

(defvar *frame* nil)
(defvar *formula* nil)
(defvar *formula-index* nil)
(defvar *formula-state* nil)
(defvar *gc-count* 0)
(pushnew (lambda () (incf *gc-count*)) sb-ext:*after-gc-hooks*)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd8 paper probe"))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))
(defun session ()
  (eikonal.editor.api:document-surface-session (pane)))
(defun document ()
  (eikonal.editor.api:session-document (session)))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 15))))
       (funcall thunk)))
   :seconds 120))

(defun %counts ()
  (list eikonal.editor.surface:*document-surface-refresh-count*
        eikonal.editor.surface:*document-surface-band-repaint-count*
        eikonal.editor.surface:*document-surface-repaint-fallback-count*))
(defun reset-metrics ()
  (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
  (eikonal.editor.surface:document-surface-reset-refresh-counts))

(defun document-counts ()
  "Walk the whole tree: the paper has nested blocks too (7398 nodes, 2552 formulas)."
  (let ((nodes (eikonal.document:document-nodes (document)))
        (all 0) (formulas 0) (display 0) (inline 0))
    (labels ((walk (node)
               (incf all)
               (when (eq (eikonal.document:node-kind node) :inline-object)
                 (let ((object (eikonal.document:node-object node)))
                   (when (typep object 'eikonal.math:formula)
                     (incf formulas)
                     (if (eq (eikonal.math:formula-style object) :display)
                         (incf display)
                         (incf inline)))))
               (dolist (child (ignore-errors
                               (eikonal.document:node-children node)))
                 (walk child))))
      (dolist (node nodes) (walk node)))
    (values (length nodes) all formulas display inline)))

(defun find-first-display ()
  "First display formula (top-level)."
  (loop for i below (length (eikonal.document:document-nodes (document)))
        for node = (eikonal.document:document-node-at (document) i)
        when (and (eq (eikonal.document:node-kind node) :inline-object)
                  (typep (eikonal.document:node-object node) 'eikonal.math:formula)
                  (eq (eikonal.math:formula-style
                       (eikonal.document:node-object node))
                      :display))
          do (return i)))

(defun find-moderate-display ()
  "A display formula whose LaTeX source is 40..120 characters (not the huge
first array)."
  (loop for i below (length (eikonal.document:document-nodes (document)))
        for node = (eikonal.document:document-node-at (document) i)
        for object = (and (eq (eikonal.document:node-kind node) :inline-object)
                          (typep (eikonal.document:node-object node)
                                 'eikonal.math:formula)
                          (eikonal.document:node-object node))
        for latex = (and object
                         (eq (eikonal.math:formula-style object) :display)
                         (eikonal.math:formula->latex object))
        when (and latex (<= 40 (length latex) 120))
          do (return (values i latex))))

(defun prepare-formula (index)
  "Put the caret on the formula at INDEX and focus its structural editor on a
valid cell.  Returns a plist; the caller reads it on the main thread."
  (on-frame
   (lambda ()
     (let* ((eikonal.clim:*application-frame* *frame*)
            (s (session))
            (view (eikonal.editor.api:session-view-state s))
            (document (eikonal.editor.api:session-document s))
            (formula (eikonal.document:node-object
                      (eikonal.document:document-node-at document index)))
            (path (or (first (eikonal.math::formula-cell-paths formula))
                      (vector))))
       (eikonal.editor.surface:document-surface-set-caret
        (pane) (eikonal.document:make-document-position index 0))
       (eikonal.editor.surface:document-surface-ensure-caret-visible (pane))
       (let* ((state (eikonal.math:ensure-formula-edit-state view)))
         (eikonal.math:formula-editor-focus state formula path 0)
         (eikonal.editor.surface:document-surface-refresh (pane))
         (setf cl-user::*formula* formula
               cl-user::*formula-index* index
               cl-user::*formula-state* state))
       (list :index index
             :cells (length (eikonal.math::formula-cell-paths formula))
             :path path
             :latex-length (length (eikonal.math:formula->latex formula)))))))

(defun read-formula-latex (index)
  (on-frame
   (lambda ()
     (let ((formula (eikonal.document:node-object
                     (eikonal.document:document-node-at (document) index))))
       (eikonal.math:formula->latex formula)))))

(defun benchmark-formula-typing (label index keys)
  "Type KEYS x characters into the prepared formula; measure band/total/alloc/GC."
  (let ((before (%counts))
        (band-times '()) (totals '()) (allocs '()) (gcs '()) (heights '()))
    (dotimes (i keys)
      (let* ((start (get-internal-real-time))
             (gc-start *gc-count*)
             (alloc-start (sb-ext:get-bytes-consed)))
        (on-frame
         (lambda ()
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.surface:document-surface-try-inline-object-insert
              (pane) #\x))))
        (push (ms-since start) totals)
        (push eikonal.editor.surface:*document-surface-last-band-ms* band-times)
        (push eikonal.editor.surface:*document-surface-last-band-height* heights)
        (push (- *gc-count* gc-start) gcs)
        (push (- (sb-ext:get-bytes-consed) alloc-start) allocs)))
    (let ((after (%counts))
          (b50 (median band-times)) (b95 (percentile band-times 0.95))
          (t50 (median totals)) (t95 (percentile totals 0.95)))
      (format t "~&@@@ ~a：band p50 ~ams / p95 ~ams / max ~ams；total p50 ~ams / p95 ~ams；band-height p50 ~s / max ~s；full ~d→~d；fallback ~d→~d；alloc/key ~,1fMB；GC/键 ~s~%"
              label b50 b95 (reduce #'max band-times) t50 t95
              (median heights) (reduce #'max heights)
              (first before) (first after)
              (third before) (third after)
              (/ (median allocs) 1000000.0) (median gcs))
      (check (format nil "~a 的键入只落行带（无整窗刷新/回退）" label)
             (and (> (second after) (second before))
                  (= (first after) (first before))
                  (= (third after) (third before)))
             (format nil "band ~d→~d full ~d→~d fallback ~d→~d"
                     (second before) (second after)
                     (first before) (first after)
                     (third before) (third after)))
      (format t "~&@@@ ~a：band p95 是否 ≤30ms（信息，不改变 RD8.4 记录）：~a~%"
              label (if (<= b95 30) "是" "否"))
      after)))

(defun benchmark-structure (label index)
  (let* ((before (%counts))
         (latex-before (read-formula-latex index)))
    (eikonal.clim:execute-frame-command
     *frame* (list 'eikonal.math::formula-structure-sqrt))
    (wait-until (lambda ()
                  (let ((now (%counts)))
                    (and (or (> (second now) (second before))
                             (> (first now) (first before)))
                         (not (eikonal.editor.surface:document-surface-refresh-pending-p
                               (pane))))))
                :seconds 30)
    (sleep 0.1)
    (let ((after (%counts))
          (latex-after (read-formula-latex index)))
      (format t "~&@@@ ~a 结构 sqrt：band ~d→~d，full ~d→~d，fallback ~d→~d，latex-before=~s，latex-after=~s~%"
              label (second before) (second after)
              (first before) (first after) (third before) (third after)
              latex-before latex-after)
      (check (format nil "~a 结构命令走局部行带" label)
             (and (> (second after) (second before))
                  (= (first after) (first before))
                  (= (third after) (third before))))
      (check (format nil "~a 结构命令改到公式（含 sqrt）" label)
             (and (stringp latex-after)
                  (search "sqrt" latex-after :test #'char-equal))))))

(defun find-text-before-formula ()
  (loop for i from 1 below (1- (length (eikonal.document:document-nodes (document))))
        for node = (eikonal.document:document-node-at (document) i)
        for next = (eikonal.document:document-node-at (document) (1+ i))
        when (and (eq (eikonal.document:node-kind node) :text)
                  (eq (eikonal.document:node-kind next) :inline-object)
                  (typep (eikonal.document:node-object next) 'eikonal.math:formula))
          do (return i)))

(defun benchmark-body-text (index keys)
  (on-frame
   (lambda ()
     (let ((eikonal.clim:*application-frame* *frame*))
       (eikonal.editor.surface:document-surface-set-caret
        (pane) (eikonal.document:make-document-position index 0))
       (eikonal.editor.surface:document-surface-ensure-caret-visible (pane))
       (eikonal.editor.surface:document-surface-refresh (pane)))))
  (let ((before (%counts))
        (totals '()) (edits '()) (ensures '()) (band-times '()) (layouts '()))
    (dotimes (i keys)
      (let ((start (get-internal-real-time))
            (timings nil))
        (setf timings
              (on-frame
               (lambda ()
                 (let* ((eikonal.clim:*application-frame* *frame*)
                        (s (session))
                        (document (eikonal.editor.api:session-document s))
                        (p (eikonal.document:make-document-position index 0))
                        (t0 (get-internal-real-time)))
                   (eikonal.editor.api:session-edit
                    s :insert-text
                    :range (eikonal.document:make-document-range p p)
                    :nodes "Q")
                   (let ((t1 (get-internal-real-time)))
                     (eikonal.editor.surface:document-surface-ensure-caret-visible (pane))
                     (let ((t2 (get-internal-real-time)))
                       (eikonal.editor.surface:document-surface-edit-finished (pane))
                       (let ((t3 (get-internal-real-time)))
                         (list (* 1000.0 (/ (- t1 t0) internal-time-units-per-second))
                               (* 1000.0 (/ (- t2 t1) internal-time-units-per-second))
                               (* 1000.0 (/ (- t3 t2) internal-time-units-per-second))))))))))
        (push (ms-since start) totals)
        (push (first timings) edits)
        (push (second timings) ensures)
        (push (third timings) band-times)
        (push eikonal.editor.surface:*document-surface-last-layout-ms* layouts)))
    (let ((after (%counts)))
      (format t "~&@@@ 含公式正文段（text-run ~d）键入：total p50 ~ams / p95 ~ams；session-edit p50 ~ams；ensure-caret/layout p50 ~ams / p95 ~ams；edit-tail p50 ~ams（layout-last ~s）；band ~d→~d，full ~d→~d，fallback ~d→~d~%"
              index (median totals) (percentile totals 0.95)
              (median edits) (median ensures) (percentile ensures 0.95)
              (median band-times) (median layouts)
              (second before) (second after)
              (first before) (first after)
              (third before) (third after))
      (check "含公式正文段键入只落行带（无整窗刷新/回退）"
             (and (> (second after) (second before))
                  (= (first after) (first before))
                  (= (third after) (third before)))))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
       (eikonal.editor.surface:document-surface-reset-refresh-counts)
       (let ((start (get-internal-real-time)))
         (on-frame (lambda ()
                     (let ((eikonal.clim:*application-frame* *frame*))
                       (eikonal.editor.api:open-path *paper*))))
         (format t "~&@@@ 打开整篇论文：~,1fms；full=~d band=~d fallback=~d；width=~s~%"
                 (ms-since start)
                 eikonal.editor.surface:*document-surface-refresh-count*
                 eikonal.editor.surface:*document-surface-band-repaint-count*
                 eikonal.editor.surface:*document-surface-repaint-fallback-count*
                 *paper*)
         ;; A first explicit main-surface full refresh (if the open path did not
         ;; draw it, this is the first screen; if it did, it measures the retained
         ;; page replay).
         (eikonal.editor.surface:document-surface-reset-refresh-counts)
         (let ((start (get-internal-real-time)))
           (on-frame (lambda ()
                       (let ((eikonal.clim:*application-frame* *frame*))
                         (eikonal.editor.surface:document-surface-refresh (pane)))))
           (format t "~&@@@ 首屏 full refresh：wall ~,1fms；refresh-ms=~s layout-ms=~s~%"
                   (ms-since start)
                   eikonal.editor.surface:*document-surface-last-refresh-ms*
                   eikonal.editor.surface:*document-surface-last-layout-ms*)))
       (multiple-value-bind (top all formulas display inline) (document-counts)
         (format t "~&@@@ 论文计数：top-level ~d，总节点 ~d，inline-object 公式 ~d（display ~d，inline ~d）~%"
                 top all formulas display inline))
       (let ((first (find-first-display))
             (moderate (find-moderate-display)))
         (when first
           (format t "~&@@@ 第一个 display 公式 index=~d~%" first)
           (prepare-formula first)
           (sleep 0.05)
           (benchmark-formula-typing "顶部大 display 公式" first 20)
           (on-frame (lambda ()
                       (let ((state cl-user::*formula-state*))
                         (eikonal.math::formula-editor-flush-typing state)))))
         (when moderate
           (format t "~&@@@ 普通 display 公式 index=~d~%" moderate)
           (prepare-formula moderate)
           (sleep 0.05)
           (benchmark-formula-typing "普通 display 公式" moderate 30)
           (on-frame (lambda ()
                       (let ((state cl-user::*formula-state*))
                         (eikonal.math::formula-editor-flush-typing state))))
           (benchmark-structure "普通 display 公式" moderate)))
       (let ((text-index (find-text-before-formula)))
         (when text-index
           (format t "~&@@@ 含公式正文段 text-run index=~d~%" text-index)
           (benchmark-body-text text-index 20)))
       (sleep 0.2))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*))))

(format t "~&@@@ RD8 论文基准检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD8-PAPER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD8-PAPER-FAILED~%") (uiop:quit 1)))
