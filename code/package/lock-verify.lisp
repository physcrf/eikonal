;;; 锁与已安装包的比较、报告与启动检查。
;;; 数据与读写见 LOCK.LISP。
(cl:in-package #:eikonal.package)

;;; ---------------------------------------------------------------------------
;;; 比较
;;; ---------------------------------------------------------------------------

(defun %requirement-key (requirement)
  (list (package-requirement-name requirement)
        (normalize-version-requirement
         (package-requirement-version requirement))))

(defun %canonical-requirements (requirements)
  "依赖按名字/约束排序后比较；清单里书写顺序不同不算漂移。"
  (sort (mapcar #'%requirement-key requirements)
        (lambda (left right)
          (cond ((string-lessp (first left) (first right)) t)
                ((string-lessp (first right) (first left)) nil)
                (t (string-lessp (or (second left) "")
                                 (or (second right) "")))))))

(defun %requirements-display (requirements)
  (if (null requirements)
      "-"
      (format nil "~{~a~^, ~}"
              (mapcar (lambda (requirement)
                        (let ((version
                                (normalize-version-requirement
                                 (package-requirement-version requirement))))
                          (if version
                              (format nil "~a ~a"
                                      (package-requirement-name requirement)
                                      version)
                              (package-requirement-name requirement))))
                      requirements))))

(defun %lock-issue (kind name detail)
  (%make-package-lock-issue :kind kind :name name :detail detail))

(defun %lock-issues (entries installed-descriptors)
  "比较锁记录与已安装描述符；返回按包名排序的问题列表。"
  (let ((installed (make-hash-table :test #'equalp))
        (locked (make-hash-table :test #'equalp))
        (issues '()))
    (dolist (descriptor installed-descriptors)
      (setf (gethash (package-desc-name descriptor) installed) descriptor))
    (dolist (entry entries)
      (let* ((name (package-lock-entry-name entry))
             (version (package-lock-entry-version entry))
             (descriptor (gethash name installed)))
        (setf (gethash name locked) entry)
        (cond
          ((null descriptor)
           (push (%lock-issue :missing-package name
                              (format nil "锁记录 ~a，安装目录里没有" version))
                 issues))
          (t
           (unless (string= version (package-desc-version descriptor))
             (push (%lock-issue
                    :version-mismatch name
                    (format nil "锁 ~a，已安装 ~a"
                            version (package-desc-version descriptor)))
                   issues))
           (unless (equal (%canonical-requirements
                           (package-lock-entry-requires entry))
                          (%canonical-requirements
                           (package-desc-requires descriptor)))
             (push (%lock-issue
                    :requires-mismatch name
                    (format nil "锁 (~a)，已安装 (~a)"
                            (%requirements-display
                             (package-lock-entry-requires entry))
                            (%requirements-display
                             (package-desc-requires descriptor))))
                   issues))
           (unless (equal (package-lock-entry-systems entry)
                          (package-desc-systems descriptor))
             (push (%lock-issue
                    :systems-mismatch name
                    (format nil "锁 (~{~a~^, ~})，已安装 (~{~a~^, ~})"
                            (package-lock-entry-systems entry)
                            (package-desc-systems descriptor)))
                   issues))
           (let ((runtime (find-runtime-package name)))
             (when (or (and runtime
                            (not (package-desc-enabled-p runtime)))
                       (runtime-package-state-disabled-p name))
               (push (%lock-issue
                      :disabled-package name
                      "锁里的包当前被禁用，启动自动加载会跳过它")
                     issues)))))))
    (dolist (descriptor installed-descriptors)
      (let ((name (package-desc-name descriptor)))
        (unless (gethash name locked)
          (push (%lock-issue
                 :missing-lock-entry name
                 (format nil "已安装 ~a，锁里没有记录"
                         (package-desc-version descriptor)))
                issues))))
    (sort (nreverse issues)
          (lambda (left right)
            (cond ((string-lessp (package-lock-issue-name left)
                                 (package-lock-issue-name right))
                   t)
                  ((string-lessp (package-lock-issue-name right)
                                 (package-lock-issue-name left))
                   nil)
                  (t (string-lessp
                      (symbol-name (package-lock-issue-kind left))
                      (symbol-name (package-lock-issue-kind right)))))))))

(defun package-verify-lock (&key (file (package-lock-file)))
  "核对锁文件与已安装表，返回 PACKAGE-LOCK-REPORT。

缺文件是 :MISSING（不是错误）；读不动是 :INVALID；有差异是 :STALE。函数本身
不报警、不阻断启动，怎么报告留给调用方。"
  (package-initialize)
  (let ((path (probe-file file)))
    (if (null path)
        (%make-package-lock-report :status :missing :file file)
        (handler-case
            (let* ((lock (package-read-lock file))
                   (entries (package-lock-entries lock))
                   (installed (package-installed-packages))
                   (issues (%lock-issues entries installed)))
              (%make-package-lock-report
               :status (if issues :stale :ok)
               :file file
               :generated (package-lock-generated lock)
               :issues issues
               :entries entries))
          (package-lock-error (condition)
            (%make-package-lock-report
             :status :invalid
             :file file
             :issues (list (%lock-issue
                            :invalid-lock
                            (file-namestring file)
                            (princ-to-string condition)))))
          (error (condition)
            (%make-package-lock-report
             :status :invalid
             :file file
             :issues (list (%lock-issue
                            :invalid-lock
                            (file-namestring file)
                            (princ-to-string condition)))))))))

;;; ---------------------------------------------------------------------------
;;; 报告
;;; ---------------------------------------------------------------------------

(defun package-lock-status-string (status)
  (case status
    (:ok "ok")
    (:missing "missing")
    (:stale "stale")
    (:invalid "invalid")
    (t (string-downcase (string status)))))

(defun %lock-issue-kind-label (kind)
  (case kind
    (:missing-package "缺包")
    (:missing-lock-entry "锁里缺记录")
    (:version-mismatch "版本不一致")
    (:requires-mismatch "依赖不一致")
    (:systems-mismatch "系统不一致")
    (:disabled-package "禁用包")
    (:invalid-lock "锁文件不可读")
    (t (string-downcase (string kind)))))

(defun %lock-issue-line (issue)
  (let ((detail (package-lock-issue-detail issue)))
    (if detail
        (format nil "~a：~a（~a）"
                (%lock-issue-kind-label (package-lock-issue-kind issue))
                (package-lock-issue-name issue)
                detail)
        (format nil "~a：~a"
                (%lock-issue-kind-label (package-lock-issue-kind issue))
                (package-lock-issue-name issue)))))

(defun package-lock-summary-line (report)
  "一行摘要，给 M-x 与启动报告用。"
  (let ((status (package-lock-report-status report)))
    (case status
      (:missing "包锁：未生成锁文件")
      (:ok (format nil "包锁：ok（~d 个包）"
                   (length (package-lock-report-entries report))))
      (:invalid "包锁：invalid（锁文件读不动）")
      (:stale (format nil "包锁：stale（~d 项不一致）"
                      (length (package-lock-report-issues report))))
      (t (format nil "包锁：~a" (package-lock-status-string status))))))

(defun package-lock-verification-lines (&optional (report (package-verify-lock)))
  "把 REPORT 写成给人看的多行文本；M-x package-verify-lock 用。"
  (let ((status (package-lock-report-status report))
        (file (package-lock-report-file report))
        (generated (package-lock-report-generated report))
        (issues (package-lock-report-issues report)))
    (append
     (list (format nil "包锁：~a" (package-lock-status-string status))
           (format nil "文件：~a" (namestring file)))
     (when generated
       (list (format nil "生成时间：~a" generated)))
     (case status
       (:missing
        (list "未生成锁文件；安装/升级/删除包后会自动生成，或运行 M-x package-write-lock。"))
       (:ok
        (list (format nil "已安装包 ~d 个，全部与锁一致。"
                      (length (package-lock-report-entries report)))))
       (t
        (append
         (list (format nil "不一致 ~d 项：" (length issues)))
         (mapcar (lambda (issue)
                   (format nil "  - ~a" (%lock-issue-line issue)))
                 issues)))))))

;;; ---------------------------------------------------------------------------
;;; 启动检查
;;; ---------------------------------------------------------------------------

(defun package-check-lock (&key (stream *standard-output*))
  "启动时核对锁文件并写显式报告；返回 PACKAGE-LOCK-REPORT。

缺锁只提示「未生成」；缺包/禁用/版本/依赖不一致都明确列出，但绝不阻断启动。
RUN.LISP 会 muffle warning，所以这里直接写 STREAM，而不是只发 WARNING 条件。"
  (let ((report (package-verify-lock)))
    (case (package-lock-report-status report)
      (:missing
       (format stream "~&=== PACKAGE-LOCK status=missing file=~a（未生成锁文件） ===~%"
               (namestring (package-lock-report-file report))))
      (:ok
       (format stream "~&=== PACKAGE-LOCK status=ok packages=~d ===~%"
               (length (package-lock-report-entries report))))
      (t
       (format stream "~&=== PACKAGE-LOCK status=~a issues=~d（启动继续） ===~%"
               (package-lock-status-string
                (package-lock-report-status report))
               (length (package-lock-report-issues report)))
       (dolist (issue (package-lock-report-issues report))
         (format stream "~&WARNING: ~a~%" (%lock-issue-line issue)))))
    report))
