;;; 字号命令自检：配置入口、C-+/-/0 的绝对化、保存块的去重。
;;; 手动审计，不进 make check。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(check "set-initial-font-size 22"
       (eql 22 (eikonal.editor.base:set-initial-font-size 22)))
(check "*font-size* 同步"
       (eql 22 eikonal.editor.base::*font-size*))
(check "默认 text style 同步"
       (eql 22 (eikonal.clim:text-style-size
                eikonal.editor.base::*default-text-style*)))
(check ":larger 折成 23"
       (progn (eikonal.editor.base::com-set-font-size :larger :window nil)
              (eql 23 eikonal.editor.base::*font-size*)))
(check ":normal 回到 22"
       (progn (eikonal.editor.base::com-set-font-size :normal :window nil)
              (eql 22 eikonal.editor.base::*font-size*)))

(let ((path (merge-pathnames "font-size-audit-config.lisp"
                             (uiop:temporary-directory)))
      (needle "(eikonal.editor.base:set-initial-font-size 22)"))
  (ignore-errors (delete-file path))
  (with-open-file (out path :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create)
    (write-line ";; user" out))
  (sb-posix:chmod path #o600)
  (eikonal.editor.base::save-font-size-to-file path 22)
  (check "保留 config 权限"
         (eql #o600 (logand #o7777
                            (sb-posix:stat-mode (sb-posix:stat path)))))
  (let ((text (uiop:read-file-string path)))
    (check "保存块写入"
           (and (search needle text)
                (search ";; user" text)
                (let ((marker (search ";;; eikonal: saved font size" text)))
                  (and marker
                       (null (search ";;; eikonal: saved font size" text
                                     :start2 (1+ marker))))))))
  (delete-file path))

;; config.lisp 路径：load-init-file 真的调用 set-initial-font-size。
(let ((path (merge-pathnames "font-size-audit-init.lisp"
                             (uiop:temporary-directory))))
  (with-open-file (out path :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create)
    (write-line "(eikonal.editor.base:set-initial-font-size 21)" out))
  (eikonal.editor.base:load-init-file :pathname path)
  (check "config 里的 set-initial-font-size"
         (eql 21 eikonal.editor.base::*font-size*))
  (delete-file path))

;; 新建 config（原来不存在）默认 0600，以后放 API key 不会裸奔。
(let ((path (merge-pathnames "font-size-audit-new.lisp"
                             (uiop:temporary-directory))))
  (ignore-errors (delete-file path))
  (eikonal.editor.base::save-font-size-to-file path 22)
  (check "新建 config 权限 0600"
         (eql #o600 (logand #o7777
                            (sb-posix:stat-mode (sb-posix:stat path)))))
  (delete-file path))

(let ((result (report-audit :label "字号命令")))
  (unless result (uiop:quit 1)))
(format t "~&@@@ FONT-SIZE-OK~%")
