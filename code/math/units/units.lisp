;;;; eikonal.math.units -- 物理量、单位与数字写法，建在 eikonal.math.base 上。
;;;;
;;;; 单位写成字符串（"m/s^2"、"kg m^2/s^2"），解析成直立的 m·s⁻² 形式：
;;;;
;;;;   * 单位原子用 UPRIGHT（直立数学文本），不是斜体变量；
;;;;   * 指数用 SUP，负数指数就是 -2；
;;;;   * 约定了「除以斜线后面的都进分母」，所以 m/s^2 是 m·s⁻²，
;;;;     而不是 m/(s^2) 之外的别的解释；
;;;;   * 多个单位用细空格（SPACING :THIN）隔开。
;;;;
;;;; 数字与量只在构造时格式化，不引入新的节点类：页面存的是基本节点的展开式。
(cl:in-package #:eikonal.math.units)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun %seq (&rest nodes) (apply #'seq nodes))

(defun %node (value)
  "数字 -> 数字原子；其余按基本节点交给构造器（与 SEQ 的约定一致）。"
  (if (numberp value) (num value) value))

(defun %join (nodes separator)
  "用 SEPARATOR 把 NODES 夹起来；NODES 为空时返回 NIL。"
  (let ((result '()))
    (dolist (node nodes (nreverse result))
      (when result (push separator result))
      (push node result))))

;;; ---------------------------------------------------------------------------
;;; 单位字符串
;;; ---------------------------------------------------------------------------

(defun %unit-tokens (string)
  "把 \"m/s^2\" 拆成 (\"m\" \"/\" \"s^2\")；*、·、⋅ 当分隔符。"
  (let ((tokens '())
        (current '()))
    (labels ((flush ()
               (when current
                 (push (coerce (nreverse current) 'string) tokens)
                 (setf current nil))))
      (loop for character across string
            do (cond
                 ((or (char= character #\Space)
                      (char= character #\Tab)
                      (char= character #\Newline)
                      (char= character #\*)
                      (char= character #\·)
                      (char= character #\⋅))
                  (flush))
                 ((char= character #\/)
                  (flush)
                  (push "/" tokens))
                 (t (push character current))))
      (flush)
      (nreverse tokens))))

(defun %parse-exponent (string)
  "指数整数；允许外面带一对花括号（s^{-2}）。"
  (let ((string (string-trim '(#\Space #\Tab #\Newline) string)))
    (when (and (>= (length string) 2)
               (char= (char string 0) #\{)
               (char= (char string (1- (length string))) #\}))
      (setf string (subseq string 1 (1- (length string)))))
    (parse-integer string)))

(defun %unit-factor-spec (token sign)
  "TOKEN -> (values 名字 指数)；SIGN 是这一侧的正负。"
  (let ((caret (position #\^ token)))
    (if caret
        (let ((name (subseq token 0 caret))
              (exponent (subseq token (1+ caret))))
          (when (zerop (length name))
            (error "单位因子缺少名字：~s。" token))
          (values name (* sign (%parse-exponent exponent))))
        (values token sign))))

(defun %parse-unit-string (string)
  "解析单位字符串，返回按出现顺序排列的 (名字 . 指数) 列表。"
  (let ((sign 1)
        (factors '()))
    (dolist (token (%unit-tokens string))
      (cond
        ((string= token "/")
         ;; 一个斜线之后都按分母处理；m/s/s 也读作 m·s⁻²。
         (setf sign -1))
        (t
         (multiple-value-bind (name exponent) (%unit-factor-spec token sign)
           (when (zerop (length name))
             (error "单位字符串里有空的单位：~s。" string))
           (push (cons name exponent) factors)))))
    (nreverse factors)))

(defun %unit-factor-node (name exponent)
  (let ((atom (upright name)))
    (cond
      ((= exponent 1) atom)
      ((= exponent 0) (error "单位 ~a 的指数是 0。" name))
      (t (sup atom exponent)))))

(defun unit (string)
  "单位：把 \"m/s^2\" 排成直立的 m·s⁻²（负指数记法）。

支持空格、*、·、⋅ 分隔；一个 / 之后都进分母；指数写成 ^n 或 ^{-n}。
"
  (unless (and (stringp string) (plusp (length string)))
    (error "单位需要一个非空字符串，收到 ~s。" string))
  (let* ((factors (%parse-unit-string string))
         (nodes (mapcar (lambda (factor)
                          (%unit-factor-node (car factor) (cdr factor)))
                        factors)))
    (when (null nodes)
      (error "单位字符串没有可排的单位：~s。" string))
    (apply #'%seq (%join nodes (spacing :thin)))))

;;; ---------------------------------------------------------------------------
;;; 量、误差、科学计数法与角度
;;; ---------------------------------------------------------------------------

(defun %unit-node (unit)
  (cond ((null unit) nil)
        ((stringp unit) (unit unit))
        (t unit)))

(defun quantity (value &optional unit &key error)
  "物理量：VALUE（数或节点）后接可选单位 UNIT（字符串或节点）。

:ERROR 给定时写成 VALUE ± ERROR，并给整个数值加括号（(1.23 ± 0.04) m）。
"
  (let* ((value-node (%node value))
         (body (if error
                   (delim "("
                          (%seq value-node (var "pm") (%node error))
                          ")")
                   value-node))
         (unit-node (%unit-node unit)))
    (if unit-node
        (%seq body (spacing :thin) unit-node)
        body)))

(defun uncertain (value error &optional unit)
  "带误差的量：VALUE ± ERROR，可选单位。"
  (quantity value unit :error error))

(defun unc (value error &optional unit)
  "UNCERTAIN 的短别名。"
  (uncertain value error unit))

(defun scientific (mantissa exponent &key (base 10))
  "科学计数法：MANTISSA × BASE^EXPONENT（BASE 默认 10）。"
  (times (%node mantissa)
         (sup (%node base) (%node exponent))))

(defun sci (mantissa exponent &key (base 10))
  "SCIENTIFIC 的短别名。"
  (scientific mantissa exponent :base base))

(defun angle (value &optional (unit :degree))
  "角度：默认度数（30°）；UNIT 可为 :RADIAN、:GRADIAN 或单位字符串。"
  (let ((unit (case unit
                (:degree :degree)
                (:radian "rad")
                (:gradian "gon")
                (t unit))))
    (if (eq unit :degree)
        (%seq (%node value) (var "°"))
        (quantity value unit))))

(defun ang (value &optional (unit :degree))
  "ANGLE 的短别名。"
  (angle value unit))

;;; ---------------------------------------------------------------------------
;;; 命令表：名字、参数表、说明（补全菜单/模板/文档共用）
;;; ---------------------------------------------------------------------------

(defparameter *units-commands*
  '(("quantity"   (value &optional unit &key error) "物理量（数值/节点 + 可选单位与误差）")
    ("unit"       (string)                           "单位：解析 \"m/s^2\" 为直立单位原子")
    ("uncertain"  (value error &optional unit)       "带误差的量")
    ("unc"        (value error &optional unit)       "UNCERTAIN 的短别名")
    ("scientific" (mantissa exponent &key base)      "科学计数法")
    ("sci"        (mantissa exponent &key base)      "SCIENTIFIC 的短别名")
    ("angle"      (value &optional unit)             "角度（默认度数）")
    ("ang"        (value &optional unit)             "ANGLE 的短别名"))
  "单位命令：(名字 参数表 说明)。参数表只是给补全/文档看的形状说明。")

(defun units-command-names ()
  "单位命令名（补全菜单用）。"
  (mapcar #'first *units-commands*))

(defun units-command-p (name)
  (and (assoc name *units-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器（.eikon）
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *units-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.units))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.units
        :documentation (format nil "units：~a" (third entry))))))
