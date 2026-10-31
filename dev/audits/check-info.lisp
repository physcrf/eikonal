;;; 审计：最小 Info 阅读器（A2）。
;;;
;;;   sbcl --non-interactive --load check-info.lisp
;;;
;;; 用临时目录里的假 .info 文件验「找得到、读得了、列得出、跳得了」；不碰系统 Info。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter +sep+ (string (code-char 26))
  "Info 的节点分隔符（^_，这里用 code-char 26 避免读法依赖）。")

(defun make-fixture (directory name body)
  (let ((path (merge-pathnames (format nil "~a.info" name) directory)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create :external-format :utf-8)
      (write-string body out))
    path))

(defun alpha-body ()
  (format nil
          (concatenate 'string
                       "File: alpha.info, Node: Top~%"
                       "Alpha body.~%"
                       "* Menu:~%"
                       "* Second: second node.~%"
                       "~aFile: alpha.info, Node: Second~%"
                       "Second body.~%")
          +sep+))

(let* ((directory (uiop:ensure-directory-pathname
                   (format nil "/tmp/eikonal-info-audit-~a/" (get-universal-time))))
       (eikonal.editor.base::*info-directory-list* (list directory)))
  (ensure-directories-exist (merge-pathnames "x" directory))
  (unwind-protect
       (progn
         (make-fixture directory "alpha" (alpha-body))
         (make-fixture directory "beta"
                       (format nil "File: beta.info, Node: Top~%Beta body.~%"))
         (let ((files (eikonal.editor.base::info-manual-files)))
           (check "扫到两本手册" (= 2 (length files))
                  (format nil "~s" (mapcar #'car files)))
           (check "按名字排序" (equal (mapcar #'car files) '("alpha" "beta")))
           (let ((text (eikonal.editor.base::info-listing-text files)))
             (check "目录文本列出名字"
                    (and (search "alpha" text) (search "beta" text)))))
         (let* ((path (cdr (assoc "alpha" (eikonal.editor.base::info-manual-files)
                                  :test #'string=)))
                (nodes (eikonal.editor.base::info-file-nodes path)))
           (check "解析出两个节点" (equal (mapcar #'car nodes) '("Top" "Second"))
                  (format nil "~s" (mapcar #'car nodes)))
           (check "第一个节点有正文"
                  (search "Alpha body." (cdr (first nodes))))
           (check "节点文档含菜单"
                  (search "* Second:" (eikonal.editor.base::info-node-text
                                       "alpha" "Top" nodes))))
         (check "菜单行解析成节点跳转"
                (equal '(:node "Second")
                       (eikonal.editor.base::info-line-target
                        "* Second: second node." :mode :node)))
         (check "目录行解析成打开手册"
                (equal '(:manual "alpha")
                       (eikonal.editor.base::info-line-target
                        "  alpha" :mode :listing)))
         (check "普通正文行不跳"
                (null (eikonal.editor.base::info-line-target
                       "Alpha body." :mode :node)))
         (check "com-info 已定义（C-h i 的命令）"
                (fboundp 'eikonal.editor.base::com-info))
         (check "节点顺序：下一个/上一个（回绕）"
                (let ((nodes '(("Top" . "") ("Second" . "") ("Third" . ""))))
                  (and (equal "Second"
                              (car (eikonal.editor.base::info-step-node
                                    nodes "Top" :next)))
                       (equal "Third"
                              (car (eikonal.editor.base::info-step-node
                                    nodes "Top" :previous)))
                       (equal "Top"
                              (car (eikonal.editor.base::info-step-node
                                    nodes "Third" :next))))))
         (check "搜索命中节点与行"
                (let ((nodes '(("Top" . "Alpha body.")
                               ("Second" . "Second body\nhit here."))))
                  (let ((hits (eikonal.editor.base::info-search nodes "hit")))
                    (and (= 1 (length hits))
                         (equal "Second" (car (first hits)))
                         (search "hit here" (cdr (first hits)))))))
         (check "搜索页的一行解析回节点"
                (equal '(:node "Second")
                       (eikonal.editor.base::info-line-target
                        "  Second — hit here." :mode :search)))
         (check "后退栈记 (手册 . 节点)、可弹出"
                (progn
                  (setf eikonal.editor.base::*info-state*
                        (list :mode :node :manual "alpha" :node "Second")
                        eikonal.editor.base::*info-history* nil)
                  (eikonal.editor.base::info-push-history)
                  (let ((entry (pop eikonal.editor.base::*info-history*)))
                    (and (equal "alpha" (getf entry :manual))
                         (equal "Second" (getf entry :node))))))
         ;; 系统上的 Info 多半是 .gz：也要能列出来、读得动。
         (let ((plain (merge-pathnames "gamma.info" directory)))
           (with-open-file (out plain :direction :output :if-exists :supersede
                                     :if-does-not-exist :create
                                     :external-format :utf-8)
             (write-string (format nil "File: gamma.info, Node: Top~%Gamma body.~%")
                           out))
           (uiop:run-program (list "gzip" "-f" (namestring plain))
                             :output nil :error-output nil)
           (let* ((files (eikonal.editor.base::info-manual-files))
                  (entry (assoc "gamma" files :test #'string=)))
             (check "列出 .info.gz 手册（名字去后缀）" (not (null entry))
                    (format nil "~s" (mapcar #'car files)))
             (when entry
               (check "压缩文件读得出正文"
                      (search "Gamma body."
                              (cdr (assoc "Top" (eikonal.editor.base::info-file-nodes
                                                  (cdr entry))
                                          :test #'string-equal))))))))
    (ignore-errors (uiop:delete-directory-tree directory :validate t))))

;;; 索引段与 q 退出（A2 收尾）
(let ((files (ignore-errors (eikonal.editor.base::info-manual-files))))
  (when files
    (let ((listing (eikonal.editor.base::info-listing-text files))
          (index (eikonal.editor.base::info-index-lines files)))
      (check "目录文本包含索引段" (and (search "* 索引" listing) t))
      (check "索引段有行" (plusp (length index)))
      (when index
        (let* ((line (format nil "  ~a — ~a" (car (first index)) (cdr (first index))))
               (target (eikonal.editor.base::info-line-target line :mode :listing)))
          (check "索引行解析成 (:INDEX 手册 节点)"
                 (equal (list (first target) (second target) (third target))
                        (list :index (car (first index)) (cdr (first index)))))))
      (check "索引段按每本手册上限截断"
             (<= (length index)
                 (* (length files)
                    eikonal.editor.base::*info-index-max-nodes-per-manual*))))))

(check "Info 有 q 退出命令"
       (and (fboundp 'eikonal.editor.base::com-info-quit) t))

(unless (report-audit :label "Info 阅读器检查") (uiop:quit 1))
(format t "~&@@@ INFO-OK~%")
(finish-output)
