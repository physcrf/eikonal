;;; check-error-restarts.lisp --- LQ1.1: 保存 / 页面 / 命令边界的恢复点。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-error-restarts.lisp
;;;
;;; 覆盖：原子写盘 :retry；保存失败 :retry/:abort；tree 文档加载 :retry；
;;; 页面构造器失败保留占位并可 :retry 重新求值。全部是 headless 探针。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 4096)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

;;; --- atomic output file: write fails once, retry succeeds -----------------
(let* ((path (merge-pathnames ".scratch/lq11-atomic-retry.txt" (uiop:getcwd)))
       (attempts 0))
  (ensure-directories-exist path)
  (handler-bind ((error (lambda (condition)
                          (let ((restart (find-restart :retry condition)))
                            (when restart (invoke-restart restart))))))
    (let ((result (eikonal.file-io:call-with-atomic-output-file
                   path
                   (lambda (out)
                     (incf attempts)
                     (when (= attempts 1)
                       (error "transient write failure"))
                     (write-string "retried" out)))))
      (check "原子写盘 :retry 后成功"
             (and result (= attempts 2)
                  (string= "retried" (read-text path))
                  t))))
  (ignore-errors (delete-file path)))

;;; --- save restart wrapper: :retry and :abort ------------------------------
(let ((attempts 0))
  (handler-bind ((error (lambda (condition)
                          (let ((restart (find-restart :retry condition)))
                            (when restart (invoke-restart restart))))))
    (check "保存 :retry 重跑 thunk"
           (and (eq :saved
                    (eikonal.file-io:call-with-save-restarts
                     nil (lambda (&key force)
                           (declare (ignore force))
                           (incf attempts)
                           (if (= attempts 1)
                               (error "transient save failure")
                               :saved))))
                (= attempts 2)
                t))))
(let ((attempts 0))
  (handler-bind ((error (lambda (condition)
                          (let ((restart (find-restart :abort condition)))
                            (when restart (invoke-restart restart))))))
    (check "保存 :abort 返回 NIL 不写盘"
           (and (null (eikonal.file-io:call-with-save-restarts
                       nil (lambda (&key force)
                             (declare (ignore force))
                             (incf attempts)
                             (error "save failed"))))
                (= attempts 1)
                t))))

;;; --- tree document load: reader fails once, :retry succeeds --------------
(let* ((path (merge-pathnames ".scratch/lq11-page-retry.lq11retry" (uiop:getcwd)))
       (attempts 0))
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string "dummy" out))
  (eikonal.file-io:register-document-format
   "lq11-retry"
   :types '("lq11retry")
   :reader (lambda (p)
             (declare (ignore p))
             (incf attempts)
             (if (= attempts 1)
                 (error "first page read fails")
                 (eikonal.file-io:make-tree-document)))
   :writer (lambda (document out)
             (declare (ignore document out))
             nil))
  (unwind-protect
       (handler-bind ((error (lambda (condition)
                               (let ((restart (find-restart :retry condition)))
                                 (when restart (invoke-restart restart))))))
         (let ((document (eikonal.file-io:tree-document-load path)))
           (check "tree 文档加载 :retry 重读成功"
                  (and document (= attempts 2) t))))
    (eikonal.file-io:unregister-document-format '("lq11retry"))
    (ignore-errors (delete-file path))))

;;; --- page form: failure becomes a placeholder, :retry can re-evaluate ----
(defvar *lq11-page-attempts* 0)
(defun lq11-flaky-operator ()
  (incf *lq11-page-attempts*)
  (if (= *lq11-page-attempts* 1)
      (error "first evaluation fails")
      :ok))
(eikonal.page:define-page-operator 'lq11-flaky-operator :provider :core)

(let ((*lq11-page-attempts* 0))
  (let ((value (eikonal.page:eval-page-form '(lq11-flaky-operator))))
    (check "页面构造器失败保留占位对象"
           (and (typep value 'eikonal.document:placeholder-object)
                (= *lq11-page-attempts* 1)
                t))))
(let ((*lq11-page-attempts* 0))
  (let ((first (eikonal.page:eval-page-form '(lq11-flaky-operator)))
        (second (eikonal.page:eval-page-form '(lq11-flaky-operator))))
    (check "页面形式失败后保留占位，再次求值可成功"
           (and (typep first 'eikonal.document:placeholder-object)
                (eq second :ok)
                (= *lq11-page-attempts* 2)
                t))))

(format t "~&@@@ 错误恢复点：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
