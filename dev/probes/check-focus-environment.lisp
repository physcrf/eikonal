;;; check-focus-environment.lisp --- FM2 §3.5 子环境焦点协议探针（S0）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-environment.lisp
;;;
;;; 纯层。通用契约（任何子环境适配器都要过）：
;;;   capabilities / 默认落点 / 单位移动 / 边界 beginning-end-exit /
;;;   hit-test 命中具体 cell-token（不命中整块）/ enter-exit 嵌套恢复 /
;;;   focus-state 快照 + revision 变化返回 NIL / :read-only 可移动不可编辑 /
;;;   :none 被管理器跳过 / 未实现的可选方法走安全默认。
;;; 另外静态检查 FOCUS-MANAGER 源码没有 typecase 或内容类型特例。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defpackage #:focus-environment-probe
  (:use #:common-lisp)
  (:shadowing-import-from #:eikonal.focus #:space))
(in-package #:focus-environment-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; 1. 表格适配器（:cell/:row/:column，cell 命中，嵌套 enter/exit）
;;; ---------------------------------------------------------------------------

(defclass table-env ()
  ((rows :initarg :rows :initform 2 :reader table-env-rows)
   (columns :initarg :columns :initform 3 :reader table-env-columns)
   (revision :initform 0 :accessor table-env-revision)))

(defun table-total (table)
  (* (table-env-rows table) (table-env-columns table)))

(defun flat->cell (table index)
  (multiple-value-bind (row column) (floor index (table-env-columns table))
    (list row column)))

(defun cell->flat (table cell)
  (destructuring-bind (row column) cell
    (+ (* row (table-env-columns table)) column)))

(defmethod eikonal.focus:navigable-capabilities ((table table-env))
  '(:cell :row :column))

(defmethod eikonal.focus:navigable-focus-mode ((table table-env)) :caret)

(defmethod eikonal.focus:navigable-default-position ((table table-env))
  (declare (ignore table))
  (list 0 0))

(defmethod eikonal.focus:navigable-next ((table table-env) position
                                         (unit (eql :cell)))
  (let ((index (1+ (cell->flat table position))))
    (when (< index (table-total table))
      (flat->cell table index))))

(defmethod eikonal.focus:navigable-prev ((table table-env) position
                                         (unit (eql :cell)))
  (let ((index (1- (cell->flat table position))))
    (when (>= index 0)
      (flat->cell table index))))

(defmethod eikonal.focus:navigable-next ((table table-env) position
                                         (unit (eql :row)))
  (destructuring-bind (row column) position
    (when (< (1+ row) (table-env-rows table))
      (list (1+ row) column))))

(defmethod eikonal.focus:navigable-prev ((table table-env) position
                                         (unit (eql :row)))
  (destructuring-bind (row column) position
    (when (plusp row)
      (list (1- row) column))))

(defmethod eikonal.focus:navigable-next ((table table-env) position
                                         (unit (eql :column)))
  (destructuring-bind (row column) position
    (when (< (1+ column) (table-env-columns table))
      (list row (1+ column)))))

(defmethod eikonal.focus:navigable-prev ((table table-env) position
                                         (unit (eql :column)))
  (destructuring-bind (row column) position
    (when (plusp column)
      (list row (1- column)))))

(defmethod eikonal.focus:navigable-item-at ((table table-env) position)
  (when (and (consp position)
             (destructuring-bind (row column) position
               (and (<= 0 row) (< row (table-env-rows table))
                    (<= 0 column) (< column (table-env-columns table)))))
    position))

(defmethod eikonal.focus:navigable-revision ((table table-env))
  (table-env-revision table))

(defmethod eikonal.focus:navigable-hit-test ((table table-env) x y space)
  (declare (ignore space))
  (let ((row (floor y 20))
        (column (floor x 40)))
    (when (eikonal.focus:navigable-item-at table (list row column))
      (eikonal.focus:make-focus-move
       :location (eikonal.focus:make-location
                  :navigable table :position (list row column)
                  :revision (table-env-revision table))
       :direction :forward))))

(defclass table-cell-env ()
  ((parent :initarg :parent :reader table-cell-env-parent)
   (cell :initarg :cell :reader table-cell-env-cell)
   (text :initarg :text :initform "abc" :reader table-cell-env-text)
   (revision :initform 0 :reader table-cell-env-revision)))

(defmethod eikonal.focus:navigable-capabilities ((cell table-cell-env))
  '(:character))
(defmethod eikonal.focus:navigable-focus-mode ((cell table-cell-env)) :caret)
(defmethod eikonal.focus:navigable-default-position ((cell table-cell-env)) 0)
(defmethod eikonal.focus:navigable-next ((cell table-cell-env) position
                                         (unit (eql :character)))
  (when (< position (1- (length (table-cell-env-text cell))))
    (1+ position)))
(defmethod eikonal.focus:navigable-prev ((cell table-cell-env) position
                                         (unit (eql :character)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-revision ((cell table-cell-env))
  (table-cell-env-revision cell))
(defmethod eikonal.focus:navigable-exit ((cell table-cell-env) position)
  (declare (ignore position))
  (values (table-cell-env-parent cell) (table-cell-env-cell cell)))

(defmethod eikonal.focus:navigable-enter ((table table-env) position)
  (when (eikonal.focus:navigable-item-at table position)
    (values (make-instance 'table-cell-env :parent table :cell position) 0)))

(defun environment-contract (navigable)
  "任何子环境适配器都要满足的通用契约；返回 (values ok failures)。"
  (let ((failures '()))
    (flet ((fail (what) (push what failures)))
      (unless (eikonal.focus:navigable-capabilities navigable)
        (fail :no-capabilities))
      (unless (member (eikonal.focus:navigable-focus-mode navigable)
                      '(:caret :selection :read-only :none))
        (fail :bad-focus-mode))
      (let ((default (eikonal.focus:navigable-default-position navigable)))
        (when (and default
                   (null (eikonal.focus:navigable-item-at navigable default)))
          (fail :default-position-not-valid)))
      (dolist (unit (eikonal.focus:navigable-capabilities navigable))
        (let* ((start (eikonal.focus:navigable-default-position navigable))
               (move (eikonal.focus:navigable-focus-move
                      navigable start :forward unit)))
          (unless (eikonal.focus:focus-move-p move)
            (fail (list :move-not-focus-move unit)))
          (when (eikonal.focus:focus-move-boundary move)
            (unless (member (eikonal.focus:focus-move-boundary move)
                            '(:beginning :end :exit))
              (fail (list :bad-boundary unit))))))
      (values (null failures) (nreverse failures)))))

(let ((table (make-instance 'table-env :rows 2 :columns 3)))
  (multiple-value-bind (ok failures) (environment-contract table)
    (check "表格适配器通过通用契约" ok (format nil "~s" failures)))
  (check "表格声明的单位是 cell/row/column"
         (equal '(:cell :row :column)
                (eikonal.focus:navigable-capabilities table)))
  ;; 单位移动：最后一个 cell 再 forward 是 :end。
  (let ((move (eikonal.focus:navigable-focus-move table '(1 2) :forward :cell)))
    (check "最后一个 cell forward 给 :end"
           (and (eq :end (eikonal.focus:focus-move-boundary move))
                (equal '(1 2)
                       (eikonal.focus:location-position
                        (eikonal.focus:focus-move-location move))))))
  (let ((move (eikonal.focus:navigable-focus-move table '(0 0) :backward :cell)))
    (check "第一个 cell backward 给 :beginning"
           (eq :beginning (eikonal.focus:focus-move-boundary move))))
  ;; hit-test 命中具体 cell，不是整块 box。
  (let ((hit (eikonal.focus:navigable-hit-test table 85 25 :device)))
    (check "hit-test 命中第 2 行第 3 列"
           (and hit
                (equal '(1 2)
                       (eikonal.focus:location-position
                        (eikonal.focus:focus-move-location hit))))))
  (check "hit-test 不命中整块之外的空白"
         (null (eikonal.focus:navigable-hit-test table 999 999 :device)))
  ;; enter/exit 嵌套：cell 内部位置从 0 开始，exit 回表格的 cell。
  (multiple-value-bind (cell position)
      (eikonal.focus:navigable-enter table '(0 2))
    (check "enter 返回 cell 子环境 + 内部落点 0"
           (and cell (= 0 position)))
    (multiple-value-bind (parent cell-position)
        (eikonal.focus:navigable-exit cell 2)
      (check "exit 回到 parent 的同一个 cell"
             (and (eq parent table) (equal '(0 2) cell-position))))))

;;; ---------------------------------------------------------------------------
;;; 2. 数学适配器（:token/:subexpression/:script；上下标 enter/exit）
;;; ---------------------------------------------------------------------------

(defclass math-env ()
  ((tokens :initarg :tokens :initform (vector "x" "^" "2" "+" "y")
           :reader math-env-tokens)
   (revision :initform 0 :accessor math-env-revision)))

(defmethod eikonal.focus:navigable-capabilities ((math math-env))
  '(:token :subexpression :script))
(defmethod eikonal.focus:navigable-focus-mode ((math math-env)) :caret)
(defmethod eikonal.focus:navigable-default-position ((math math-env))
  (declare (ignore math))
  0)
(defmethod eikonal.focus:navigable-next ((math math-env) position
                                         (unit (eql :token)))
  (when (< position (1- (length (math-env-tokens math))))
    (1+ position)))
(defmethod eikonal.focus:navigable-prev ((math math-env) position
                                         (unit (eql :token)))
  (when (plusp position) (1- position)))

(defmethod eikonal.focus:navigable-next ((math math-env) position
                                         (unit (eql :subexpression)))
  (eikonal.focus:navigable-next math position :token))

(defmethod eikonal.focus:navigable-prev ((math math-env) position
                                         (unit (eql :subexpression)))
  (eikonal.focus:navigable-prev math position :token))

(defmethod eikonal.focus:navigable-next ((math math-env) position
                                         (unit (eql :script)))
  (eikonal.focus:navigable-next math position :token))

(defmethod eikonal.focus:navigable-prev ((math math-env) position
                                         (unit (eql :script)))
  (eikonal.focus:navigable-prev math position :token))
(defmethod eikonal.focus:navigable-item-at ((math math-env) position)
  (and (integerp position)
       (<= 0 position)
       (< position (length (math-env-tokens math)))))
(defmethod eikonal.focus:navigable-revision ((math math-env))
  (math-env-revision math))
(defmethod eikonal.focus:navigable-focus-state ((math math-env) position)
  (list position (math-env-revision math)))
(defmethod eikonal.focus:navigable-restore-focus-state ((math math-env) state)
  (destructuring-bind (position revision) state
    (when (eql revision (math-env-revision math))
      (values position state))))

(defclass math-script-env ()
  ((parent :initarg :parent :reader math-script-env-parent)
   (token :initarg :token :reader math-script-env-token)
   (revision :initform 0 :reader math-script-env-revision)))

(defmethod eikonal.focus:navigable-capabilities ((script math-script-env))
  '(:token))
(defmethod eikonal.focus:navigable-focus-mode ((script math-script-env))
  :caret)
(defmethod eikonal.focus:navigable-default-position ((script math-script-env))
  0)
(defmethod eikonal.focus:navigable-next ((script math-script-env) position
                                         (unit (eql :token)))
  (declare (ignore unit))
  (when (< position 2) (1+ position)))
(defmethod eikonal.focus:navigable-prev ((script math-script-env) position
                                         (unit (eql :token)))
  (declare (ignore unit))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-revision ((script math-script-env))
  (math-script-env-revision script))
(defmethod eikonal.focus:navigable-exit ((script math-script-env) position)
  (declare (ignore position))
  (values (math-script-env-parent script) (math-script-env-token script)))
(defmethod eikonal.focus:navigable-enter ((math math-env) position)
  (when (and (eikonal.focus:navigable-item-at math position)
             (string= "^" (aref (math-env-tokens math) position)))
    (values (make-instance 'math-script-env :parent math :token position) 0)))

(let ((math (make-instance 'math-env)))
  (multiple-value-bind (ok failures) (environment-contract math)
    (check "数学适配器通过通用契约" ok (format nil "~s" failures)))
  (check "数学声明的单位含 token/script"
         (and (member :token (eikonal.focus:navigable-capabilities math))
              (member :script (eikonal.focus:navigable-capabilities math))))
  (let ((move (eikonal.focus:navigable-focus-move math 0 :forward :token)))
    (check "token 前进到下一个 token"
           (= 1 (eikonal.focus:location-position
                 (eikonal.focus:focus-move-location move)))))
  (let ((move (eikonal.focus:navigable-focus-move math 4 :forward :token)))
    (check "最后一个 token forward 给 :end"
           (eq :end (eikonal.focus:focus-move-boundary move))))
  ;; 上标：enter 进入 script，exit 回到 ^ token。
  (multiple-value-bind (script position)
      (eikonal.focus:navigable-enter math 1)
    (check "enter ^ token 进入 script 子环境" (and script (= 0 position)))
    (multiple-value-bind (parent token)
        (eikonal.focus:navigable-exit script 1)
      (check "script exit 回到 ^ token"
             (and (eq parent math) (= 1 token)))))
  ;; focus-state：同 revision 恢复；revision 变了返回 NIL 让管理器回退。
  (let ((state (eikonal.focus:navigable-focus-state math 3)))
    (multiple-value-bind (position new-state)
        (eikonal.focus:navigable-restore-focus-state math state)
      (declare (ignore new-state))
      (check "同 revision 快照可恢复" (= 3 position)))
    (incf (math-env-revision math))
    (check "revision 变化后快照返回 NIL"
           (null (eikonal.focus:navigable-restore-focus-state math state)))))

;;; ---------------------------------------------------------------------------
;;; 3. 只读子结果 / :none / 安全默认
;;; ---------------------------------------------------------------------------

(defclass readonly-env ()
  ((text :initarg :text :initform "tool output" :reader readonly-env-text)
   (revision :initform 0 :reader readonly-env-revision)))

(defmethod eikonal.focus:navigable-capabilities ((object readonly-env))
  '(:character))
(defmethod eikonal.focus:navigable-focus-mode ((object readonly-env))
  :read-only)
(defmethod eikonal.focus:navigable-default-position ((object readonly-env)) 0)
(defmethod eikonal.focus:navigable-next ((object readonly-env) position
                                         (unit (eql :character)))
  (when (< position (1- (length (readonly-env-text object))))
    (1+ position)))
(defmethod eikonal.focus:navigable-prev ((object readonly-env) position
                                         (unit (eql :character)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-revision ((object readonly-env))
  (readonly-env-revision object))

(defclass unfocusable-env () ())
(defmethod eikonal.focus:navigable-focus-mode ((object unfocusable-env)) :none)

;; 只读 cursor：能移动/选择/复制，但不进入编辑事务。
(let* ((readonly (make-instance 'readonly-env))
       (cursor (make-instance 'eikonal.focus:list-cursor
                              :location (eikonal.focus:make-location
                                         :navigable readonly :position 0
                                         :revision 0))))
  (check "只读环境声明 :read-only"
         (eq :read-only (eikonal.focus:navigable-focus-mode readonly)))
  (eikonal.focus:cursor-move
   cursor (eikonal.focus:make-move-operation
           :unit :character :direction :next :count 3))
  (check "只读 cursor 可移动"
         (= 3 (eikonal.focus:location-position
               (eikonal.focus:cursor-location cursor))))
  (eikonal.focus:cursor-select
   cursor (eikonal.focus:make-select-operation :kind :anchor :position 1))
  (check "只读 cursor 可设置选区"
         (= 1 (eikonal.focus:cursor-anchor cursor)))
  (check "只读移动不产生预览/编辑事务"
         (not (eikonal.focus:cursor-transaction-active-p cursor))))

;; 管理器不认识内容类型：:none 跳过，普通 context 可聚焦。
(let* ((manager (eikonal.focus:make-focus-manager))
       (readonly (make-instance 'readonly-env))
       (unfocusable (make-instance 'unfocusable-env)))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context :id :root :kind :frame))
  (eikonal.focus:focus-register-context
   manager
   (eikonal.focus:make-focus-context
    :id :output :kind :pane :parent-id :root
    :location (eikonal.focus:make-location
               :navigable unfocusable :position 0 :revision 0)))
  (eikonal.focus:focus-register-context
   manager
   (eikonal.focus:make-focus-context
    :id :readonly :kind :pane :parent-id :root
    :location (eikonal.focus:make-location
               :navigable readonly :position 0 :revision 0)))
  (check ":none 的 context 管理器跳过"
         (null (eikonal.focus:focus-focusable-p manager :output)))
  (check ":read-only 的 context 仍可聚焦"
         (eikonal.focus:focus-focusable-p manager :readonly)))

;; 未实现可选方法的导航器：全部安全默认。
(defclass bare-env ()
  ((revision :initform 0 :reader bare-env-revision)
   (length :initarg :length :initform 4 :reader bare-env-length)))
(defmethod eikonal.focus:navigable-next ((object bare-env) position
                                         (unit (eql :item)))
  (when (< position (1- (bare-env-length object))) (1+ position)))
(defmethod eikonal.focus:navigable-prev ((object bare-env) position
                                         (unit (eql :item)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-revision ((object bare-env))
  (bare-env-revision object))

(let ((bare (make-instance 'bare-env)))
  (check "未实现的可选方法：focus-mode 默认 :caret"
         (eq :caret (eikonal.focus:navigable-focus-mode bare)))
  (check "未实现的可选方法：default-position 默认 NIL"
         (null (eikonal.focus:navigable-default-position bare)))
  (check "未实现的可选方法：hit-test 默认 NIL"
         (null (eikonal.focus:navigable-hit-test bare 1 2 :device)))
  (check "未实现的可选方法：exit 默认 NIL"
         (null (eikonal.focus:navigable-exit bare 0)))
  (check "未实现的可选方法：focus-state/restore 默认 NIL"
         (and (null (eikonal.focus:navigable-focus-state bare 0))
              (null (eikonal.focus:navigable-restore-focus-state bare :x))))
  (check "未实现的可选方法：clamp 默认原样返回"
         (= 2 (eikonal.focus:navigable-clamp-position bare 2)))
  (let ((move (eikonal.focus:navigable-focus-move bare 0 :forward :item)))
    (check "默认移动仍按 next/prev 工作"
           (= 1 (eikonal.focus:location-position
                 (eikonal.focus:focus-move-location move))))))

;;; ---------------------------------------------------------------------------
;;; 4. 静态：manager 里没有内容类型 typecase
;;; ---------------------------------------------------------------------------

(let* ((system (asdf:find-system "eikonal.focus"))
       (manager-file (merge-pathnames "manager.lisp"
                                      (asdf:system-source-directory system)))
       (source (uiop:read-file-string manager-file)))
  (check "manager.lisp 不含 typecase"
         (null (search "typecase" (string-downcase source))))
  (check "manager.lisp 不含内容类型特例（:table/:math/:cell/:token）"
         (notany (lambda (needle)
                   (search needle (string-downcase source)))
                 '(":table" ":math" ":cell" ":token"))))

;;; ---------------------------------------------------------------------------
;;; 5. 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 子环境焦点探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-ENVIRONMENT-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-ENVIRONMENT-FAILED~%")
           (uiop:quit 1)))
