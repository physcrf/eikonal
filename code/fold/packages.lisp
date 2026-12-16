;;; eikonal.fold 的公共面：一个状态对象 + 相邻分组函数。两者都只依赖 CL。
;;; 不导出内部哈希表，调用方只通过 FOLD-EXPANDED-P / 全展全收 / 分组使用它。
(defpackage #:eikonal.fold
  (:use #:common-lisp)
  (:export
   ;; 状态
   #:fold-state
   #:fold-state-p
   #:make-fold-state
   #:fold-state-version
   #:fold-state-clear
   #:fold-expanded-p
   #:toggle-fold
   #:fold-expand-all
   #:fold-collapse-all
   #:fold-toggle-all
   #:fold-expanded-keys
   ;; 相邻项分组
   #:fold-group-adjacent))
