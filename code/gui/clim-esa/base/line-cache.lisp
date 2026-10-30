;;; 行缓存（LINE-CACHE）：纯文本 view 的分析器。
;;;
;;; 一个 ENTRY 是一行（Cluffer 的行对象 + 上次见到的内容），缓存把已经扫过的行分成
;;; PREFIX（[0, P)）与 SUFFIX（[P, 行数)）两段，SCAVENGE 按 Cluffer 的增量更新
;;; （sync/skip/modify/create）维护它们。
;;;
;;; 这份实现原来在独立系统 `EIKONAL.SYNTAX.FUNDAMENTAL` 里。它没有任何「语法」可言
;;; ——只是把行内容缓存起来给 view 用——所以 T8 把它并入 base：纯文本 view、模式与
;;; 以后的只读源码视图共用这一份行缓存，不再多一个包与一条依赖边。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 条目与缓存
;;; ---------------------------------------------------------------------------

(defgeneric list-size (list-or-entry)
  (:documentation "ENTRY 在它所在的那段（PREFIX/SUFFIX）里的行数；列表取第一个条目的。")
  (:method ((list null))
    0)
  (:method ((list cons))
    (list-size (first list))))

(defclass line-entry ()
  (;; Cluffer 的行对象，SYNC 时用它认行。
   (%line :initarg :line :reader line)
   ;; 上次更新时这一行的内容。Cluffer 给的是简单向量而不是字符串，所以这里不声明
   ;; :TYPE STRING。
   (%contents :initarg :contents :accessor line-contents)
   ;; 这个条目所在的那段列表有多长（读 LINE-COUNT 就是读它）。
   (%list-size :initarg :list-size :accessor list-size)))

(defmethod print-object ((object line-entry) stream)
  (print-unreadable-object (object stream)
    (format stream "list-size ~a contents ~s"
            (list-size object)
            (line-contents object))))

(defclass line-cache (base:analyzer)
  ((%prefix :initform () :accessor line-prefix)
   (%suffix :initform () :accessor line-suffix)
   (%time-stamp :initform nil :accessor time-stamp)
   ;; 上次 SCAVENGE 时的 BUFFER-CHANGE-GENERATION。整缓冲区重写会抬高这一代、
   ;; 却不动每行的时间戳，所以这里对不上就意味着「缓存作废、从头重建」。
   (%generation :initform nil :accessor generation)))

(defgeneric push-to-prefix (analyzer entry)
  (:method ((analyzer line-cache) (entry line-entry))
    (with-accessors ((prefix line-prefix)) analyzer
      (setf (list-size entry)
            (1+ (list-size prefix)))
      (push entry prefix))))

(defgeneric pop-from-prefix (analyzer)
  (:method ((analyzer line-cache))
    (with-accessors ((prefix line-prefix)) analyzer
      (assert (not (null prefix)))
      (pop prefix))))

(defgeneric push-to-suffix (analyzer entry)
  (:method ((analyzer line-cache) (entry line-entry))
    (with-accessors ((suffix line-suffix)) analyzer
      (setf (list-size entry)
            (1+ (list-size suffix)))
      (push entry suffix))))

(defgeneric pop-from-suffix (analyzer)
  (:method ((analyzer line-cache))
    (with-accessors ((suffix line-suffix)) analyzer
      (assert (not (null suffix)))
      (pop suffix))))

(defgeneric prefix-to-suffix (analyzer)
  (:method ((analyzer line-cache))
    (push-to-suffix analyzer (pop-from-prefix analyzer))))

(defgeneric suffix-to-prefix (analyzer)
  (:method ((analyzer line-cache))
    (push-to-prefix analyzer (pop-from-suffix analyzer))))

(defun adjust-prefix-and-suffix (analyzer line-number)
  (with-accessors ((prefix line-prefix) (suffix line-suffix)) analyzer
    (loop until (<= (list-size prefix) line-number)
          do (prefix-to-suffix analyzer))
    (loop until (>= (list-size prefix) line-number)
          do (suffix-to-prefix analyzer))))

;;; 更新协议报告被改、被建、被同步的行，但**不报告**从缓冲区末尾消失的那一行：
;;; 最后一行被并掉时 Cluffer 在 :MODIFY 状态就结束了遍历（没有收尾的 SYNC），
;;; CREATE 也从不清扫。那一行的 ENTRY 于是永远留在 SUFFIX 里，PREFIX + SUFFIX 比
;;; 缓冲区多算一行，view 把陈旧的行又画一遍（实测：3 行，并掉最后一行，缓冲区 2
;;; 行而缓存 3 行）。
;;;
;;; 不变量是：PREFIX 覆盖 [0, P)，SUFFIX 覆盖 [P, 行数)。PREFIX 高位在前、SUFFIX
;;; 低位在前，所以陈旧的条目（总是行号最高的那些）在 PREFIX 的**头**和 SUFFIX 的
;;; **尾**。
(defun trim-cache-to-buffer (analyzer buffer)
  "Drop the entries of lines BUFFER no longer has, restoring PREFIX/SUFFIX."
  (let* ((buffer-line-count (eikonal.cluffer:line-count buffer))
         (prefix (line-prefix analyzer))
         (suffix (line-suffix analyzer))
         (prefix-length (list-size prefix))
         (kept-prefix (min prefix-length buffer-line-count))
         ;; SUFFIX 不一定完整：缓存可能只扫过前面一段（两次 SCAVENGE 之间缓冲区被
         ;; 整体换掉，而中间那次重画只看到旧的前 99 行）。直接按「缓冲区短了多少行」
         ;; 去取 SUBSEQ 会越界，所以先按 SUFFIX 自己的长度夹一下。
         (kept-suffix (min (max 0 (- buffer-line-count kept-prefix))
                           (length suffix))))
    ;; 留下 PREFIX 里最低的 KEPT-PREFIX 行（它的尾巴），并重编号，让 LIST-SIZE
    ;; 重新等于该条目在缓冲区里的行号 —— ADJUST-PREFIX-AND-SUFFIX 拿它和行下标比。
    (let ((new-prefix (if (zerop kept-prefix)
                          nil
                          (nthcdr (- prefix-length kept-prefix) prefix))))
      (loop for entry in new-prefix
            for n from kept-prefix downto 1
            do (setf (list-size entry) n))
      (setf (line-prefix analyzer) new-prefix))
    ;; 留下 SUFFIX 里最低的 KEPT-SUFFIX 行（它的头部）。SUFFIX 条目的 LIST-SIZE
    ;; 是它入列时那段列表的长度，所以头部条目正好带着总数 —— 行数就是读那个槽。
    (let ((new-suffix (if (or (null suffix) (zerop kept-suffix))
                          nil
                          (subseq suffix 0 kept-suffix))))
      (loop for entry in new-suffix
            for n from kept-suffix downto 1
            do (setf (list-size entry) n))
      (setf (line-suffix analyzer) new-suffix)))
  analyzer)

