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
;;; PF1.7：条目可带 `:COMPRESSION :ZLIB`（zlib/RFC 1950，和 PDF 的
;;; `/FlateDecode` 同一个信封）。PAYLOAD 先是 zlib 字节，再按上面的两种编码进
;;; 文件；不写这个键就是旧格式。读端只看条目里的声明，不看写端策略。
;;;
;;; 去重与写端在 PF1.4 的引用识别里；这里只做读、求值与 payload 编码。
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

(define-condition page-data-corrupt (page-form-error)
  ((name :initarg :name :initform nil
         :reader page-data-corrupt-name)
   (cause :initarg :cause :initform nil
          :reader page-data-corrupt-cause))
  (:report (lambda (condition stream)
             (format stream "页面 pagedata 的 payload ~a 压缩数据解不开：~a"
                     (page-data-corrupt-name condition)
                     (page-data-corrupt-cause condition))))
  (:documentation "payload 声明了 :COMPRESSION，但解出来的字节不是合法压缩流。"))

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
;;; octet 向量
;;; ---------------------------------------------------------------------------

(defun %octet-vector (bytes)
  "BYTES 的 `(simple-array (unsigned-byte 8) (*))` 版本；已经是就原样返回。

SALZA2 的压缩方法声明只吃 simple octet 向量；调用方（页面读端、图片 source）
给的未必是，所以在边界上收一次，而不是让编译器的类型声明去撞。"
  (if (typep bytes '(simple-array (unsigned-byte 8) (*)))
      bytes
      (let ((copy (make-array (length bytes) :element-type '(unsigned-byte 8))))
        (loop for index below (length bytes)
              do (setf (aref copy index) (aref bytes index)))
        copy)))

;;; ---------------------------------------------------------------------------
;;; zlib（PF1.7）
;;; ---------------------------------------------------------------------------

(defun page-payload-compress (bytes)
  "把 octet 向量压成 zlib 流（RFC 1950）；写端 `:COMPRESSION :ZLIB` 用。"
  (salza2:compress-data (%octet-vector bytes) 'salza2:zlib-compressor))

(defun page-payload-decompress (bytes &optional name)
  "把 zlib 流解回 octet 向量；坏数据发 PAGE-DATA-CORRUPT（NAME 是 payload 名）。

解压失败是**数据**问题（文件坏了/被截断/不是 zlib），不是调用方写错，所以带
payload 名报页面错误，让整页读失败而不是把半截字节当图片。"
  (handler-case (chipz:decompress nil 'chipz:zlib (%octet-vector bytes))
    (error (cause)
      (error 'page-data-corrupt :name name :cause cause))))

(defparameter +page-payload-compression-min-size+ 1024
  "`:AUTO` 只压不小于这么多字节的 payload：更小的 zlib 头都省不回来。")

(defparameter +page-payload-compression-min-gain+ 1/50
  "`:AUTO` 至少省这个比例才写 `:COMPRESSION`（1/50 = 2%）。")

(defvar *page-payload-compression* :auto
  "写 `(pagedata …)` 时的压缩策略：

  NIL / :NONE  不压，写旧格式（读端照样认压缩条目）
  :AUTO        够大且确实省空间才压（默认）
  :ZLIB        一律压（小 payload 也压，可能变大）

读端不看这个变量：条目里写了 `:COMPRESSION :ZLIB` 就解压。")

(defun %encoded-page-payload (bytes)
  "按 `*PAGE-PAYLOAD-COMPRESSION*` 返回 `(VALUES PAYLOAD-BYTES COMPRESSION)`。"
  (case *page-payload-compression*
    ((nil :none) (values bytes nil))
    (:zlib (values (page-payload-compress bytes) :zlib))
    (:auto
     (if (< (length bytes) +page-payload-compression-min-size+)
         (values bytes nil)
         (let ((compressed (page-payload-compress bytes)))
           (if (<= (length compressed)
                   (floor (* (length bytes)
                             (- 1 +page-payload-compression-min-gain+))))
               (values compressed :zlib)
               (values bytes nil)))))
    (otherwise
     (error 'page-form-error
            :form (format nil "*PAGE-PAYLOAD-COMPRESSION* 只认 NIL/:NONE/:AUTO/:ZLIB，不是 ~s"
                          *page-payload-compression*)))))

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

(defun %page-pagedata-options (entry)
  "ENTRY 尾部的选项 plist；只认 `:COMPRESSION`，返回它的值。

不认识的键/值直接报页面错误：pagedata 是机器生成的段，猜错一个键比读坏一张图
更难查。"
  (let ((options (cdddr entry)))
    (unless (evenp (length options))
      (error 'page-form-error :form entry))
    (loop for (key value) on options by #'cddr
          do (unless (eq key :compression)
               (error 'page-form-error :form entry))
             (unless (member value '(nil :none :zlib) :test #'eq)
               (error 'page-form-error :form entry)))
    (getf options :compression)))

(defun eval-page-pagedata (form)
  "求值 `(pagedata (NAME :FORMAT PAYLOAD [:COMPRESSION :ZLIB])…)`，返回按文件
顺序的 `(NAME FORMAT BYTES)` 表；与 definitions 重名报冲突。"
  (unless (and (consp form) (eq (first form) 'pagedata))
    (error 'page-form-error :form form))
  (let ((ordered '()))
  (dolist (entry (rest form))
    (unless (and (consp entry) (symbolp (first entry))
                 (keywordp (second entry)) (>= (length entry) 3))
      (error 'page-form-error :form entry))
    (let ((name (first entry)))
      (when (or (nth-value 1 (gethash name *page-pagedata*))
                (nth-value 1 (gethash name *page-definitions*)))
        (error 'page-definition-conflict :name name))
      (let* ((compression (%page-pagedata-options entry))
             (bytes (page-data-payload (third entry)))
             (bytes (if (eq compression :zlib)
                        (page-payload-decompress bytes name)
                        bytes)))
        (let ((payload (cons (second entry) bytes)))
          (setf (gethash name *page-pagedata*) payload)
          (push (list name (second entry) (cdr payload)) ordered)))))
  (nreverse ordered)))


;;; ---------------------------------------------------------------------------
;;; 写端（PF1.2 写）：base64 + 去重 + 正文引用
;;; ---------------------------------------------------------------------------

(defparameter +base64-alphabet+
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(defun base64-encode (bytes)
  "`(unsigned-byte 8)` 向量 -> 标准 base64（带 `=` padding）。"
  (let ((length (length bytes)))
    (with-output-to-string (out)
      (loop for start from 0 below length by 3
            for remaining = (min 3 (- length start))
            for b0 = (aref bytes start)
            for b1 = (if (>= remaining 2) (aref bytes (1+ start)) 0)
            for b2 = (if (>= remaining 3) (aref bytes (+ start 2)) 0)
            for triple = (logior (ash b0 16) (ash b1 8) b2)
            do (write-char (char +base64-alphabet+ (ldb (byte 6 18) triple)) out)
               (write-char (char +base64-alphabet+ (ldb (byte 6 12) triple)) out)
               (if (>= remaining 2)
                   (write-char (char +base64-alphabet+ (ldb (byte 6 6) triple)) out)
                   (write-char #\= out))
               (if (>= remaining 3)
                   (write-char (char +base64-alphabet+ (ldb (byte 6 0) triple)) out)
                   (write-char #\= out))))))

(defvar *page-payload-collector* nil
  "写端动态绑定：`(FORMAT BYTES) -> (data-ref NAME) 形式或 NIL`。

`IMAGE-OBJECT` 的 MAKE-LOAD-FORM 在源是嵌入字节时问它；NIL 表示写端不收集，
照旧内联 `#(...)`。")

(defun page-payload-reference (format bytes)
  "写端钩子：把 BYTES 登记成 pagedata payload，返回 `(data-ref NAME)`；没收集给 NIL。"
  (and *page-payload-collector*
       (funcall *page-payload-collector* format (copy-seq bytes))))


(defun write-page-pagedata (stream payloads)
  "把 PAYLOADS（`(NAME FORMAT BYTES)` 列表，按出现顺序）写成 `(pagedata …)`。

写端唯一产 base64；同一份 BYTES 只写一次（由调用方的去重表保证）。PF1.7 起
按 `*PAGE-PAYLOAD-COMPRESSION*` 决定要不要在 base64 之前先 zlib 压一遍；压了
才写 `:COMPRESSION :ZLIB`，旧格式的条目一个字节都不变。"
  (when payloads
    (format stream "(pagedata~%")
    (dolist (entry payloads)
      (destructuring-bind (name format bytes) entry
        (multiple-value-bind (payload compression)
            (%encoded-page-payload bytes)
          (format stream "  (~(~a~) ~s ~s~@[ :compression :~(~a~)~])~%"
                  name format (base64-encode payload) compression))))
    (format stream ")~%")))
