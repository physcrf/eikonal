;;; gen-project-index.lisp --- write or check the two generated tree pages.
;;;
;;; Both pages are projections of EIKONAL.PROJECT (the same code the live
;;; queries use), never a regex parse of .asd files:
;;;
;;;   documentation/project-index.sexp   the committed snapshot for readers
;;;                                      without a Lisp image
;;;   documentation/systems.md           the per-system build map, with layer
;;;                                      names coming from +PROJECT-LAYERS+
;;;
;;;   make index                  -> --write     (both)
;;;   make systems                -> --systems   (systems.md only)
;;;   make docs / make release-check -> --check   (both)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(cl:in-package #:cl-user)

(asdf:load-system "eikonal.project")

(defparameter +root+
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))

(defparameter +index-path+ "documentation/project-index.sexp")
(defparameter +systems-path+ "documentation/systems.md")

(defun systems-md-content ()
  "documentation/systems.md rendered from the EIKONAL.PROJECT index."
  (let* ((rows (getf (eikonal.project:project-systems :limit 1000) :systems))
         (own (make-hash-table :test #'equal))
         (order (eikonal.project:project-layer-names)))
    (dolist (row rows) (setf (gethash (getf row :name) own) t))
    (let ((sorted (stable-sort (copy-list rows)
                               (lambda (left right)
                                 (let ((a (position (getf left :layer) order
                                                    :test #'equal))
                                       (b (position (getf right :layer) order
                                                    :test #'equal)))
                                   (if (eql a b)
                                       (string< (getf left :name)
                                                (getf right :name))
                                       (< (or a 999) (or b 999))))))))
      (with-output-to-string (out)
        (format out "# 系统图（自动生成）~%~%")
        (format out "> 由 `make systems` 从 `eikonal.project` 的 ASDF 投影生成，**不要手改**。~%")
        (format out "> `make docs` 会跑 `--check`：新加/删系统或改依赖后不同步，这一页会红。~%")
        (format out "> 概念分层见 [architecture.md](architecture.md) §2；这里是逐系统的构建事实。~%~%")
        (format out "| 层 | 系统 | 目录 | 直接依赖（本仓） |~%")
        (format out "| :--- | :--- | :--- | :--- |~%")
        (dolist (row sorted)
          (let* ((name (getf row :name))
                 (deps (sort (remove-if-not (lambda (dep) (gethash dep own))
                                            (copy-list (getf row :deps)))
                             #'string<))
                 (dep-text (if deps
                               (format nil "~{~a~^, ~}"
                                       (mapcar (lambda (dep)
                                                 (format nil "`~a`" dep))
                                               deps))
                               "—")))
            (format out "| ~a | `~a` | `~a` | ~a |~%"
                    (getf row :layer) name (getf row :directory) dep-text)))
        (format out "~%## 不在这张表里的~%~%")
        (format out "- **渲染层**：`eikonal.clim` / `eikonal.sdl2` 在隔壁 `../eikonal.clim/`，本仓只依赖。~%")
        (format out "- **聊天后端**：`eikonal.harness` 在隔壁 `../eikonal.harness/`，`eikonal.chat.harness` 是同进程桥。~%")
        (format out "- **六个可安装包**：`eikonal.markdown` / `math` / `eikon` / `pdf` / `ebib` / `latex`（`eikonal.image` 自 MG1 起随 `eikon` 分发），见 ")
        (format out "[package-index.md](package-index.md)。~%")
        (format out "- **收编部件**：`esclados/`、`text-editing/`、`utilities/print-items/` 各有自己的 `.asd`，按 vendored 依赖处理。~%")
        (format out "- **测试系统**：`eikonal.test`、`eikonal.checks`、`eikonal.*/tests` 只服务 `make test`，不参与运行时分层。~%~%")
        (format out "## 怎么改~%~%")
        (format out "1. 改 `.asd` 的 `:depends-on`（不要靠传递依赖；`packages.lisp` 里 `:import-from` 的每个系统都要写全）。~%")
        (format out "2. `make systems` 重生成这一页。~%")
        (format out "3. 移动目录时改 `code/project/model.lisp` 的 `+PROJECT-LAYERS+`；这一页与 `project-index.sexp` 由同一投影生成，`make docs` 会核对。~%")
        (format out "4. `make docs` 确认没有漂移；`make test` 确认加载顺序仍然成立。~%")))))

(defun index-write ()
  (multiple-value-bind (target data)
      (eikonal.project:project-snapshot-write +index-path+)
    (format t "@@@ 项目索引：~d 个系统、~d 个文件 -> ~a~%"
            (length (getf data :systems))
            (length (getf data :files))
            (namestring target))))

(defun index-check ()
  (multiple-value-bind (ok changes data)
      (eikonal.project:project-snapshot-check +index-path+)
    (if ok
        (progn
          (format t "@@@ 项目索引：~d 个系统、~d 个文件，与 ~a 一致~%"
                  (length (getf data :systems))
                  (length (getf data :files))
                  +index-path+)
          t)
        (progn
          (format t "@@@ 项目索引漂移（先跑 make index）：~%~{  ~a~%~}" changes)
          nil))))

(defun systems-write ()
  (let* ((path (merge-pathnames +systems-path+ +root+))
         (rows (getf (eikonal.project:project-systems :limit 1000) :systems))
         (content (systems-md-content)))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :if-does-not-exist :create)
      (write-string content stream))
    (format t "@@@ 系统图：写入 ~a（~d 个系统）~%"
            +systems-path+ (length rows))))

(defun systems-check ()
  (let ((path (merge-pathnames +systems-path+ +root+)))
    (if (not (probe-file path))
        (progn
          (format t "@@@ 失败 ~a 不存在；先 make systems~%" +systems-path+)
          nil)
        (let ((current (uiop:read-file-string path))
              (expected (systems-md-content)))
          (if (string= current expected)
              (progn
                (format t "@@@ 系统图：~d 个系统，与 eikonal.project 一致~%"
                        (length (getf (eikonal.project:project-systems :limit 1000)
                                      :systems)))
                t)
              (progn
                (format t "@@@ 失败 ~a 与 eikonal.project 不一致；跑 make systems~%"
                        +systems-path+)
                nil))))))

(let* ((arguments (uiop:command-line-arguments))
       (write-p (member "--write" arguments :test #'string=))
       (systems-p (member "--systems" arguments :test #'string=))
       (check-p (not (or write-p systems-p))))
  (cond
    (write-p
     (index-write)
     (systems-write))
    (systems-p
     (systems-write))
    (check-p
     (let ((index-ok (index-check))
           (systems-ok (systems-check)))
       (unless (and index-ok systems-ok)
         (uiop:quit 1))))))
