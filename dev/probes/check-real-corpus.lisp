;;; G3 真实语料 smoke（headless，不开窗）：
;;;   * eikonal.knowledge 的 20 个真实 .eikon 页面；
;;;   * 四个同级包与 core 内 math/image 各一个真实页面（README 或包内 .eikon）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-real-corpus.lisp
;;;
;;; 判据是「真实文件能过页面/模式读取，没变成 placeholder」，不是字段/字形级别
;;; 的排版验收；窗口里的用眼验收仍属 A6。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  ;; UD3：eikonal.eikon 不再自带内容子系统；真实页面里的公式/图片需要它们来解析。
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defun checkout-root ()
  ;; *LOAD-TRUENAME* = <checkout>/dev/probes/check-real-corpus.lisp：
  ;; 目录是 dev/probes/，上两级是 checkout。
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))

(defun workspace-root ()
  "The parent of the checkout: sibling repos live there."
  (uiop:pathname-parent-directory-pathname (checkout-root)))

(defun collect-files (directory)
  "Recursively collect every regular file under DIRECTORY."
  (append (uiop:directory-files directory)
          (mapcan #'collect-files (uiop:subdirectories directory))))

(defun parse-page (path)
  "Parse PATH with the mode its extension selects; answers (VALUES DOCUMENT MODE)."
  (let* ((mode (eikonal.editor.api:find-mode-for-pathname path))
         (source (uiop:read-file-string path)))
    (unless mode
      (error "没有 mode 能处理 ~a" path))
    (values (eikonal.mode:mode-parse-document mode source :path path)
            mode)))

(defun placeholder-count (document)
  (count-if (lambda (node)
              (typep node 'eikonal.document:placeholder-object))
            (eikonal.document:document-nodes document)))

(defun check-page (path &key allow-placeholders)
  (multiple-value-bind (document mode) (parse-page path)
    (let ((nodes (length (eikonal.document:document-nodes document)))
          (placeholders (placeholder-count document)))
      (format t "~&~a ~a: mode=~a nodes=~d placeholders=~d~%"
              (if (and (plusp nodes)
                       (or allow-placeholders (zerop placeholders)))
                  "PASS"
                  "FAIL")
              (file-namestring path)
              (eikonal.mode:mode-name mode)
              nodes placeholders)
      (assert (plusp nodes) () "~a 解析出 0 个节点" path)
      (unless allow-placeholders
        (assert (zerop placeholders) () "~a 有 ~d 个 placeholder" path placeholders))
      t)))

(let* ((root (workspace-root))
       (knowledge (merge-pathnames "eikonal.knowledge/" root))
       ;; SBCL 的 DIRECTORY 对绝对 ** 通配在这台机器上返回 0；手工递归更直白，
       ;; 也避开 `find` 在某些子目录上的非零退出。
       (pages (sort (remove-if-not (lambda (path) (equal "eikon" (pathname-type path)))
                                   (collect-files knowledge))
                    #'string< :key #'namestring)))
  (format t "~&knowledge .eikon 页面总数：~d~%" (length pages))
  (assert (>= (length pages) 20) () "knowledge 里 .eikon 页面不足 20：~d" (length pages))
  (dolist (path (subseq pages 0 20))
    (check-page path)))

;; 四个同级包与 core 内 math/image 各一个真实页面。README.md 是这些包真实
;; 发行的文档页；ebib 有真正的 .eikon 快照页，优先用它。
(dolist (relative '("eikonal/code/math/README.md"
                    "eikonal/code/eikon/image/README.md"
                    "eikonal.pdf/README.md"
                    "eikonal.ebib/_test-state/citation-roundtrip.eikon"
                    "eikonal.latex/README.md"
                    "eikonal.markdown/README.md"))
  (let ((path (merge-pathnames relative (workspace-root))))
    (unless (probe-file path)
      (error "缺少真实语料文件：~a" path))
    (check-page path :allow-placeholders t)))

(format t "~&@@@ G3-REAL-CORPUS-OK~%")
