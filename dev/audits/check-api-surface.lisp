;;; API 分层审计（LM1-D）：eikonal.api 的稳定 / 实验 / 内部三层。
;;;
;;;   sbcl --non-interactive --load check-api-surface.lisp
;;;
;;; 回答四个问题：
;;;   1. 分层表与 `EIKONAL.API` 的实际导出**一一对应**（多/少/重复都红）；
;;;   2. 每个导出符号都有层级，0 个未分类；稳定面非空；
;;;   3. 稳定面的每个符号都有文档字符串（承诺要写清楚）；
;;;   4. 九个同级包与 `documentation/extending.md` 只引用 :STABLE；引用
;;;      :EXPERIMENTAL / :INTERNAL 一律失败（要扩稳定面就改表 + 文档，不是偷偷用）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t))

(defparameter *workspace-root*
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../../.." (uiop:pathname-directory-pathname
                                           *load-truename*))))
  "九个同级包所在的父目录。")

(defparameter *checkout-root*
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../../" (uiop:pathname-directory-pathname
                                          *load-truename*))))
  "本 checkout（文档与 asd 在这里）。")

(defparameter *package-directories*
  '("eikonal.pdf" "eikonal.eikon" "eikonal.smex" "eikonal.markdown"
    "eikonal.link" "eikonal.ebib" "eikonal.latex" "eikonal.math"
    "eikonal.image"))

;;; ---------------------------------------------------------------------------
;;; 1. 表 ↔ 导出
;;; ---------------------------------------------------------------------------

