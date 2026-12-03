;;;; Markdown 包测试的 check/report：只有一份，来自 core 的 dev/checks/support.lisp。
;;;; 包仓测试本来就要同级 eikonal checkout，不再本地复制计数器和格式化。
(load (merge-pathnames "../../eikonal/dev/checks/support.lisp" *load-truename*))
