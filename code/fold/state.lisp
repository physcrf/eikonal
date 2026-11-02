;;; 折叠的**展开状态**：按稳定 key（消息对象、过程串的第一条消息、任何 EQ 可比的东西）
;;; 记「这一项现在是不是展开的」。默认全部收着；状态对象可以被多个视图复用。
;;;
;;; 这里不认识聊天、也不认识 CLIM：聊天策略只问「哪些要折」，界面只问「这一项开没开」。
;;; 默认用弱键表（SBCL 的 :WEAKNESS :KEY），消息对象被回收时状态跟着消失；别的实现退化成
;;; 普通强表，语义不变，只是不再自动回收。
(cl:in-package #:eikonal.fold)

(defun make-fold-state-table (test weakness)
  "按 TEST 建一张（可能弱的）键表；非 SBCL 忽略 WEAKNESS。"
  #+sbcl
  (make-hash-table :test test :weakness weakness)
  #-sbcl
  (progn
    (declare (ignore weakness))
    (make-hash-table :test test)))

(defclass fold-state ()
  ((table :initarg :table
          :initform (make-fold-state-table #'eq :key)
          :reader fold-state-table))
  (:documentation
   "一组折叠项的展开状态。默认键按 EQ 比较，空状态 = 全部收着。

   状态对象的身份有意义：不同视图可以各拿一个，互不影响；同一个状态对象共享状态。
   键取稳定对象（例如消息对象本身），不要拿每次重画都会新建的临时值。"))

(defun make-fold-state (&key (test #'eq) (weakness :key))
  "造一个空状态：TEST 默认 EQ，WEAKNESS 默认 :KEY（SBCL 上消息被回收时状态一起消失）。
   非 SBCL 的 WEAKNESS 被忽略。"
  (make-instance 'fold-state :table (make-fold-state-table test weakness)))

(defun fold-state-p (object)
  "OBJECT 是不是一个 FOLD-STATE。"
  (typep object 'fold-state))

(defgeneric fold-expanded-p (state key)
  (:documentation
   "STATE 里 KEY 这一项现在是不是展开的；没记过（默认）返回 NIL。

   也可以用 `(setf (fold-expanded-p state key) BOOLEAN)` 设置：真值时记成展开，
   NIL 时把这一项从状态里删掉。KEY 按状态建表时的 TEST 比较（默认 EQ）。"))

(defmethod fold-expanded-p ((state fold-state) key)
  (and (gethash key (fold-state-table state)) t))

(defmethod (setf fold-expanded-p) (expanded (state fold-state) key)
  (if expanded
      (setf (gethash key (fold-state-table state)) t)
      (remhash key (fold-state-table state)))
  (and expanded t))

(defun toggle-fold (state key)
  "把 STATE 里 KEY 在展开 / 收着之间翻一下，返回翻完后的状态。"
  (setf (fold-expanded-p state key)
        (not (fold-expanded-p state key))))

(defun fold-expand-all (state keys)
  "把 KEYS 里的每一项都设成展开，返回 T。KEYS 可以是任意序列。"
  (map nil (lambda (key)
             (setf (fold-expanded-p state key) t))
       keys)
  t)

(defun fold-collapse-all (state keys)
  "把 KEYS 里的每一项都设成收着，返回 NIL。KEYS 可以是任意序列。"
  (map nil (lambda (key)
             (setf (fold-expanded-p state key) nil))
       keys)
  nil)

(defun fold-toggle-all (state keys)
  "全展 / 全收：**只要还有一个收着的就全展开，否则全收起**。

   这样一下是「都给我看」、再一下是「都收起来」，不会翻出一堆半开半合的状态。返回操作
   之后是不是展开（空 KEYS 按「全部收着」处理，返回 NIL）。"
  (if (some (lambda (key) (not (fold-expanded-p state key))) keys)
      (fold-expand-all state keys)
      (fold-collapse-all state keys)))

(defun fold-state-clear (state)
  "忘掉 STATE 里所有展开记录（回到全部收着），返回 STATE。"
  (clrhash (fold-state-table state))
  state)

(defun fold-expanded-keys (state)
  "STATE 里当前展开的 key 列表；顺序未定义，只为检查/调试用。"
  (loop for key being the hash-keys of (fold-state-table state)
        collect key))
