;;; 审计：语言中立的折叠机制（code/fold/）—— **无窗、无聊天、无 CLIM**。
;;;
;;; 这一份只回答机制层的问题：
;;;
;;;   1. eikonal.fold 是核心 ASDF 系统：单独加载，不拖 eikonal.chat / eikonal.clim /
;;;      eikonal.base，也没有 eikonal-package.sexp；
;;;   2. FOLD-STATE 的默认、按 key 记、翻、全展/全收、TOGGLE-ALL 的语义；
;;;   3. FOLD-GROUP-ADJACENT 的返回形状：不可折项各一项、连续可折项并成列表、
;;;      单项不包成单元素列表、顺序不变、输入不被修改。
;;;
;;; 聊天策略（哪些消息折、摘要/图标）在 check-chat-fold；界面状态包装在
;;; check-chat-reasoning。这一份不加载那两个系统。
;;;
;;;   sbcl --non-interactive --load check-fold.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.fold" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(defun flatten-items (items)
  "把分组结果摊平；测试里只用符号/数字，所以 CONSP 就表示「折叠组」。"
  (loop for item in items
        if (consp item) append item
        else collect item))

;;; ---------------------------------------------------------------------------
;;; 1. 系统身份：核心系统，纯 CL
;;; ---------------------------------------------------------------------------

(check "eikonal.fold 能单独 quickload"
       (loaded-p "eikonal.fold"))

(check "eikonal.fold 不依赖任何 eikonal/CLIM 系统"
       (null (asdf:system-depends-on (asdf:find-system "eikonal.fold"))))

(check "eikonal.fold 没有 eikonal-package.sexp（不是运行时包）"
       (null (probe-file
              (merge-pathnames "eikonal-package.sexp"
                               (asdf:system-source-directory "eikonal.fold")))))

(check "加载 eikonal.fold 不拖入聊天、编辑器或 CLIM"
       (and (not (loaded-p "eikonal.chat"))
            (not (loaded-p "eikonal.editor"))
            (not (loaded-p "eikonal.clim"))
            (not (loaded-p "eikonal.base"))))

(check "包 EIKONAL.FOLD 存在"
       (not (null (find-package "EIKONAL.FOLD"))))

;;; ---------------------------------------------------------------------------
;;; 2. 状态：默认收起、按 key 记、翻、全展/全收
;;; ---------------------------------------------------------------------------

