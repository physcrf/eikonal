;;; 调试工具：FIRST-TOP-LEVEL-WAD 从增量分析器缓存取第一个顶层 wad，
;;; PRINT-WAD-TREE 把 wad 树打印到流上。
(cl:in-package #:eikonal.syntax.common.lisp)

;;; Return the first top-level wad, or NIL if there is no top-level
;;; wad.
(defun first-top-level-wad (cache)
  (if (null (ip::prefix cache))
      (if (null (ip::suffix cache))
          nil
          (first (ip::suffix cache)))
      (first (last (ip::prefix cache)))))

(defun print-wad-tree (root stream)
  (eikonal.utilities.print-tree:print-tree
   stream root
   (eikonal.utilities.print-tree:make-node-printer
    (lambda (stream depth node)
      (declare (ignore depth))
      (princ node stream))
    nil
    #'ip:children)))
