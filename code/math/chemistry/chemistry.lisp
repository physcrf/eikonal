;;;; eikonal.math.chemistry -- 化学记号，建在 eikonal.math.base 上。
;;;;
;;;; formula 解析的语法（简化但有文档）：
;;;;   * 连续字母 -> 直立元素符号；
;;;;   * 字母/右括号后的数字 -> 下标；其他位置（如系数、水合物点后）-> 正常数字；
;;;;   * ^ 后跟一串数字和 +/- -> 上标电荷（SO4^2-、Fe^3+、NH4^+）；
;;;;   * · 或 ⋅ -> 中心点（水合物）；
;;;;   * 括号原样排。
;;;; reaction 用 ->、<-、<=>、=>、<= 分两侧；一侧用「不被 ^ 电荷吃掉的 +」分隔各物质。
(cl:in-package #:eikonal.math.chemistry)

(defun %seq (&rest nodes) (apply #'seq nodes))

(defun %trim (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

;;; ---------------------------------------------------------------------------
;;; 电荷
;;; ---------------------------------------------------------------------------

(defun %charge-node (value)
  "电荷 -> 上标内容：\"2-\" -> 2−，\"+\" -> +，数字/节点原样。"
  (cond
    ((numberp value) (num value))
    ((stringp value)
     (let ((nodes '())
           (index 0)
           (length (length value)))
       (let ((start index))
         (loop while (and (< index length)
                          (digit-char-p (char value index)))
               do (incf index))
         (when (> index start)
           (push (num (parse-integer value :start start :end index)) nodes)))
       (loop while (< index length)
             do (let ((character (char value index)))
                  (cond
                    ((char= character #\+) (push (var "+") nodes))
                    ((char= character #\-) (push (var "-") nodes))
                    (t (error "电荷里出现非数字、非 +/- 的字符：~s" value)))
                  (incf index)))
       (setf nodes (nreverse nodes))
       (cond
         ((null nodes) (error "电荷字符串是空的。"))
         ((null (rest nodes)) (first nodes))
         (t (apply #'seq nodes)))))
    (t value)))

;;; ---------------------------------------------------------------------------
;;; 化学式
;;; ---------------------------------------------------------------------------

(defun %digit-run (string index)
  "从 INDEX 读一串数字，返回 (values 整数 新位置)；没有数字给 (values NIL INDEX)。"
  (let ((start index)
        (length (length string)))
    (loop while (and (< index length) (digit-char-p (char string index)))
          do (incf index))
    (if (= start index)
        (values nil index)
        (values (parse-integer string :start start :end index) index))))

(defun %subscripted (node string index)
  "若 INDEX 处是数字，把 NODE 包成下标；返回 (values 节点 新位置)。"
  (multiple-value-bind (value next) (%digit-run string index)
    (if value
        (values (sub node (num value)) next)
        (values node index))))

(defun formula (string)
  "化学式：\"H2O\"、\"SO4^2-\"、\"Fe^3+\"、\"Ca(OH)2\"、\"CuSO4·5H2O\"。"
  (unless (and (stringp string) (plusp (length string)))
    (error "化学式需要一个非空字符串，收到 ~s。" string))
  (let ((nodes '())
        (index 0)
        (length (length string)))
    (labels ((add (node) (push node nodes))
             (charge-at-last (charge)
               (when (null nodes)
                 (error "电荷缺少基对象：~a" string))
               (setf (first nodes) (sup (first nodes) (%charge-node charge)))))
      (loop while (< index length)
            do (let ((character (char string index)))
                 (cond
                   ((member character '(#\Space #\Tab #\Newline #\Return)
                            :test #'char=)
                    (incf index))
                   ((alpha-char-p character)
                    (let ((start index))
                      (loop while (and (< index length)
                                       (alpha-char-p (char string index)))
                            do (incf index))
                      (let ((node (upright (subseq string start index))))
                        (add node)
                        (multiple-value-bind (subscribed next)
                            (%subscripted node string index)
                          (setf (first nodes) subscribed
                                index next)))))
                   ((digit-char-p character)
                    ;; 只有「字母/右括号后的数字」才在 %SUBSCRIPTED 里被吃掉；
                    ;; 走到这里的是系数或水合物点后的数字。
                    (multiple-value-bind (value next) (%digit-run string index)
                      (add (num value))
                      (setf index next)))
                   ((or (char= character #\() (char= character #\[))
                    (add (var (string character)))
                    (incf index))
                   ((or (char= character #\)) (char= character #\]))
                    (let ((node (var (string character))))
                      (add node)
                      (incf index)
                      (multiple-value-bind (subscribed next)
                          (%subscripted node string index)
                        (setf (first nodes) subscribed
                              index next))))
                   ((char= character #\^)
                    (incf index)
                    (let ((start index))
                      (loop while (and (< index length)
                                       (or (digit-char-p (char string index))
                                           (char= (char string index) #\+)
                                           (char= (char string index) #\-)))
                            do (incf index))
                      (when (= start index)
                        (error "^ 后面没有电荷内容：~a" string))
                      (charge-at-last (subseq string start index))))
                   ((or (char= character #\·) (char= character #\⋅))
                    (add (var "cdot"))
                    (incf index))
                   (t
                    (add (var (string character)))
                    (incf index)))))
      (when (null nodes)
        (error "化学式字符串没有内容：~s。" string))
      (apply #'%seq (nreverse nodes)))))

;;; ---------------------------------------------------------------------------
;;; 反应式
;;; ---------------------------------------------------------------------------

(defparameter +reaction-arrows+
  '(("<=>" . "leftrightarrow")
    ("<->" . "leftrightarrow")
    ("->" . "rightarrow")
    ("<-" . "leftarrow")
    ("=>" . "Rightarrow")
    ("<=" . "Leftarrow"))
  "反应箭头：长的先匹配（<-> 不能先被 -> 吃掉）。")

(defun %reaction-plus-p (character)
  (char= character #\+))

(defun %split-reaction-side (string)
  "按「不在 ^ 电荷里的 +」把一侧拆成物质名。"
  (let ((parts '())
        (start 0)
        (index 0)
        (length (length string)))
    (loop while (< index length)
          do (let ((character (char string index)))
               (cond
                 ((char= character #\^)
                  ;; 跳过 ^ 和后面整段电荷，电荷里的 + 不是反应分隔符。
                  (incf index)
                  (loop while (and (< index length)
                                   (or (digit-char-p (char string index))
                                       (%reaction-plus-p (char string index))
                                       (char= (char string index) #\-)))
                        do (incf index)))
                 ((%reaction-plus-p character)
                  (push (%trim (subseq string start index)) parts)
                  (incf index)
                  (setf start index))
                 (t (incf index)))))
    (push (%trim (subseq string start)) parts)
    (remove "" (nreverse parts) :test #'string=)))

(defun %reaction-side (string)
  "一侧的若干物质，用 + 连起来。"
  (let ((parts (%split-reaction-side string)))
    (when (null parts)
      (error "反应式这一侧是空的：~s" string))
    (let ((nodes (mapcar #'formula parts)))
      (if (null (rest nodes))
          (first nodes)
          (loop for node in nodes
                for first = t then nil
                unless first collect (var "+") into result
                collect node into result
                finally (return (apply #'%seq result)))))))

(defun %arrow-at (string index)
  "INDEX 处是否有箭头；返回 (values 箭头名 长度) 或 NIL。"
  (loop for (token . symbol) in +reaction-arrows+
        for end = (+ index (length token))
        when (and (<= end (length string))
                  (string= token string :start2 index :end2 end))
          do (return (values symbol (length token)))))

(defun reaction (string)
  "反应式：\"H2 + O2 -> H2O\"。箭头支持 -> <- <=> <-> => <=。"
  (unless (and (stringp string) (plusp (length string)))
    (error "反应式需要一个非空字符串，收到 ~s。" string))
  (let ((nodes '())
        (start 0)
        (index 0)
        (length (length string))
        (arrow-count 0))
    (labels ((flush-side (end)
               (let* ((text (%trim (subseq string start end)))
                      (node (if (zerop (length text))
                                (error "反应式缺少一侧：~s" string)
                                (%reaction-side text))))
                 (push node nodes))))
      (loop while (< index length)
            do (multiple-value-bind (arrow arrow-length) (%arrow-at string index)
                 (if arrow
                     (progn
                       (flush-side index)
                       (push (var arrow) nodes)
                       (incf arrow-count)
                       (incf index arrow-length)
                       (setf start index))
                     (incf index))))
      (flush-side length))
    (when (zerop arrow-count)
      (error "反应式里没有箭头：~s。" string))
    (apply #'%seq (nreverse nodes))))

(defun rxn (string)
  "REACTION 的短别名。"
  (reaction string))

;;; ---------------------------------------------------------------------------
;;; 同位素、物态、电荷
;;; ---------------------------------------------------------------------------

(defun %element-node (element)
  (cond
    ((stringp element) (upright element))
    ((symbolp element) (upright (symbol-name element)))
    ((numberp element) (num element))
    (t element)))

(defun isotope (mass element)
  "同位素：质量数写在元素左上角，如 (isotope 14 \"C\")。"
  (lsup (num mass) (%element-node element)))

(defun iso (mass element)
  "ISOTOPE 的短别名。"
  (isotope mass element))

(defun state (phase)
  "物态：(state :gas) -> (g)，也认 :liquid/:solid/:aqueous 或字符串。"
  (let ((text (cond
                ((keywordp phase)
                 (or (cdr (assoc phase '((:gas . "g") (:liquid . "l")
                                         (:solid . "s") (:aqueous . "aq"))
                                   :test #'eq))
                     (error "未知的物态：~s" phase)))
                ((stringp phase) phase)
                (t (error "物态需要关键字或字符串，收到 ~s。" phase)))))
    (upright (format nil "(~a)" text))))

(defun charge (content value)
  "在 CONTENT 右上角写电荷，VALUE 如 \"2-\" 或 \"+\"。"
  (sup content (%charge-node value)))

(defun chg (content value)
  "CHARGE 的短别名。"
  (charge content value))

;;; ---------------------------------------------------------------------------
;;; 命令表
;;; ---------------------------------------------------------------------------

(defparameter *chemistry-commands*
  '(("formula"  (string)        "化学式：H2O、SO4^2-")
    ("reaction" (string)        "反应式：H2 + O2 -> H2O")
    ("rxn"      (string)        "REACTION 的短别名")
    ("isotope"  (mass element)  "同位素：质量数左上标")
    ("iso"      (mass element)  "ISOTOPE 的短别名")
    ("state"    (phase)         "物态：(g)/(l)/(s)/(aq)")
    ("charge"   (content value) "把电荷写到右上角")
    ("chg"      (content value) "CHARGE 的短别名"))
  "化学命令：(名字 参数表 说明)。")

(defun chemistry-command-names ()
  (mapcar #'first *chemistry-commands*))

(defun chemistry-command-p (name)
  (and (assoc name *chemistry-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *chemistry-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.chemistry))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.chemistry
        :documentation (format nil "chemistry：~a" (third entry))))))