(defun cache-line-count (analyzer)
  "How many lines the cache currently believes the buffer has."
  (with-accessors ((prefix line-prefix) (suffix line-suffix)) analyzer
    (+ (if (null prefix) 0 (list-size (first prefix)))
       (if (null suffix) 0 (list-size (first suffix))))))

(defun reset-cache (analyzer)
  "Forget every scanned line, so the next SCAVENGE rebuilds from line 0."
  (setf (line-prefix analyzer) nil
        (line-suffix analyzer) nil
        (time-stamp analyzer) nil)
  analyzer)

(defun scavenge (analyzer buffer &optional (retry-p t))
  ;; 整缓冲区直写（聊天转录的镜像缓冲区）不走每行时间戳；那一代对不上就从头来。
  (unless (eql (generation analyzer) (base:buffer-change-generation buffer))
    (reset-cache analyzer)
    (setf (generation analyzer) (base:buffer-change-generation buffer)))
  (let ((line-counter 0))
    (with-accessors ((prefix line-prefix) (suffix line-suffix)) analyzer
      (flet ((remove-deleted-lines (line)
               (loop for first = (first suffix)
                     until (eq line (line first))
                     do (pop-from-suffix analyzer))))
        (flet ((skip (count)
                 (incf line-counter count))
               (modify (line)
                 (adjust-prefix-and-suffix analyzer line-counter)
                 (remove-deleted-lines line)
                 (setf (line-contents (first suffix))
                       (eikonal.cluffer:items line))
                 (suffix-to-prefix analyzer)
                 (incf line-counter))
               (create (line)
                 (adjust-prefix-and-suffix analyzer line-counter)
                 (let ((temp (make-instance 'line-entry
                               :line line
                               :contents (eikonal.cluffer:items line))))
                   (push-to-prefix analyzer temp))
                 (incf line-counter))
               (sync (line)
                 (adjust-prefix-and-suffix analyzer line-counter)
                 (remove-deleted-lines line)
                 (suffix-to-prefix analyzer)
                 (incf line-counter)))
          (setf (time-stamp analyzer)
                (eikonal.cluffer:update buffer
                                (time-stamp analyzer)
                                #'sync #'skip #'modify #'create))
          (trim-cache-to-buffer analyzer buffer)
          ;; UPDATE 只报告它看见的改动；如果缓存还停在半途时缓冲区被整体换掉
          ;; （上一次重画只扫到第 99 行），两边就对不上了。对不上就重来：把时间戳
          ;; 清成 NIL，UPDATE 会把每一行都当成 CREATE。
          (when (and retry-p
                     (/= (cache-line-count analyzer)
                         (eikonal.cluffer:line-count buffer)))
            (reset-cache analyzer)
            (scavenge analyzer buffer nil))))))
  analyzer)

;;; ---------------------------------------------------------------------------
;;; 视图：按缓冲区的模式建行缓存
;;; ---------------------------------------------------------------------------

(defgeneric make-mode-analyzer (mode buffer)
  (:documentation "给 BUFFER 造行缓存；MODE 是它的模式（可能 NIL）。

默认：模式声明了 `BASE:MODE-ANALYZER-CLASS` 就用它，否则用基础 `LINE-CACHE`。
需要按缓冲区初始化自己的解析状态就特化这个方法（或声明一个分析器类）。"))

(defmethod make-mode-analyzer ((mode base:mode) buffer)
  (let ((class (base:mode-analyzer-class mode)))
    (if class
        (make-instance class :buffer buffer)
        (make-instance 'line-cache :buffer buffer))))

(defmethod make-mode-analyzer ((mode null) buffer)
  (make-instance 'line-cache :buffer buffer))

(defclass line-cache-view (base:view) ())

(defmethod initialize-instance :after ((instance line-cache-view) &key buffer)
  (let ((analyzer (make-mode-analyzer (and buffer (base:buffer-mode buffer))
                                      buffer)))
    (reinitialize-instance instance :analyzer analyzer)))

(defmethod base:view-name ((view line-cache-view))
  "fundamental")
