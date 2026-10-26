;;; 版本与依赖约束：Emacs package.el 的 version-to-list / version< 的简化实现。
;;;
;;; 版本是点分数字，可带 alpha/beta/pre/rc/snapshot 后缀；比较时不足的段按 0 补齐，
;;; 预发布后缀编成负数，所以 1.0.0-rc1 < 1.0.0。约束写在依赖里，形如 ">=1.2.0"、
;;; "1.2.0"（精确）、">1.2"、"<=2.0"、"!=1.5"。
(cl:in-package #:eikonal.package)

(defparameter +version-pre-release-ranks+
  '(("snapshot" . -6)
    ("dev" . -7)
    ("alpha" . -5)
    ("beta" . -4)
    ("pre" . -3)
    ("rc" . -2))
  "预发布后缀的排序：越小越早。")

(defun %version-part (part)
  (cond
    ((every #'digit-char-p part)
     (parse-integer part))
    (t
     (let ((rank (assoc (string-downcase part) +version-pre-release-ranks+
                        :test #'string=)))
       (or (cdr rank) -8)))))

(defun %version-tokens (string)
  "把版本字符串切成字母数字段。"
  (let ((parts '())
        (start nil))
    (loop for index below (length string)
          for character = (char string index)
          do (if (alphanumericp character)
                 (unless start (setf start index))
                 (when start
                   (push (subseq string start index) parts)
                   (setf start nil)))
          finally (when start
                    (push (subseq string start) parts)))
    (nreverse parts)))

(defun version-to-list (version)
  "把 VERSION（字符串、整数或列表）化成用于比较的整数列表。"
  (etypecase version
    (integer (list version))
    (string (mapcar #'%version-part (%version-tokens version)))
    (list (mapcar (lambda (part)
                    (etypecase part
                      (integer part)
                      (string (%version-part part))
                      (symbol (%version-part (string part)))))
                  version))))

(defun version-list< (left right)
  "LEFT 严格早于 RIGHT 吗；不足的段按 0 补齐。"
  (let* ((left (version-to-list left))
         (right (version-to-list right))
         (length (max (length left) (length right))))
    (loop for index below length
          for one = (or (nth index left) 0)
          for two = (or (nth index right) 0)
          do (cond ((< one two) (return t))
                   ((> one two) (return nil)))
          finally (return nil))))

(defun version-list= (left right)
  (let ((left (version-to-list left))
        (right (version-to-list right))
        (length (max (length left) (length right))))
    (loop for index below length
          always (= (or (nth index left) 0)
                    (or (nth index right) 0)))))

(defun version< (left right)
  (version-list< left right))

(defun version= (left right)
  (version-list= left right))

(defun version-join (version)
  "把版本列表/字符串写回点分字符串；整数直接写。"
  (etypecase version
    (integer (princ-to-string version))
    (string version)
    (list (format nil "~{~a~^.~}" version))))

(defun normalize-version-requirement (requirement)
  "把约束化成字符串；NIL 表示不约束。"
  (cond
    ((null requirement) nil)
    ((stringp requirement) (string-trim '(#\Space #\Tab) requirement))
    ((integerp requirement) (princ-to-string requirement))
    ((and (consp requirement) (stringp (first requirement)))
     (string-trim '(#\Space #\Tab) (first requirement)))
    (t (princ-to-string requirement))))

(defun version-requirement-satisfied-p (version requirement)
  "VERSION 满足 REQUIREMENT 吗。REQUIREMENT 为 NIL/T 时永远满足。"
  (let ((requirement (normalize-version-requirement requirement)))
    (cond
      ((or (null requirement) (string-equal requirement "any")) t)
      (t
       (labels ((compare (operator target)
                  (let ((less (version< version target))
                        (equal (version= version target)))
                    (cond ((string= operator ">=") (or equal (not less)))
                          ((string= operator "<=") (or less equal))
                          ((string= operator ">") (not (or less equal)))
                          ((string= operator "<") less)
                          ((string= operator "!=") (not equal))
                          ((string= operator "=") equal)
                          (t nil)))))
         (cond
           ((and (>= (length requirement) 2)
                 (string= ">=" requirement :end1 2 :end2 2))
            (compare ">=" (subseq requirement 2)))
           ((and (>= (length requirement) 2)
                 (string= "<=" requirement :end1 2 :end2 2))
            (compare "<=" (subseq requirement 2)))
           ((and (>= (length requirement) 2)
                 (string= "!=" requirement :end1 2 :end2 2))
            (compare "!=" (subseq requirement 2)))
           ((and (>= (length requirement) 1)
                 (char= (char requirement 0) #\>))
            (compare ">" (subseq requirement 1)))
           ((and (>= (length requirement) 1)
                 (char= (char requirement 0) #\<))
            (compare "<" (subseq requirement 1)))
           ((and (>= (length requirement) 1)
                 (char= (char requirement 0) #\=))
            (compare "=" (subseq requirement 1)))
           (t
            (compare "=" requirement))))))))
