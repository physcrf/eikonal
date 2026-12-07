;;; `.eikon` 的 `(pagedata …)` 段（PF1.2）：机器生成的 payload。
;;;
;;;   (pagedata
;;;     (spectrum-png :png "iVBORw0KGgoAAAANSUhEUgAA…")
;;;     (spectrum-bin :png #(137 80 78 71 …)))
;;;
;;; 读端两种编码都认：base64 字符串（写端唯一产出的编码）与十进制字节向量
;;; （手写/调试/旧页面）。`(data-ref NAME)` 在值位置取回字节向量；它和
;;; `(definition NAME)` 共用一张名字表，重名报 PAGE-DEFINITION-CONFLICT。
;;;
;;; 去重与写端在 PF1.4 的引用识别里；这里只做读与求值。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-data-missing (page-error)
  ((name :initarg :name :initform nil
         :reader page-data-missing-name))
  (:report (lambda (condition stream)
             (format stream "页面 pagedata 里没有叫 ~a 的 payload。"
                     (page-data-missing-name condition)))))

;;; ---------------------------------------------------------------------------
;;; base64
;;; ---------------------------------------------------------------------------

(defun %base64-value (character)
  (cond ((char<= #\A character #\Z) (- (char-code character) (char-code #\A)))
        ((char<= #\a character #\z) (+ 26 (- (char-code character) (char-code #\a))))
        ((char<= #\0 character #\9) (+ 52 (- (char-code character) (char-code #\0))))
        ((char= character #\+) 62)
        ((char= character #\/) 63)
        ((char= character #\=) :padding)
        (t nil)))

(defun base64-decode (string)
  "标准 base64（含 `=` padding）-> `(unsigned-byte 8)` 向量；坏字符报页面错误。"
  (let ((bytes '())
        (bits 0)
        (bit-count 0))
    (loop for character across string
          for value = (%base64-value character)
          do (cond
               ((null value)
                (unless (member character '(#\Space #\Tab #\Newline #\Return)
                                :test #'char=)
                  (error 'page-form-error
                         :form (format nil "base64 payload 里有非法字符 ~s" character))))
               ((eq value :padding)
                (loop-finish))
               (t
                (setf bits (logior (ash bits 6) value)
                      bit-count (+ bit-count 6))
                (when (>= bit-count 8)
                  (decf bit-count 8)
                  (push (ldb (byte 8 bit-count) bits) bytes)))))
    (coerce (nreverse bytes) '(vector (unsigned-byte 8)))))

;;; ---------------------------------------------------------------------------
;;; 表与引用
;;; ---------------------------------------------------------------------------

(defvar *page-pagedata* (make-hash-table :test #'eq)
  "当前页面的 pagedata 表：名字符号 -> (FORMAT . OCTETS)。")

(defun page-data-payload (value)
  "把 pagedata 的 PAYLOAD（字符串或向量）化成 octet 向量。"
  (cond
    ((stringp value) (base64-decode value))
    ((vectorp value)
     (let ((bytes (make-array (length value) :element-type '(unsigned-byte 8))))
       (loop for index below (length value)
             for item = (aref value index)
             do (unless (and (integerp item) (<= 0 item 255))
                  (error 'page-form-error
                         :form (format nil "字节向量里有非 0..255 的值：~s" item)))
                (setf (aref bytes index) item))
       bytes))
    (t (error 'page-form-error
              :form (format nil "pagedata payload 不是字符串或字节向量：~s" value)))))

(defun data-ref (name)
  "页面操作符：取 payload NAME 的一个字节向量拷贝；没有就发 PAGE-DATA-MISSING。"
  (multiple-value-bind (value found-p)
      (gethash name *page-pagedata*)
    (unless found-p
      (error 'page-data-missing :name name))
    (copy-seq (cdr value))))

(eval-when (:load-toplevel :execute)
  (define-page-operator 'data-ref :provider :core
                        :documentation "取 pagedata 某个名字的字节拷贝。"))

;;; ---------------------------------------------------------------------------
;;; 读段
;;; ---------------------------------------------------------------------------

(defun eval-page-pagedata (form)
  "求值 `(pagedata (NAME :FORMAT PAYLOAD)…)`；与 definitions 重名报冲突。"
  (unless (and (consp form) (eq (first form) 'pagedata))
    (error 'page-form-error :form form))
  (dolist (entry (rest form))
    (unless (and (consp entry) (symbolp (first entry))
                 (keywordp (second entry)) (= 3 (length entry)))
      (error 'page-form-error :form entry))
    (let ((name (first entry)))
      (when (or (nth-value 1 (gethash name *page-pagedata*))
                (nth-value 1 (gethash name *page-definitions*)))
        (error 'page-definition-conflict :name name))
      (setf (gethash name *page-pagedata*)
            (cons (second entry) (page-data-payload (third entry))))))
  (values))
