;;; 定义来源（SOURCE）：一个模式、扩展或钩子是从哪个文件、哪一行定义的。
;;;
;;; 这不是调试器的那套位置信息，而是给「注册表」用的：同名定义撞车时能说清是谁撞了谁，
;;; `M-x describe-*` 能说出这个模式来自哪个系统，卸载/诊断时也有个抓手。Lem 的
;;; `command-source-location`、Emacs 的 `load-history` 都是同一件事的不同做法。
;;;
;;; 实现只有一个函数：在定义宏展开出来的代码里放 `(SB-C:SOURCE-LOCATION)`，它在
;;; SBCL 下给出**那个顶层形式**的位置（不是这个函数的定义位置）。别的实现返回 NIL，
;;; 注册表照常工作，只是没有来源可报。
(cl:in-package #:eikonal.mode)

(defmacro definition-source ()
  "展开成**调用点**的定义来源对象（SBCL 的 SB-C:SOURCE-LOCATION）。

写成宏而不是函数，因为 `SB-C:SOURCE-LOCATION` 读的是“当前这个顶层形式”的位置；
包在函数里就只会拿到那个函数自己的定义位置。"
  `(sb-c:source-location))

(defun source-location-string (source)
  "把 SOURCE（`SB-C:SOURCE-LOCATION` 的对象或 NIL）写成可读的文件名，拿不到给 NIL。"
  (declare (ignorable source))
  (and source
       ; swallow-ok: source-location-string 是可选的来源元数据回落
       (ignore-errors
         (sb-c:definition-source-location-namestring source))))

(defun source-location-p (value)
  "VALUE 看起来是不是一个定义来源（给审计用；实现无关地只问「非空吗」）。"
  (not (null value)))
