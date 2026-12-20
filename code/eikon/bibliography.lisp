;;; 书级文献作用域（BK1 P4 第一片）：页头 `eikonal-bibliography` 指向的
;;; .bib/.ebib 载入 ebib 当前会话，供 CB1 的引用显示/汇总使用。NL1.6 起
;;; ebib:load-file 也接受原生 .ebib，页头两种格式都可以。
;;;
;;; 仍是会话级（ebib 的 *DEFAULT-DATABASE*），不是每缓冲/每书独立；并发打开两本
;;; 不同 .bib 的书会以后载入的为准。独立作用域留到后续。
(cl:in-package #:eikonal.eikon)

(defun eikon-document-bibliography-field (document)
  (eikon-document-field document "eikonal-bibliography"))

(defun eikon-resolve-bibliography-path (document field)
  "相对页路径解析 .bib；无页路径时相对 cwd。"
  (let ((path (uiop:parse-native-namestring field))
        ; swallow-ok: bibliography 相对路径的当前页路径探测回落
        (document-path (ignore-errors (eikonal.document:document-pathname document))))
    (if document-path
        (merge-pathnames path (uiop:pathname-directory-pathname document-path))
        (merge-pathnames path *default-pathname-defaults*))))

(defun eikon-assign-citation-database (document database)
  "把 DOCUMENT（含 include）里的 citation 对象的数据库设成 DATABASE。"
  (let* ((package (find-package "EIKONAL.EBIB.PAGE"))
         (setter (and package (find-symbol "CITATION-SET-DATABASE" package))))
    (when (and setter (fboundp setter))
      (labels ((walk (nodes)
                 (dolist (node nodes)
                   (case (eikonal.document:node-kind node)
                     (:inline-object
                      (let ((object (eikonal.document:node-object node)))
                        ; swallow-ok: citation object-kind 探测是可选协议路径；非 citation 对象跳过
                        (when (eq (ignore-errors
                                   (eikonal.document:document-object-kind object))
                                  :citation)
                          (funcall setter object database))))
                     (:block
                      (walk (coerce (eikonal.document:node-children node)
                                    'list)))))))
        (walk (coerce (eikonal.document:document-nodes document) 'list))))))

(defun eikon-load-document-bibliography (document)
  "按页头 `eikonal-bibliography` 建一个书级 database（不改 ebib 全局默认库）。

没有字段给 NIL；字段在但 ebib 未加载/文件坏时给可读错误（显式命令这样报）。
"
  (let ((field (eikon-document-bibliography-field document)))
    (when field
      (let ((package (find-package "EBIB")))
        (unless package
          (error "ebib 没有加载，无法读取 bibliography：~a" field))
        (let ((make (find-symbol "MAKE-BIB-DATABASE" package))
              (load (find-symbol "LOAD-FILE" package)))
          (unless (and make (fboundp make) load (fboundp load))
            (error "ebib 缺少 MAKE-BIB-DATABASE/LOAD-FILE。"))
          (let* ((path (eikon-resolve-bibliography-path document field))
                 (database (funcall make)))
            (funcall load database (namestring path))
            (setf (eikon-document-bibliography-database document) database)
            (eikon-assign-citation-database document database)
            (eikon-install-citation-database-provider)
            ;; The index cache key includes the database, but a caller that
            ;; swaps the database in place may reuse the old key; drop it here
            ;; so the next lookup cannot serve :no-database results.
            (cross-reference-index-clear-cache document)
            database))))))

(defun eikon-current-bibliography-database ()
  "当前 eikon 文档的书级 database；给 ebib 的 *CITATION-DATABASE-PROVIDER* 用。"
  ; swallow-ok: 当前 bibliography database 的 session 探测回落
  (let* ((session (ignore-errors (api:current-document-session)))
         (document (and session (api:session-document session))))
    (and (typep document 'eikon-document)
         (eikon-document-bibliography-database document))))

(defun eikon-install-citation-database-provider ()
  "装好 provider；ebib 页面插件晚于 eikonal 加载时，开书时会再调用一次。"
  (let* ((package (find-package "EIKONAL.EBIB.PAGE"))
         (provider (and package (find-symbol "*CITATION-DATABASE-PROVIDER*" package))))
    (when provider
      (setf (symbol-value provider) #'eikon-current-bibliography-database))))

(eikon-install-citation-database-provider)

(api:define-user-command (eikon-load-bibliography
                          :name "Load bibliography"
                          :command-table api:global-table) ()
  "按页头 `eikonal-bibliography` 载入 .bib 并刷新引用显示。"
  (handler-case
      (let* ((document (eikon-document))
             (database (eikon-load-document-bibliography document)))
        (if database
            (progn
              (cross-reference-index-clear-cache document)
              (when (fboundp 'relink-cross-references)
                (relink-cross-references document))
              (eikon-update-generated-blocks document)
              (api:refresh-current-pane clim:*application-frame*)
              (mini:display-message "bibliography 已载入：~a"
                                    (eikon-document-bibliography-field document)))
            (mini:display-message "当前页没有 eikonal-bibliography 字段。")))
    (error (condition)
      (mini:display-message "载入 bibliography 失败：~a" condition))))