(defun exported-symbols ()
  (let ((symbols '()))
    (do-external-symbols (symbol (find-package :eikonal.api))
      (push symbol symbols))
    (sort symbols #'string-lessp :key #'symbol-name)))

(defun table-groups ()
  eikonal.api::*api-surface*)

(let* ((exported (exported-symbols))
       (groups (table-groups))
       (listed (loop for group in groups append (rest group)))
       (duplicates (loop for symbol in listed
                         when (> (count symbol listed :test #'eq) 1)
                           collect symbol))
       (missing (set-difference exported listed :test #'eq))
       (extra (set-difference listed exported :test #'eq)))
  (check "分层表覆盖全部 eikonal.api 导出" (null missing)
         (format nil "未分类 ~d 个：~s" (length missing)
                 (mapcar #'symbol-name (subseq missing 0 (min 10 (length missing))))))
  (check "分层表没有表外符号" (null extra)
         (format nil "多出 ~d 个：~s" (length extra)
                 (mapcar #'symbol-name (subseq extra 0 (min 10 (length extra))))))
  (check "分层表没有重复归类" (null duplicates)
         (format nil "~s" (mapcar #'symbol-name duplicates)))
  (check "导出符号数 = 分层表项数"
         (= (length exported) (length listed))
         (format nil "导出 ~d，表 ~d" (length exported) (length listed)))
  (check "每个导出符号都有层级（0 未分类）"
         (every (lambda (symbol) (eikonal.api:api-stability symbol)) exported))
  (check "稳定面非空（> 100）"
         (> (length (eikonal.api:api-symbols :stable)) 100)
         (format nil "~d" (length (eikonal.api:api-symbols :stable))))
  (check "内部面非空（把历史导出收在一层）"
         (plusp (length (eikonal.api:api-symbols :internal))))
  (check "分层表版本是正整数"
         (and (integerp eikonal.api::+api-surface-version+)
              (plusp eikonal.api::+api-surface-version+)))
  (format t "~&@@@ 分层：稳定 ~d / 实验 ~d / 内部 ~d，合计 ~d~%"
          (length (eikonal.api:api-symbols :stable))
          (length (eikonal.api:api-symbols :experimental))
          (length (eikonal.api:api-symbols :internal))
          (length exported)))

;;; ---------------------------------------------------------------------------
;;; 2. 稳定面必须有文档字符串
;;; ---------------------------------------------------------------------------

(defun documented-p (symbol)
  (or (documentation symbol 'function)
      (documentation symbol 'variable)
      (documentation symbol 'type)
      (documentation symbol 'compiler-macro)))

(let* ((stable (eikonal.api:api-symbols :stable))
       (undocumented (remove-if #'documented-p stable)))
  (check "稳定面的每个符号都有文档字符串"
         (null undocumented)
         (format nil "缺 ~d 个：~s" (length undocumented)
                 (mapcar #'symbol-name (subseq undocumented 0 (min 10 (length undocumented)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 九个包与 extending.md 只引用稳定面
;;; ---------------------------------------------------------------------------

(defun code-only (line)
  "去掉字符串与行注释，只留代码部分。"
  (with-output-to-string (out)
    (let ((in-string nil) (escaped nil))
      (loop for char across line
            do (cond (escaped (setf escaped nil))
                     ((and in-string (char= char #\\)) (setf escaped t))
                     ((char= char #\") (setf in-string (not in-string)))
                     ((and (not in-string) (char= char #\;)) (loop-finish))
                     ((not in-string) (write-char char out)))))))

(defparameter *api-marker* "api:")

(defun api-references (path)
  "PATH 里所有 `api:name` / `eikonal.api:name` 的符号名（大写）。"
  (let ((found '()))
    (with-open-file (in path :external-format :utf-8)
      (loop for line = (read-line in nil nil)
            while line
            do (let ((code (string-downcase (code-only line))))
                 (loop for start = (search *api-marker* code)
                         then (search *api-marker* code :start2 (1+ start))
                       while start
                       do (let* ((from (+ start (length *api-marker*)))
                                 (to (or (position-if
                                          (lambda (char)
                                            (not (or (alphanumericp char)
                                                     (find char "-*+/<>!?=._"))))
                                          code :start from)
                                         (length code))))
                            (when (> to from)
                              (push (string-upcase (subseq code from to)) found)))))))
    found))

(defun package-files (directory)
  (remove-if (lambda (path)
               (let ((name (namestring path)))
                 (or (uiop:directory-pathname-p path)
                     (search "/dist/" name)
                     (search "/.git/" name)
                     (search "/_eikonal-fasl/" name)
                     (search "/_test-tmp/" name))))
             (append (directory (merge-pathnames "**/*.lisp" directory))
                     (directory (merge-pathnames "**/*.asd" directory)))))

(let ((offenders '())
      (scanned 0))
  (dolist (name *package-directories*)
    (let ((directory (uiop:ensure-directory-pathname (merge-pathnames name *workspace-root*))))
      (when (uiop:directory-exists-p directory)
        (incf scanned)
        (dolist (file (package-files directory))
          (dolist (reference (remove-duplicates (api-references file)
                                                :test #'string=))
            (let ((symbol (find-symbol reference (find-package :eikonal.api))))
              (when (and symbol
                         (not (eq :stable (eikonal.api:api-stability symbol))))
                (push (list (enough-namestring file *workspace-root*)
                            reference
                            (eikonal.api:api-stability symbol))
                      offenders))))))))
  (check "扫描到九个包" (= scanned 9) (format nil "~d" scanned))
  (check "九个包只引用 :STABLE 符号"
         (null offenders)
         (format nil "~d 处：~s" (length offenders) (subseq offenders 0 (min 8 (length offenders))))))

(let* ((file (merge-pathnames "documentation/extending.md" *checkout-root*))
       (offenders '()))
  (dolist (reference (remove-duplicates (api-references file) :test #'string=))
    (let ((symbol (find-symbol reference (find-package :eikonal.api))))
      (when (and symbol
                 (not (eq :stable (eikonal.api:api-stability symbol))))
        (push (list reference (eikonal.api:api-stability symbol)) offenders))))
  (check "extending.md 只引用 :STABLE 符号"
         (null offenders)
         (format nil "~s" offenders)))

;;; ---------------------------------------------------------------------------
;;; 4. 文档与门禁
;;; ---------------------------------------------------------------------------

(check "api-stability.md 存在并写明冻结规则"
       (let ((path (merge-pathnames "documentation/api-stability.md"
                                    *checkout-root*)))
         (and (probe-file path)
              (with-open-file (in path :external-format :utf-8)
                (loop for line = (read-line in nil nil)
                      while line
                      thereis (search "冻结" line))))))

(check "eikonal.api 系统加载了 surface.lisp"
       (let ((path (merge-pathnames "code/api/eikonal.api.asd" *checkout-root*)))
         (with-open-file (in path :external-format :utf-8)
           (loop for line = (read-line in nil nil)
                 while line
                 thereis (search "\"surface\"" line)))))

(unless (report-audit :label "API 分层检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ API-SURFACE-OK~%")
(finish-output)