(let ((state (eikonal.fold:make-fold-state)))
  (check "MAKE-FOLD-STATE 造出 FOLD-STATE"
         (eikonal.fold:fold-state-p state))
  (check "新状态默认全部收着"
         (and (not (eikonal.fold:fold-expanded-p state 'a))
              (not (eikonal.fold:fold-expanded-p state 'b))))
  (check "SETF 展开一项，只影响那一项"
         (and (setf (eikonal.fold:fold-expanded-p state 'a) t)
              (eikonal.fold:fold-expanded-p state 'a)
              (not (eikonal.fold:fold-expanded-p state 'b))))
  (check "SETF NIL 收回一项"
         (and (not (setf (eikonal.fold:fold-expanded-p state 'a) nil))
              (not (eikonal.fold:fold-expanded-p state 'a))))
  (check "TOGGLE-FOLD 翻一下，再翻一下回原样"
         (and (eikonal.fold:toggle-fold state 'b)
              (eikonal.fold:fold-expanded-p state 'b)
              (not (eikonal.fold:toggle-fold state 'b))
              (not (eikonal.fold:fold-expanded-p state 'b))))
  (check "非 NIL 值按展开处理（状态里存的是规范的 T）"
         (and (progn (setf (eikonal.fold:fold-expanded-p state 'c) :yes)
                     (eq t (eikonal.fold:fold-expanded-p state 'c)))
              (eq t (gethash 'c (slot-value state 'eikonal.fold::table)))))
  (check "FOLD-EXPANDED-KEYS 只列展开的 key"
         (progn
           (setf (eikonal.fold:fold-expanded-p state 'a) t)
           (let ((keys (eikonal.fold:fold-expanded-keys state)))
             (and (member 'a keys)
                  (member 'c keys)
                  (not (member 'b keys))
                  (= 2 (length keys)))))))

(let ((one (eikonal.fold:make-fold-state))
      (two (eikonal.fold:make-fold-state)))
  (setf (eikonal.fold:fold-expanded-p one 'x) t)
  (check "不同状态对象互不影响"
         (and (eikonal.fold:fold-expanded-p one 'x)
              (not (eikonal.fold:fold-expanded-p two 'x)))))

(let ((state (eikonal.fold:make-fold-state)))
  (check "FOLD-EXPAND-ALL 展开给定 key，返回 T"
         (and (eikonal.fold:fold-expand-all state '(a b c))
              (eikonal.fold:fold-expanded-p state 'a)
              (eikonal.fold:fold-expanded-p state 'b)
              (eikonal.fold:fold-expanded-p state 'c)))
  (check "FOLD-COLLAPSE-ALL 全部收回，返回 NIL"
         (and (not (eikonal.fold:fold-collapse-all state '(a b c)))
              (not (eikonal.fold:fold-expanded-p state 'a))
              (not (eikonal.fold:fold-expanded-p state 'b))
              (not (eikonal.fold:fold-expanded-p state 'c))))
  (check "全展 / 全收也接受向量（KEYS 是任意序列）"
         (and (eikonal.fold:fold-expand-all state #(a b))
              (eikonal.fold:fold-expanded-p state 'a)
              (eikonal.fold:fold-expanded-p state 'b)
              (not (eikonal.fold:fold-collapse-all state #(a b)))
              (not (eikonal.fold:fold-expanded-p state 'a))
              (not (eikonal.fold:fold-expanded-p state 'b))))
  (check "FOLD-STATE-CLEAR 忘掉所有记录并返回状态"
         (progn
           (setf (eikonal.fold:fold-expanded-p state 'a) t)
           (eq state (eikonal.fold:fold-state-clear state))
           (null (eikonal.fold:fold-expanded-keys state)))))

(let ((state (eikonal.fold:make-fold-state)))
  (check "TOGGLE-ALL：只要还有收着的就全展开"
         (and (setf (eikonal.fold:fold-expanded-p state 'a) t)
              (eikonal.fold:fold-toggle-all state '(a b c))
              (eikonal.fold:fold-expanded-p state 'a)
              (eikonal.fold:fold-expanded-p state 'b)
              (eikonal.fold:fold-expanded-p state 'c)))
  (check "TOGGLE-ALL：全展开时再按全收起"
         (and (not (eikonal.fold:fold-toggle-all state '(a b c)))
              (not (eikonal.fold:fold-expanded-p state 'a))
              (not (eikonal.fold:fold-expanded-p state 'b))
              (not (eikonal.fold:fold-expanded-p state 'c))))
  (check "TOGGLE-ALL：空 key 列表按全收着处理，返回 NIL"
         (null (eikonal.fold:fold-toggle-all state '())))
  (check "TOGGLE-ALL：半开半合时按一下也全展开（不留半开半合）"
         (progn
           (setf (eikonal.fold:fold-expanded-p state 'a) t)
           (eikonal.fold:fold-toggle-all state '(a b c))
           (and (eikonal.fold:fold-expanded-p state 'a)
                (eikonal.fold:fold-expanded-p state 'b)
                (eikonal.fold:fold-expanded-p state 'c)))))

;;; ---------------------------------------------------------------------------
;;; 3. 相邻分组：返回形状与顺序
;;; ---------------------------------------------------------------------------

(check "空列表还是空"
       (null (eikonal.fold:fold-group-adjacent '())))

(check "没有可折项时一项一条、顺序不变"
       (equal '(a b c)
              (eikonal.fold:fold-group-adjacent
               '(a b c) :foldable-p (constantly nil))))

(check "全部可折时并成一项，组内顺序不变"
       (equal '((a b c))
              (eikonal.fold:fold-group-adjacent
               '(a b c) :foldable-p (constantly t))))

(check "混合时不可折项各一项、连续可折项并成一组"
       (equal '(a 1 b (2 3) c 4)
              (eikonal.fold:fold-group-adjacent
               '(a 1 b 2 3 c 4) :foldable-p #'numberp)))

(check "只有一个可折项时不包成单元素列表"
       (let ((items (eikonal.fold:fold-group-adjacent
                     '(a 1 b) :foldable-p #'numberp)))
         (and (equal '(a 1 b) items)
              (not (consp (second items))))))

(check "两段可折项各成一组，不跨过不可折项合并"
       (let ((items (eikonal.fold:fold-group-adjacent
                     '(1 2 a 3 4) :foldable-p #'numberp)))
         (and (equal '(1 2) (first items))
              (eq 'a (second items))
              (equal '(3 4) (third items))
              (= 3 (length items)))))

(check "分组结果摊平后与输入逐项相同（不丢、不重、不改顺序）"
       (let* ((source (list 'a 1 'b 2 3 'c 4 5 6))
              (items (eikonal.fold:fold-group-adjacent
                      source :foldable-p #'numberp)))
         (equal source (flatten-items items))))

(check "不修改输入列表"
       (let ((source (list 'a 1 'b 2 3)))
         (eikonal.fold:fold-group-adjacent source :foldable-p #'numberp)
         (equal source '(a 1 b 2 3))))

(check "谓词默认是 IDENTITY：真值可折、NIL 不可折"
       (equal '(nil 1 nil (2 3))
              (eikonal.fold:fold-group-adjacent '(nil 1 nil 2 3))))

(check "谓词对每一项各调用一次"
       (let ((seen '()))
         (eikonal.fold:fold-group-adjacent
          '(a 1 b 2 3)
          :foldable-p (lambda (item)
                        (push item seen)
                        (numberp item)))
         (equal '(3 2 b 1 a) seen)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
