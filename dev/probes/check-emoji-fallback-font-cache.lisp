;;; check-emoji-fallback-font-cache.lisp --- emoji/符号回退字体查找不能每次启动都 fork fc-match。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-emoji-fallback-font-cache.lisp
;;;
;;; 用户 2026-12-14「刚打开 eikonal 的时候，输入框会卡顿一下」。冷启动打断采样
;;; （startup-frame.txt 的 [启动采样]）里，那 1.2s 的 frame 线程停顿有 6 份样本落在
;;; EIKONAL.CLIM.TRUETYPE:FIND-FONTCONFIG-FONT 上 —— 它是 `fc-match -v 族名`（一次
;;; 进程 ~50ms，输出整份字体信息），没有任何缓存；而 EMOJI-FALLBACK-FONT-PATHNAMES
;;; 对三个候选族各问一次，启动时还被两处调用（FONT-FALLBACK-SOURCES 与
;;; INSTALL-EMOJI-FALLBACK-FONTS）→ 一二轮 6 次子进程 ≈ 0.3s。
;;;
;;; 判据：
;;;   A. 同一批族名第二次查找必须几乎免费（<2ms）—— 父提交上又 fork 三次（≥15ms）。
;;;   B. 两次结果一致（缓存不能改答案）。
;;;   C. 清掉内存表后从盘上读回来仍然 <2ms（冷启动第一次也不必等子进程）。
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

(cl:in-package #:cl-user)

(let* ((first-val nil)
       (second-val nil)
       (first (eikonal.editor.base::probe-ms
               (lambda () (setf first-val (eikonal.editor.base::emoji-fallback-font-pathnames)))))
       (second (eikonal.editor.base::probe-ms
                (lambda () (setf second-val (eikonal.editor.base::emoji-fallback-font-pathnames))))))
  (format t "~&@@@ 首次查找 ~a ms / 同一批族名再来一次 ~a ms / 命中 ~d 个文件~%"
          first second (length first-val))
  (check "同一批族名第二次不再 fork fc-match（<2ms）"
         (and second (< second 2))
         (format nil "~a ms（首次 ~a ms）" second first))
  (check "缓存不改答案（两次一致）"
         (equal first-val second-val)
         (format nil "~a vs ~a" (length first-val) (length second-val)))
  (if (fboundp 'eikonal.editor.base::fontconfig-font-path-cache-file)
      (let* ((file (eikonal.editor.base::fontconfig-font-path-cache-file))
             (third nil)
             (ms nil))
        (check "结果落盘" (and (probe-file file) t) (namestring file))
        (when (probe-file file)
          (clrhash (symbol-value (find-symbol "*FONTCONFIG-FONT-PATH-CACHE*"
                                              "EIKONAL.EDITOR.BASE")))
          (eikonal.editor.base::load-fontconfig-font-path-cache)
          (setf ms (eikonal.editor.base::probe-ms
                    (lambda ()
                      (setf third (eikonal.editor.base::emoji-fallback-font-pathnames)))))
          (check "从盘上读回来也不再 fork（<2ms）"
                 (and third (equal third first-val) (< ms 2))
                 (format nil "~a ms / ~a 个文件" ms (length third)))))
      (format t "~&@@@ （父提交没有落盘缓存，跳过 C）~%")))

(format t "~&@@@ emoji 回退字体查找缓存探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
