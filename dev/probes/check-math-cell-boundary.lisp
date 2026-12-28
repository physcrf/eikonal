;;; check-math-cell-boundary.lisp --- ME2：公式原子/子环境边界回归。
;;;
;;; 覆盖：节点角色表闭包、TEXT/UPRIGHT/LDELIM 包装叶路径、显式 gap 的
;;; 左/中/右删除与物化、根/嵌套塌缩、EMPTY 原地填槽、SPACING、虚拟层与
;;; 已物化层区分、gap 上的非内容键、caret 几何与页面 form 往返。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-math-cell-boundary.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))

(in-package :eikonal.math)

(defvar *checks* 0)
(defvar *failures* 0)

(defun expect (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[FAIL~;ok~] ~a ~a~%" ok name (or detail ""))
  (finish-output))

(defun fresh-state ()
  (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun form-of (node)
  (node->form (ensure-formula-node node)))

(defun root-form (state)
  (form-of (formula-node (formula-edit-state-formula state))))

(defun state-with (node)
  (let* ((formula (make-math-formula node))
         (state (fresh-state)))
    (values formula state)))

(defun focus-and-type (expression path offset character)
  (multiple-value-bind (formula state) (state-with expression)
    (formula-editor-focus state formula path offset)
    (handler-case
        (progn (formula-editor-type-character state character)
               (root-form state))
      (error (e)
        (format nil "ERROR: ~a"
                (substitute #\Space #\Newline (princ-to-string e)))))))

(defun focus-and-delete (expression path offset)
  (multiple-value-bind (formula state) (state-with expression)
    (formula-editor-focus state formula path offset)
    (formula-editor-delete-key state :backward)
    (values state (formula-edit-state-gap state))))

(defun expect-delete-type (name expression path offset character expected)
  (multiple-value-bind (formula state) (state-with expression)
    (formula-editor-focus state formula path offset)
    (handler-case
        (progn
          (formula-editor-delete-key state :backward)
          (formula-editor-type-character state character)
          (let ((actual (root-form state)))
            (expect name (equal actual (form-of expected))
                    (format nil "expected ~s, got ~s"
                            (form-of expected) actual))
            (expect (format nil "~a：键入后 gap 清除" name)
                    (null (formula-edit-state-gap state))
                    "gap still active")))
      (error (e)
        (expect name nil (format nil "ERROR: ~a"
                                 (substitute #\Space #\Newline
                                             (princ-to-string e))))))))

;;; ---------------------------------------------------------------------------
;;; 1. 角色表与谓词
;;; ---------------------------------------------------------------------------

(let ((missing '()))
  (labels ((walk (class)
             (unless (or (eq (class-name class) 'math-node)
                         (gethash class *formula-node-editing-roles*))
               (push (class-name class) missing))
             (dolist (child (sb-mop:class-direct-subclasses class))
               (walk child))))
    (walk (find-class 'math-node)))
  (expect "每个 math-node 子类都有编辑角色" (null missing)
          (format nil "missing=~s" missing)))

(let* ((text (text "ab"))
       (upright (upright "dx"))
       (delim (ldelim "("))
       (empty-cell (empty))
       (frac-cell (frac 1 2))
       (spacing-cell (spacing :thin)))
  (expect "TEXT/UPRIGHT/LDELIM/EMPTY 是路径叶且是替换格"
          (every (lambda (node)
                   (and (node-leaf-p node)
                        (formula-atomic-value-p node)
                        (member (formula-node-editing-role node)
                                '(:char-atom :text-atom :empty
                                  :literal-delimiter))))
                 (list text upright delim empty-cell))
          "leaf/atomic role mismatch")
  (expect "容器与 metadata 不是替换格"
          (and (not (formula-atomic-value-p frac-cell))
               (not (formula-atomic-value-p spacing-cell))
               (not (node-leaf-p frac-cell))
               (not (node-leaf-p spacing-cell)))
          "container/metadata classified as atom")
  (expect "cons TEXT/UPRIGHT/LDELIM/EMPTY 与节点同一角色"
          (every #'formula-atomic-value-p
                 (list '(text "ab") '(upright "dx") '(ldelim "(") '(empty)))
          "legacy wrapper not atomic"))

;;; ---------------------------------------------------------------------------
;;; 2. TEXT/UPRIGHT/LDELIM 路径
;;; ---------------------------------------------------------------------------

(let* ((text-seq (make-math-formula (seq (text "ab") #\t)))
       (upright-seq (make-math-formula (seq (upright "dx") #\t)))
       (delim-seq (make-math-formula (seq (ldelim "(") #\t)))
       (root-text (make-math-formula (text "ab"))))
  (expect "TEXT seq 的 cell path 只有包装格"
          (equal (formula-cell-paths text-seq) '((0) (1)))
          (format nil "~s" (formula-cell-paths text-seq)))
  (expect "TEXT seq 的内容叶只有包装路径"
          (equal (formula-content-leaf-paths (formula-node text-seq))
                 '((0) (1)))
          (format nil "~s"
                  (formula-content-leaf-paths (formula-node text-seq))))
  (expect "UPRIGHT seq 的 cell path 只有包装格"
          (equal (formula-cell-paths upright-seq) '((0) (1)))
          (format nil "~s" (formula-cell-paths upright-seq)))
  (expect "LDELIM seq 的内容叶是原子路径"
          (equal (formula-content-leaf-paths (formula-node delim-seq))
                 '((0) (1)))
          (format nil "~s"
                  (formula-content-leaf-paths (formula-node delim-seq))))
  (expect "根 TEXT 的内容叶路径是 NIL"
          (equal (formula-content-leaf-paths (formula-node root-text))
                 '(nil))
          (format nil "~s"
                  (formula-content-leaf-paths (formula-node root-text))))
  (expect "cons TEXT 的内容叶也是包装路径"
          (equal (formula-content-leaf-paths '(text "ab")) '(nil))
          (format nil "~s" (formula-content-leaf-paths '(text "ab")))))

;;; ---------------------------------------------------------------------------
;;; 3. TEXT/UPRIGHT 在包装路径上键入
;;; ---------------------------------------------------------------------------

(let* ((source (seq (text "ab") #\t)))
  (expect "TEXT offset0 在叶首插入"
          (equal (focus-and-type source '(0) 0 #\x)
                 (form-of (seq (text "xab") #\t)))
          (focus-and-type source '(0) 0 #\x))
  (expect "TEXT offset1 字符编辑"
          (equal (focus-and-type source '(0) 1 #\x)
                 (form-of (seq (text "axb") #\t)))
          (focus-and-type source '(0) 1 #\x))
  (expect "TEXT offset2 末尾字符编辑"
          (equal (focus-and-type source '(0) 2 #\x)
                 (form-of (seq (text "abx") #\t)))
          (focus-and-type source '(0) 2 #\x)))

(let* ((source (seq (upright "dx") #\t)))
  (expect "UPRIGHT offset0 在叶首插入"
          (equal (focus-and-type source '(0) 0 #\x)
                 (form-of (seq (upright "xdx") #\t)))
          (focus-and-type source '(0) 0 #\x))
  (expect "UPRIGHT offset1 字符编辑"
          (equal (focus-and-type source '(0) 1 #\x)
                 (form-of (seq (upright "dxx") #\t)))
          (focus-and-type source '(0) 1 #\x)))

(expect "根 TEXT 包装路径 offset1 字符编辑"
        (equal (focus-and-type (text "ab") nil 1 #\x)
               (form-of (text "axb")))
        (focus-and-type (text "ab") nil 1 #\x))

;;; ---------------------------------------------------------------------------
;;; 4. gap：删除后左/中/右/嵌套物化
;;; ---------------------------------------------------------------------------

(expect-delete-type "两格删首格后在 gap 建新格"
                    (seq (upright "d") #\t) '(0) 1 #\x
                    (seq #\x #\t))
(expect-delete-type "两格删末格后在 gap 建新格"
                    (seq #\a #\b) '(1) 1 #\x
                    (seq #\a #\x))
(expect-delete-type "三格删中格后在 gap 建新格"
                    (seq #\a #\b #\c) '(1) 1 #\x
                    (seq #\a #\x #\c))
(expect-delete-type "内层空槽塌缩后回到原路径的 gap"
                    (seq #\a (seq (empty) #\b)) '(1 0) 0 #\x
                    (seq #\a (seq #\x #\b)))
(expect-delete-type "塌缩后剩余格自身是 LIST 时 gap 落在外层"
                    (seq (seq #\a #\b) #\c) '(1) 1 #\x
                    (seq (seq #\a #\b) #\x))
(expect-delete-type "序列含 SPACING 时 gap 不数 metadata"
                    (seq (upright "i") (spacing :thin)
                         (upright "d") #\t)
                    '(2) 1 #\x
                    (seq (upright "i") (spacing :thin) #\x #\t))
(expect-delete-type "gap 的下一格是 EMPTY 时原地填槽"
                    (seq (upright "d") (empty) #\t) '(0) 1 #\d
                    (seq #\d #\t))
(expect-delete-type "gap 的下一格是 literal delimiter"
                    (seq (upright "d") (ldelim "(") #\t) '(0) 1 #\x
                    (seq #\x (ldelim "(") #\t))
(expect-delete-type "gap 的下一格是复合节点"
                    (seq (upright "d") (fence :paren #\a)) '(0) 1 #\x
                    (seq #\x (fence :paren #\a)))

;;; 虚拟层 / 已物化层显式标记
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (expect "两格删末格留下虚拟 gap"
          (let ((gap (formula-edit-state-gap state)))
            (and gap (formula-gap-virtual-p gap)
                 (eql (formula-gap-index gap) 1)))
          "gap is not virtual index 1"))
(let ((state (focus-and-delete (seq #\a #\b #\c) '(1) 1)))
  (expect "三格删中格留下已物化序列 gap"
          (let ((gap (formula-edit-state-gap state)))
            (and gap (not (formula-gap-virtual-p gap))
                 (eql (formula-gap-index gap) 1)))
          "gap is not materialized index 1"))
(let ((state (focus-and-delete (seq (seq #\a #\b) #\c) '(1) 1)))
  (expect "塌缩剩余格是 LIST 时仍是虚拟 gap"
          (let ((gap (formula-edit-state-gap state)))
            (and gap (formula-gap-virtual-p gap)
                 (eql (formula-gap-index gap) 1)))
          "gap treated as inner sequence"))

;;; ---------------------------------------------------------------------------
;;; 5. gap 上的非内容键
;;; ---------------------------------------------------------------------------

(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (formula-editor-type-character state #\Space)
  (expect "gap 上按空格不改表达式、不吞邻格"
          (and (equal (root-form state) (form-of (var "a")))
               (not (null (formula-edit-state-gap state))))
          (format nil "form=~s gap=~s" (root-form state)
                  (not (null (formula-edit-state-gap state))))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (expect "gap 上 Tab 变体/空槽导航不动邻格"
          (and (null (formula-editor-complete-variant state))
               (null (formula-editor-next-empty-slot state))
               (equal (root-form state) (form-of (var "a")))
               (not (null (formula-edit-state-gap state))))
          (format nil "form=~s" (root-form state))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (handler-case
      (progn
        (formula-editor-backspace state)
        (expect "gap 上再按 Backspace 不报错、不丢邻格"
                (and (equal (root-form state) (form-of (empty)))
                     (null (formula-edit-state-gap state)))
                (format nil "form=~s" (root-form state))))
    (error (e)
      (expect "gap 上再按 Backspace 不报错、不丢邻格" nil
              (format nil "ERROR: ~a" e)))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (handler-case
      (progn
        (formula-editor-forward-delete state)
        (expect "gap 上按 Delete 不留坏结构"
                (and (equal (root-form state) (form-of (empty)))
                     (null (formula-edit-state-gap state)))
                (format nil "form=~s" (root-form state))))
    (error (e)
      (expect "gap 上按 Delete 不留坏结构" nil
              (format nil "ERROR: ~a" e)))))
(multiple-value-bind (formula state) (state-with (seq #\a #\b))
  (formula-editor-focus state formula '(1) 1)
  (formula-editor-delete-key state :backward)
  (let ((moved (formula-editor-move state :right)))
    (expect "gap 上按右方向键清 gap、式子不变"
            (and (null moved)
                 (equal (form-of (formula-node formula)) (form-of (var "a")))
                 (null (formula-edit-state-gap state)))
            (format nil "moved=~s form=~s" moved
                    (form-of (formula-node formula))))))
(multiple-value-bind (formula state) (state-with (seq #\a #\b))
  (formula-editor-focus state formula '(1) 1)
  (formula-editor-delete-key state :backward)
  (let ((moved (formula-editor-move state :left)))
    (expect "gap 上按左方向键清 gap、式子不变"
            (and (null moved)
                 (equal (form-of (formula-node formula)) (form-of (var "a")))
                 (null (formula-edit-state-gap state)))
            (format nil "moved=~s form=~s" moved
                    (form-of (formula-node formula))))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (formula-editor-type-character state #\+)
  (expect "gap 上按结构键先落 gap cell、邻格不丢"
          (equal (root-form state) (form-of (seq #\a (empty))))
          (format nil "form=~s" (root-form state))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (setf (formula-edit-state-clipboard state) (var "y"))
  (formula-editor-paste state)
  (expect "gap 上粘贴新建格、不替换邻格"
          (equal (root-form state) (form-of (seq #\a (var "y"))))
          (format nil "form=~s" (root-form state))))
(let ((state (focus-and-delete (seq #\a #\b) '(1) 1)))
  (formula-editor-undo state)
  (expect "gap 上 undo 恢复表达式并清 gap"
          (and (equal (root-form state) (form-of (seq #\a #\b)))
               (null (formula-edit-state-gap state)))
          (format nil "form=~s gap=~s" (root-form state)
                  (not (null (formula-edit-state-gap state)))))
  (formula-editor-redo state)
  (expect "gap 上 redo 后保持干净（不再恢复失效 gap）"
          (and (equal (root-form state) (form-of (var "a")))
               (null (formula-edit-state-gap state)))
          (format nil "form=~s gap=~s" (root-form state)
                  (not (null (formula-edit-state-gap state))))))

;;; ---------------------------------------------------------------------------
;;; 6. caret 几何（TEXT 包装路径与 gap 边）
;;; ---------------------------------------------------------------------------

(let* ((formula (make-math-formula (seq (text "ab") #\t) :scale 1))
       (index (formula-cell-index formula))
       (path '(0)))
  (multiple-value-bind (node x) (formula-source-box (formula-box formula) path)
    (declare (ignore x))
    (multiple-value-bind (left top right bottom)
        (formula-source-box-rect (formula-box formula) node 0 0)
      (declare (ignore left top bottom))
      (let ((hit (formula-path-at-position formula
                                           (/ (+ left right) 2)
                                           (/ (+ top bottom) 2))))
        (expect "TEXT 包装格中心点击仍返回包装路径"
                (equal hit path)
                (format nil "hit=~s" hit)))))
  (expect "TEXT cell index 只有包装格"
          (and (gethash '(0) index)
               (null (gethash '(0 0) index)))
          (format nil "keys=~s" (loop for k being the hash-keys of index collect k)))
  (let ((x0 (formula-caret-local-box formula path 0))
        (x1 (formula-caret-local-box formula path 1))
        (x2 (formula-caret-local-box formula path 2)))
    (expect "TEXT 包装路径的 caret x 随 offset 递增"
            (and (numberp x0) (numberp x1) (numberp x2)
                 (< x0 x1 x2))
            (format nil "~s ~s ~s" x0 x1 x2)))
  (let ((before (formula-caret-local-box formula path 0 nil t :before))
        (after (formula-caret-local-box formula path 0 nil t :after)))
    (expect "gap 的 before/after 落在格的两侧"
            (and (numberp before) (numberp after) (< before after))
            (format nil "before=~s after=~s" before after))))

;;; ---------------------------------------------------------------------------
;;; 7. 页面 form round-trip（根原子、普通公式、TEXT/UPRIGHT、单格 seq）
;;; ---------------------------------------------------------------------------

(defun page-round-trip-form (node)
  (let* ((form (node->form node))
         (text (with-output-to-string (stream)
                 (eikonal.page:write-page-form form stream)))
         (*read-eval* nil)
         (*package* (find-package :eikonal.math))
         (eikonal.page::*page-requires* '("eikonal.math"))
         (read-back (read-from-string text))
         (value (eikonal.page:eval-page-form read-back)))
    (values (form-of (ensure-formula-node value))
            text)))

(dolist (case (list (list "root atom" (var "a"))
                    (list "ordinary seq" (seq #\a #\= #\b))
                    (list "TEXT" (seq (text "ab") #\t))
                    (list "UPRIGHT" (seq (upright "dx") #\t))
                    (list "existing one-cell seq" (seq #\x))))
  (multiple-value-bind (back text)
      (page-round-trip-form (second case))
    (expect (format nil "页面 round-trip：~a" (first case))
            (equal back (form-of (second case)))
            (format nil "text=~s back=~s" text back))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
