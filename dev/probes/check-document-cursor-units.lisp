;;; check-document-cursor-units.lisp --- DC1：纯层 document-cursor 单位矩阵。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-cursor-units.lisp
;;;
;;; 只加载 eikonal.base（不加载 GUI）。回答四件事：
;;;
;;;   1. 单位矩阵：item / line / semi-line / line-boundary / buffer /
;;;      semi-buffer / buffer-boundary / word / sentence / paragraph 在纯层都
;;;      必须真的会动或明确报 document-cursor-boundary-error；page 必须
;;;      document-cursor-unsupported-unit。任何 NO-APPLICABLE-METHOD 都是失败。
;;;   2. 运动性质：forward 严格递增、backward 严格递减、目标总是合法 canonical
;;;      gap；line 保留列（列夹到目标行宽）；item 严格互逆，其余单位在
;;;      「backward(forward(x)) 的 forward 目标 = forward(x)」的意义上闭合
;;;      （Emacs 的 M-f/M-b 从词中出发本来就不互逆，见 DC1 §2.3）。
;;;   3. 词/句/段的目标公式。
;;;   4. 编辑协议：apply-from-cursor / map-items / items / delete / mark-object /
;;;      region / changing-case / commenting 在纯层有方法且行为可断言。
;;;
;;; 红前基线（DC1 开工前）：
;;;   * buffer/semi-buffer/word/sentence/paragraph 的 edit:move 是
;;;     NO-APPLICABLE-METHOD；
;;;   * apply-from-cursor、delete item/line/word、mark-object、copy region 也都是
;;;     NO-APPLICABLE-METHOD；
;;;   * map-items / compute-region-arguments 的 specialization 不对，items 忽略
;;;     unit/direction。
;;; 修后本文件应全绿（页尾 @@@ DOCUMENT-CURSOR-UNITS-OK）。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defpackage #:document-cursor-units-probe
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing)
                    (#:buf #:eikonal.buffer)))

(in-package #:document-cursor-units-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun note (format-string &rest arguments)
  (format t "~&@@@   ~?~%" format-string arguments))

;;; ---------------------------------------------------------------------------
;;; Fixtures
;;; ---------------------------------------------------------------------------

(defun fixture-texts ()
  "（名字 . 文本）；覆盖空/单字符/单行/多行/空行/前后空白/CJK。"
  '(("空文档" . "")
    ("单字符" . "a")
    ("单行多词" . "alpha beta gamma")
    ("多行" . "one two
three four
five")
    ("空行分段" . "para one

para two


para three")
    ("前后空白" . "  lead
trail  

")
    ("CJK" . "你好 世界。再见")))

(defun make-inline-fixture ()
  "带 inline object 的 text-document：a [OBJ] b\\nc d。"
  (make-instance 'buf:text-document
                 :nodes (list (doc:make-text-run "a")
                              (doc:make-inline-object "OBJ")
                              (doc:make-text-run "b")
                              (doc:make-line-break)
                              (doc:make-text-run "c d"))))

(defun fixture-documents ()
  (append (loop for (name . text) in (fixture-texts)
                collect (cons name (buf:make-text-document-from-string text)))
          (list (cons "inline object" (make-inline-fixture)))))

;;; ---------------------------------------------------------------------------
;;; Positions
;;; ---------------------------------------------------------------------------

(defun document-start (document)
  (doc:document-position-canonical
   document (doc:make-document-position 0 0)))

(defun document-end (document)
  (doc:document-position-canonical
   document (doc:make-document-position (doc:document-node-count document) 0)))

(defun same-gap-p (document first second)
  (doc:position-same-gap-p document first second))

(defun all-gaps (document)
  "从文档起点按 caret 缝隙走一遍；最后一项是尾隙。"
  (let ((gaps '()))
    (loop for gap = (document-start document)
          then (doc:document-gap-next document gap)
          while gap
          do (push gap gaps))
    (nreverse gaps)))

(defun line-column (document position)
  (buf:text-document-line-column document position))

;;; ---------------------------------------------------------------------------
;;; Units
;;; ---------------------------------------------------------------------------

(defun unit-table ()
  "（名字 . edit 单位对象）；顺序固定，失败时好读。"
  (list (cons "item" edit:item)
        (cons "line" edit:line)
        (cons "semi-line" edit:semi-line)
        (cons "line-boundary" edit:line-boundary)
        (cons "buffer" edit:buffer)
        (cons "semi-buffer" edit:semi-buffer)
        (cons "buffer-boundary" edit:buffer-boundary)
        (cons "word" edit:word)
        (cons "sentence" edit:sentence)
        (cons "paragraph" edit:paragraph)
        (cons "page" edit::page)))

(defun clamped-unit-name-p (name)
  "这些单位到端点后是 no-op，不是 boundary error（DC1 §2.3）。"
  (member name '("buffer" "semi-buffer" "buffer-boundary" "line-boundary")
          :test #'equal))

;;; ---------------------------------------------------------------------------
;;; One move
;;; ---------------------------------------------------------------------------

(defun make-cursor (document &optional position)
  (buf:make-document-cursor document (or position (document-start document))))

(defun cursor-gap (cursor)
  (buf:document-cursor-position cursor))

(defun unsupported-unit-condition-type ()
  "条件类只在 DC1 修好后存在；红前用 FIND-SYMBOL 问，避免读包时就把探针打断。"
  (find-symbol "DOCUMENT-CURSOR-UNSUPPORTED-UNIT" :eikonal.buffer))

(defun classify-condition (condition)
  "text.editing 的 editing-condition 只是 CONDITION，不是 ERROR；单位矩阵要
按语义分类，不要因为条件没继承 ERROR 就当成功。"
  (cond
    ((typep condition 'buf:document-cursor-boundary-error) :boundary)
    ((let ((type (unsupported-unit-condition-type)))
       (and type (typep condition type)))
     :unsupported)
    ;; 红前基线：item 的边界由 text.editing 的 move-item-forward 报出。
    ((typep condition 'edit::buffer-boundary-error) :boundary)
    (t :error)))

(defun move-outcome (document unit direction &optional position)
  "返回 (values kind cursor condition)；KIND 是
:moved/:no-op/:boundary/:unsupported/:invalid/:error。"
  (let* ((from (or position (document-start document)))
         (cursor (make-cursor document from)))
    (handler-case
        (progn
          (edit:move cursor unit direction)
          (let ((after (cursor-gap cursor)))
            (unless (doc:document-position-valid-p document after)
              (return-from move-outcome (values :invalid cursor nil)))
            (values (if (same-gap-p document after from) :no-op :moved)
                    cursor nil)))
      (edit:editing-condition (condition)
        (values (classify-condition condition) cursor condition))
      (error (condition)
        (values (classify-condition condition) cursor condition)))))

;;; ---------------------------------------------------------------------------
;;; 1. 纯层加载
;;; ---------------------------------------------------------------------------

(check "纯层加载后没有 EIKONAL.EDITOR 包"
       (null (find-package "EIKONAL.EDITOR")))
(check "eikonal.base 的直接依赖不含 eikonal.editor"
       (null (member "eikonal.editor"
                     (mapcar (lambda (system) (string-downcase (string system)))
                             (asdf:system-depends-on
                              (asdf:find-system "eikonal.base")))
                     :test #'equal)))

;;; ---------------------------------------------------------------------------
;;; 2. 单位矩阵：11 个单位 × 2 方向 × 8 个 fixture
;;; ---------------------------------------------------------------------------

(let ((started (get-internal-real-time))
      (moves 0))
  (dolist (fixture (fixture-documents))
    (destructuring-bind (fixture-name . document) fixture
      (dolist (entry (unit-table))
        (destructuring-bind (unit-name . unit) entry
          (dolist (direction '(:forward :backward))
            (incf moves)
            (let* ((position (if (eq direction :forward)
                                 (document-start document)
                                 (document-end document)))
                   (kind (move-outcome document unit direction position)))
              (multiple-value-bind (kind2 cursor condition)
                  (move-outcome document unit direction position)
                (declare (ignore cursor kind2))
                (cond
                  ((string= unit-name "page")
                   (check (format nil "~a / ~a / ~a 明确 unsupported"
                                  fixture-name unit-name direction)
                          (eq kind :unsupported)
                          (format nil "实际 ~s~@[（~a）~]" kind condition)))
                  (t
                   (check (format nil "~a / ~a / ~a 不是 NO-APPLICABLE-METHOD"
                                  fixture-name unit-name direction)
                          (not (eq kind :error))
                          (format nil "实际 ~s~@[（~a）~]" kind condition))
                   (check (format nil "~a / ~a / ~a 会动或明确到边界"
                                  fixture-name unit-name direction)
                          (or (eq kind :moved)
                              (eq kind :boundary)
                              (and (eq kind :no-op)
                                   (clamped-unit-name-p unit-name))
                              (and (null (doc:document-plain-text document))
                                   (eq kind :no-op)))
                          (format nil "实际 ~s~@[（~a）~]" kind condition)))))))))))
  (note "单位矩阵：~d 次 move，耗时 ~d ms"
        moves
        (round (* 1000.0 (- (get-internal-real-time) started)
                  (/ internal-time-units-per-second)))))

;;; ---------------------------------------------------------------------------
;;; 3. 单调 / 闭合 / item 互逆 / line 列
;;; ---------------------------------------------------------------------------

(defun check-monotonic (fixture-name document unit unit-name)
  (let ((forward-failures '())
        (backward-failures '()))
    (dolist (gap (all-gaps document))
      (multiple-value-bind (kind cursor condition)
          (move-outcome document unit :forward gap)
        (declare (ignore condition))
        (when (eq kind :moved)
          (let ((after (cursor-gap cursor)))
            (unless (and (doc:position< gap after)
                         (doc:document-position-valid-p document after))
              (push (list gap after) forward-failures)))))
      (multiple-value-bind (kind cursor)
          (move-outcome document unit :backward gap)
        (when (eq kind :moved)
          (let ((after (cursor-gap cursor)))
            (unless (and (doc:position< after gap)
                         (doc:document-position-valid-p document after))
              (push (list gap after) backward-failures))))))
    (check (format nil "~a / ~a forward 严格递增" fixture-name unit-name)
           (null forward-failures)
           (format nil "~d 个反例：~s" (length forward-failures)
                   (subseq forward-failures 0 (min 3 (length forward-failures)))))
    (check (format nil "~a / ~a backward 严格递减" fixture-name unit-name)
           (null backward-failures)
           (format nil "~d 个反例：~s" (length backward-failures)
                   (subseq backward-failures 0 (min 3 (length backward-failures)))))))

(defun check-inverse-closure (fixture-name document unit unit-name)
  "backward(forward(x)) 是一个 b，使 forward(b) 仍落在 forward(x)。
这是 Emacs 单位运动的真实不变量：从词中出发 M-f 再 M-b 回到词首，不是原位置。"
  (let ((failures '()))
    (dolist (gap (all-gaps document))
      (multiple-value-bind (kind cursor)
          (move-outcome document unit :forward gap)
        (when (eq kind :moved)
          (let ((end (cursor-gap cursor)))
            (unless (doc:position-same-gap-p document end (document-end document))
            (multiple-value-bind (back-kind back-cursor)
                (move-outcome document unit :backward end)
              (let ((back (and (eq back-kind :moved) (cursor-gap back-cursor))))
                (unless (or (null back)
                            (same-gap-p document back end)
                            (multiple-value-bind (forward-kind forward-cursor)
                                (move-outcome document unit :forward back)
                              (and (eq forward-kind :moved)
                                   (same-gap-p document (cursor-gap forward-cursor)
                                               end))))
                  (push (list gap end back) failures))))))))
      (multiple-value-bind (kind cursor)
          (move-outcome document unit :backward gap)
        (when (eq kind :moved)
          (let ((start (cursor-gap cursor)))
            (unless (doc:position-same-gap-p document start (document-start document))
            (multiple-value-bind (forward-kind forward-cursor)
                (move-outcome document unit :forward start)
              (let ((forward (and (eq forward-kind :moved)
                                  (cursor-gap forward-cursor))))
                (unless (or (null forward)
                            (same-gap-p document forward start)
                            (multiple-value-bind (back-kind back-cursor)
                                (move-outcome document unit :backward forward)
                              (and (eq back-kind :moved)
                                   (same-gap-p document (cursor-gap back-cursor)
                                               start))))
                  (push (list gap start forward) failures)))))))))
    (check (format nil "~a / ~a 单位边界闭合" fixture-name unit-name)
           (null failures)
           (format nil "~d 个反例：~s" (length failures)
                   (subseq failures 0 (min 3 (length failures)))))))

(defun check-item-exact-inverse (fixture-name document)
  (let ((failures '()))
    (dolist (gap (all-gaps document))
      (multiple-value-bind (kind cursor)
          (move-outcome document edit:item :forward gap)
        (when (eq kind :moved)
          (multiple-value-bind (back-kind back-cursor)
              (move-outcome document edit:item :backward (cursor-gap cursor))
            (unless (and (eq back-kind :moved)
                         (same-gap-p document gap (cursor-gap back-cursor)))
              (push (list gap (cursor-gap cursor) back-kind) failures))))))
    (check (format nil "~a / item forward 后 backward 回到同一 gap" fixture-name)
           (null failures)
           (format nil "~d 个反例：~s" (length failures)
                   (subseq failures 0 (min 3 (length failures)))))))

(defun check-line-column (fixture-name document)
  "line 单位：目标行 = 当前行 ± 1，列 = min(当前列, 目标行宽)。"
  (let ((failures '()))
    (dolist (gap (all-gaps document))
      (multiple-value-bind (line column) (line-column document gap)
        (dolist (direction '(:forward :backward))
          (multiple-value-bind (kind cursor)
              (move-outcome document edit:line direction gap)
            (when (eq kind :moved)
              (let ((after (cursor-gap cursor)))
                (multiple-value-bind (target-line target-column)
                    (line-column document after)
                  (let* ((expected-line (if (eq direction :forward)
                                            (1+ line) (1- line)))
                         (expected-column
                           (min column
                                (edit:buffer-line-width document expected-line))))
                    (unless (and (= target-line expected-line)
                                 (= target-column expected-column))
                      (push (list gap direction target-line target-column
                                  expected-line expected-column)
                            failures))))))))))
    (check (format nil "~a / line 保留列（列夹到目标行宽）" fixture-name)
           (null failures)
           (format nil "~d 个反例：~s" (length failures)
                   (subseq failures 0 (min 3 (length failures)))))))

(dolist (fixture (fixture-documents))
  (destructuring-bind (fixture-name . document) fixture
    (dolist (unit-name '("item" "semi-line" "line-boundary"
                         "word" "sentence" "paragraph"))
      (let ((unit (cdr (assoc unit-name (unit-table) :test #'equal))))
        (check-monotonic fixture-name document unit unit-name)
        (check-inverse-closure fixture-name document unit unit-name)))
    (check-monotonic fixture-name document edit:line "line")
    (check-line-column fixture-name document)
    (check-item-exact-inverse fixture-name document)))

;;; ---------------------------------------------------------------------------
;;; 4. 词 / 句 / 段的目标公式
;;; ---------------------------------------------------------------------------

(defun record-moves (document steps &optional position)
  "从同一 cursor 连续走 STEPS（(unit direction) 列表）；返回 offsets 与 outcomes。"
  (let ((cursor (make-cursor document position))
        (offsets '())
        (outcomes '()))
    (dolist (step steps)
      (let ((outcome (handler-case
                         (progn (edit:move cursor (first step) (second step)) :ok)
                       (condition (caught) caught))))
        (push outcome outcomes)
        (push (and (eq outcome :ok)
                   (doc:document-position-offset (cursor-gap cursor)))
              offsets)))
    (values (nreverse offsets) (nreverse outcomes))))

(let* ((document (buf:make-text-document-from-string "one two three")))
  (multiple-value-bind (offsets outcomes)
      (record-moves document (list (list edit:word :forward)
                                   (list edit:word :forward)
                                   (list edit:word :backward)
                                   (list edit:word :backward)))
    (check "word forward/forward/backward/backward 都走通"
           (every (lambda (outcome) (eq outcome :ok)) outcomes)
           (format nil "实际 ~s" outcomes))
    (check "word 目标偏移是 3 / 7 / 4 / 0"
           (equal offsets '(3 7 4 0))
           (format nil "实际 ~s" offsets))))

(let* ((document (buf:make-text-document-from-string "Hello. World! Next")))
  (multiple-value-bind (offsets outcomes)
      (record-moves document (list (list edit:sentence :forward)
                                   (list edit:sentence :forward)
                                   (list edit:sentence :backward)))
    (check "sentence forward/forward/backward 都走通"
           (every (lambda (outcome) (eq outcome :ok)) outcomes)
           (format nil "实际 ~s" outcomes))
    (check "sentence 目标偏移是 6 / 13 / 7"
           (equal offsets '(6 13 7))
           (format nil "实际 ~s" offsets))))

;;; ---------------------------------------------------------------------------
;;; 5. 区间 / apply / items / 删除 / mark / region / case / comment
;;; ---------------------------------------------------------------------------

(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document))
       (collected '()))
  (let ((kind (handler-case
                  (progn (edit:apply-from-cursor
                          (lambda (cursor item)
                            (declare (ignore cursor))
                            (push item collected))
                          cursor edit:item :forward)
                         :ok)
                (condition (condition) condition))))
    (check "apply-from-cursor item 有 document 方法"
           (eq kind :ok)
           (format nil "实际 ~s" kind)))
  (check "apply-from-cursor item 只覆盖 1 个 item"
         (= 1 (length collected))
         (format nil "实际 ~d：~s" (length collected) (nreverse collected))))
(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document))
       (collected '()))
  (let ((kind (handler-case
                  (progn (edit:apply-from-cursor
                          (lambda (cursor item)
                            (declare (ignore cursor))
                            (push item collected))
                          cursor edit:buffer :forward)
                         :ok)
                (condition (condition) condition))))
    (check "apply-from-cursor buffer 有 document 方法"
           (eq kind :ok)
           (format nil "实际 ~s" kind))
    (check "apply-from-cursor buffer 覆盖整篇 10 个 item"
           (= 10 (length collected))
           (format nil "实际 ~d" (length collected)))))

(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document)))
  (let ((items (handler-case (edit:items cursor edit:word :forward)
                 (condition (condition) condition))))
    (check "items word forward 只给一个词（不返回整篇）"
           (and (vectorp items)
                (equal "alpha" (coerce items 'string)))
           (format nil "实际 ~s" items)))
  (let ((items (handler-case (edit:items cursor t t)
                 (condition (condition) condition))))
    (check "items t t 保持整篇旧调用"
           (and (vectorp items)
                (= 10 (length items)))
           (format nil "实际 ~s" (and (vectorp items) (length items))))))

(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document))
       (collected '()))
  (let ((kind (handler-case
                  (progn (edit:map-items
                          (lambda (item) (push item collected))
                          cursor edit:word :forward)
                         :ok)
                (condition (condition) condition))))
    (check "map-items word forward 有 document 方法"
           (eq kind :ok)
           (format nil "实际 ~s" kind))
    (check "map-items word forward 收集一个词"
           (equal "alpha" (coerce (nreverse collected) 'string))
           (format nil "实际 ~s" (nreverse collected)))))

(defun delete-result (text unit)
  (let ((document (buf:make-text-document-from-string text)))
    (let ((condition (handler-case
                         (progn (edit:delete (make-cursor document) unit :forward)
                                nil)
                       (condition (caught) caught))))
      (if condition
          (values nil condition)
          (values (doc:document-plain-text document) nil)))))

(multiple-value-bind (text condition) (delete-result "alpha beta" edit:item)
  (check "delete item forward 删一个字符"
         (equal text "lpha beta")
         (format nil "实际 ~s~@[ 条件 ~a~]" text condition)))
(multiple-value-bind (text condition) (delete-result "alpha beta" edit:word)
  (check "delete word forward 删一个词"
         (equal text " beta")
         (format nil "实际 ~s~@[ 条件 ~a~]" text condition)))
(multiple-value-bind (text condition)
    (delete-result "alpha beta
gamma delta" edit:line)
  (check "delete line forward 删掉整行（含换行）"
         (equal text "gamma delta")
         (format nil "实际 ~s~@[ 条件 ~a~]" text condition)))
(multiple-value-bind (text condition)
    (delete-result "para one
continued

para two

para three" edit:paragraph)
  (check "delete paragraph forward 删掉第一段（含空行）"
         (equal text "para two

para three")
         (format nil "实际 ~s~@[ 条件 ~a~]" text condition)))

(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document))
       (condition (handler-case
                       (progn (edit:change-case cursor edit:word :forward :up) nil)
                     (condition (caught) caught))))
  (check "change-case word forward 有纯层方法"
         (null condition)
         (format nil "~@[条件 ~a~]" condition))
  (check "change-case 把第一个词变大写"
         (equal "ALPHA beta" (doc:document-plain-text document))
         (format nil "实际 ~s" (doc:document-plain-text document))))

(let* ((document (buf:make-text-document-from-string "alpha beta"))
       (cursor (make-cursor document))
       (condition (handler-case
                       (progn (edit:comment cursor edit:line :forward) nil)
                     (condition (caught) caught))))
  (check "comment line forward 有纯层方法"
         (null condition)
         (format nil "~@[条件 ~a~]" condition))
  (check "comment line 在行首插入 ;; "
         (equal ";; alpha beta" (doc:document-plain-text document))
         (format nil "实际 ~s" (doc:document-plain-text document))))

;;; mark-object / region / copy 走 site（text-buffer）
(let* ((buffer (buf:make-text-buffer-from-string "alpha beta"))
       (site (buf:text-buffer-site buffer)))
  (let ((condition (handler-case
                       (progn (edit:mark-object site edit:word :forward) nil)
                     (condition (caught) caught))))
    (check "mark-object word forward 有纯层方法"
           (null condition)
           (format nil "~@[条件 ~a~]" condition))
    (check "mark-object 后 mark 在第一个词尾（偏移 5）"
           (and (edit:mark site)
                (= 5 (doc:document-position-offset
                      (buf:document-cursor-position (edit:mark site)))))
           (format nil "实际 ~s" (and (edit:mark site)
                                      (buf:document-cursor-position
                                       (edit:mark site)))))))

(let* ((buffer (buf:make-text-buffer-from-string "alpha beta"))
       (site (buf:text-buffer-site buffer)))
  (edit:set-mark site)
  (let ((move-condition
          (handler-case
              (progn (edit:move (edit:point site) edit:word :forward) nil)
            (condition (caught) caught))))
    (multiple-value-bind (entry condition)
        (if move-condition
            (values nil move-condition)
            (handler-case (values (edit:copy site edit:region :forward) nil)
              (condition (caught) (values nil caught))))
      (check "copy region 有纯层方法"
             (null condition)
             (format nil "~@[条件 ~a~]" condition))
      (check "copy region 内容 = 第一个词"
             (and entry (equal "alpha" (coerce (edit:insertion entry) 'string)))
             (format nil "实际 ~s"
                     (and entry (edit:insertion entry)))))))

;;; ---------------------------------------------------------------------------
;;; 6. 静态：纯层运动文件不出现 GUI 依赖
;;; ---------------------------------------------------------------------------

(defun probe-source-directory ()
  (merge-pathnames
   "code/buffer/storage/"
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-parent-directory-pathname
     (uiop:pathname-directory-pathname *load-truename*)))))

(defun file-contains-p (pathname needle)
  (let ((text (uiop:read-file-string pathname)))
    (not (null (search needle text :test #'char-equal)))))

(dolist (name '("document-motion.lisp" "document-cursor-move.lisp"))
  (let ((pathname (merge-pathnames name (probe-source-directory))))
    (check (format nil "~a 存在" name)
           (probe-file pathname))
    (when (probe-file pathname)
      (dolist (forbidden '("buffer-text" "%buffer-point-offset" "eikonal.editor"))
        (check (format nil "~a 的纯层运动路径不出现 ~a" name forbidden)
               (not (file-contains-p pathname forbidden)))))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ document cursor units 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-CURSOR-UNITS-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-CURSOR-UNITS-FAILED~%")
           (uiop:quit 1)))
