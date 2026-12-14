;;; check-fontconfig-face-cache.lisp --- 同一个 fontconfig 查询只能 fork 一次 fc-match。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-fontconfig-face-cache.lisp
;;;
;;; 用户 2026-12-14「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
;;; 冷启动打断采样的归并（见 startup-frame.txt 的 [启动采样]）把 frame 线程那 1.4s 停在：
;;;
;;;   3: (UIOP/LAUNCH-PROGRAM:LAUNCH-PROGRAM ("fc-match" "-f" "%{file}\t%{index}"
;;;                                           "Noto Sans CJK SC") ...)
;;;
;;; 也就是 CJK-FONT.LISP 的 %FONTCONFIG-FACE：每个查询 fork 一个 fc-match 子进程
;;; （实测 ~23ms/次），而 apply-theme / 字体作用域重装 / 换主题都会把同一批查询再问一遍。
;;;
;;; 判据：
;;;   A. 同一查询第二次必须几乎免费（<2ms）—— 父提交上又是一次子进程（≥15ms）。
;;;   B. 两次结果一致（缓存不能改答案）。
;;;   C. 结果落到状态目录，清掉内存表再读回来，仍然 <2ms（冷启动不必再等子进程）。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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

(cl:in-package #:eikonal.editor.base)

(defun probe-ms (thunk)
  (let ((t0 (get-internal-real-time)))
    (funcall thunk)
    (round (/ (- (get-internal-real-time) t0) 1000))))

(defun probe-face (query)
  (multiple-value-list (%fontconfig-face query)))

(cl:in-package #:cl-user)

(let* ((query "Noto Sans CJK SC")
       (first-val nil)
       (second-val nil)
       (first (eikonal.editor.base::probe-ms
               (lambda () (setf first-val (eikonal.editor.base::probe-face query)))))
       (second (eikonal.editor.base::probe-ms
                (lambda () (setf second-val (eikonal.editor.base::probe-face query))))))
  (format t "~&@@@ 首次 fc-match ~a ms / 同一查询再来一次 ~a ms / 结果 ~a~%"
          first second first-val)
  (check "同一查询第二次不再 fork fc-match（<2ms）"
         (and second (< second 2))
         (format nil "~a ms" second))
  (check "缓存不改答案（两次一致）"
         (equal first-val second-val)
         (format nil "~a vs ~a" first-val second-val))
  (if (fboundp 'eikonal.editor.base::fontconfig-face-cache-file)
      (let* ((file (eikonal.editor.base::fontconfig-face-cache-file))
             (third nil)
             (ms nil))
        (check "结果落盘" (and (probe-file file) t) (namestring file))
        (when (probe-file file)
          (clrhash (symbol-value (find-symbol "*FONTCONFIG-FACE-CACHE*"
                                              "EIKONAL.EDITOR.BASE")))
          (eikonal.editor.base::load-fontconfig-face-cache)
          (setf ms (eikonal.editor.base::probe-ms
                    (lambda () (setf third (eikonal.editor.base::probe-face query)))))
          (check "从盘上读回来也不再 fork（<2ms）"
                 (and third (< ms 2))
                 (format nil "~a ms / ~a" ms third))))
      (format t "~&@@@ （父提交没有落盘缓存，跳过 C）~%")))

(format t "~&@@@ fontconfig 查询缓存探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
