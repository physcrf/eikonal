;;; eikonal.util 的最小向量探针：FNV-1a / ATX / slug 的行为固定在这里。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-util.lisp
;;;
;;; 不是门禁；只回答「共享实现还是不是那个算法」。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "../checks/support.lisp" *load-truename*))
(asdf:load-system "eikonal.conditions")

(check "FNV-1a 32 空串是 offset basis"
       (= #x811c9dc5 (eikonal.util:fnv1a-32 "")))
(check "FNV-1a 32 hello = 4f9f2cab"
       (= #x4f9f2cab (eikonal.util:fnv1a-32 "hello")))
(check "FNV-1a 64 hello = a430d84680aabd0b"
       (= #xa430d84680aabd0b (eikonal.util:fnv1a-64 "hello")))
(check "FNV-1a 64 octets 与 string 对 ASCII 一致"
       (= (eikonal.util:fnv1a-64 "hello")
          (eikonal.util:fnv1a-64-octets
           (sb-ext:string-to-octets "hello" :external-format :utf-8))))
(check "ATX 两级标题"
       (multiple-value-bind (level title)
           (eikonal.util:markdown-atx-heading "## two")
         (and (= 2 level) (string= "two" title))))
(check "ATX 七个 # 不是标题"
       (null (eikonal.util:markdown-atx-heading "####### seven")))
(check "slug anchor 保留 CJK 标点"
       (string= "第一章，绪论"
                (eikonal.util:slugify "第一章，绪论" :profile :anchor)))
(check "slug page 把 CJK 标点折成连字符"
       (string= "第一章-绪论"
                (eikonal.util:slugify "第一章，绪论" :profile :page)))
(check "slug 空结果用调用者的默认值"
       (string= "section"
                (eikonal.util:slugify "!!!" :profile :page :empty "section")))

(report-audit :label "eikonal.util")
