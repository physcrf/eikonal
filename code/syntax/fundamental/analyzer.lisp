;;; 基础语法分析器的实现：ENTRY 表示一行及其内容，ANALYZER 用
;;; prefix/suffix 两个 ENTRY 列表保存已扫描的行；SCAVENGE 依据
;;; Cluffer 缓冲区的更新（sync/skip/modify/create）重建这两个列表。
(cl:in-package #:eikonal.syntax.fundamental)

(defgeneric list-length (list-or-entry)
  (:method ((list null))
    0)
  (:method ((list cons))
    (list-length (first list))))

(defclass entry ()
  (;; This slot contains the Cluffer line object so that we can
   ;; find it when we process a SYNC operation.
   (%line :initarg :line :reader line)
   ;; This slot contains the contents of the line as it was when we
   ;; last updated the analyzer.
   (%contents :initarg  :contents
              ;; Cluffer does not return a string, but a simple
              ;; vector.  So it is not going to work to have a :TYPE
              ;; STRING here.  There are several ways to handle this
              ;; problem.  First, we have to decide whether Eikonal
              ;; should be able to handle items that are not
              ;; characters.  If we decide that the answer is "no", we
              ;; can either have Cluffer coerce to STRING when every
              ;; item in a line is a character, or we can coerce here.
              ;; :type     string
              :accessor contents)
   ;; This slot contains the number of entries in the list (prefix or
   ;; suffix) that this entry is a member of.
   (%list-length :initarg list-length :accessor list-length)))

(defmethod print-object ((object entry) stream)
  (print-unreadable-object (object stream)
    (format stream "list-length ~a contents ~s"
            (list-length object)
            (contents object))))

(defclass analyzer (base:analyzer)
  ((%prefix :initform () :accessor prefix)
   (%suffix :initform () :accessor suffix)
   (%time-stamp :initform nil :accessor time-stamp)
   ;; BUFFER-CHANGE-GENERATION as of the last SCAVENGE.  A whole-buffer rewrite
   ;; bumps the buffer's generation without touching per-line timestamps, so a
   ;; difference here means "throw the cache away and rebuild".
   (%generation :initform nil :accessor generation)))

(defgeneric push-to-prefix (analyzer entry)
  (:method ((analyzer analyzer) (entry entry))
    (with-accessors ((prefix prefix)) analyzer
      (setf (list-length entry)
            (1+ (list-length prefix)))
      (push entry prefix))))

(defgeneric pop-from-prefix (analyzer)
  (:method ((analyzer analyzer))
    (with-accessors ((prefix prefix)) analyzer
      (assert (not (null prefix)))
      (pop prefix))))

(defgeneric push-to-suffix (analyzer entry)
  (:method ((analyzer analyzer) (entry entry))
    (with-accessors ((suffix suffix)) analyzer
      (setf (list-length entry)
            (1+ (list-length suffix)))
      (push entry suffix))))

(defgeneric pop-from-suffix (analyzer)
  (:method ((analyzer analyzer))
    (with-accessors ((suffix suffix)) analyzer
      (assert (not (null suffix)))
      (pop suffix))))

(defgeneric prefix-to-suffix (analyzer)
  (:method ((analyzer analyzer))
    (push-to-suffix analyzer (pop-from-prefix analyzer))))

(defgeneric suffix-to-prefix (analyzer)
  (:method ((analyzer analyzer))
    (push-to-prefix analyzer (pop-from-suffix analyzer))))

(defun adjust-prefix-and-suffix (analyzer line-number)
  (with-accessors ((prefix prefix) (suffix suffix)) analyzer
    (loop until (<= (list-length prefix) line-number)
          do (prefix-to-suffix analyzer))
    (loop until (>= (list-length prefix) line-number)
          do (suffix-to-prefix analyzer))))

;;; The update protocol reports lines that are modified, created or synced.  It
;;; does not report a line that disappears at the end of the buffer: when the
;;; last line is joined away cluffer ends the traversal in the :MODIFY state
;;; (no final SYNC), and CREATE never prunes.  The ENTRY of that line therefore
;;; stays in SUFFIX forever, PREFIX + SUFFIX overcounts the buffer, and the view
;;; draws the stale line again (measured: 3 lines, join the last one, buffer 2
;;; but analyzer 3).
;;;
;;; The invariant is that PREFIX covers lines [0, P) and SUFFIX covers
;;; [P, BUFFER-LINE-COUNT).  PREFIX is ordered highest line first and SUFFIX
;;; lowest line first, so the stale entries - which are always the highest line
;;; numbers - are at the FRONT of PREFIX and the TAIL of SUFFIX.
(defun trim-analyzer-to-buffer (analyzer buffer)
  "Drop the entries of lines BUFFER no longer has, restoring PREFIX/SUFFIX."
  (let* ((buffer-line-count (eikonal.cluffer:line-count buffer))
         (prefix (prefix analyzer))
         (suffix (suffix analyzer))
         (prefix-length (list-length prefix))
         (kept-prefix (min prefix-length buffer-line-count))
         ;; SUFFIX 不一定是满的：分析器可能只扫过前面一段（例如缓冲区在两次
         ;; SCAVENGE 之间被整段换掉，中间又有一次重画只看到旧的前 99 行）。按
         ;; 「缓冲区还差多少行」去 SUBSEQ 会直接越界；先按 SUFFIX 自己的长度夹住。
         (kept-suffix (min (max 0 (- buffer-line-count kept-prefix))
                           (length suffix))))
    ;; Keep the KEPT-PREFIX lowest lines of PREFIX (its tail), and relabel them
    ;; so that LIST-LENGTH is again the entry's position from the top of the
    ;; buffer - ADJUST-PREFIX-AND-SUFFIX compares that number with a line index.
    (let ((new-prefix (if (zerop kept-prefix)
                          nil
                          (nthcdr (- prefix-length kept-prefix) prefix))))
      (loop for entry in new-prefix
            for n from kept-prefix downto 1
            do (setf (list-length entry) n))
      (setf (prefix analyzer) new-prefix))
    ;; Keep the KEPT-SUFFIX lowest lines of SUFFIX (its front).  A suffix entry's
    ;; LIST-LENGTH is the count of the suffix as of the push that added it, so the
    ;; front entry carries the total count - LINE-COUNT reads exactly that slot.
    (let ((new-suffix (if (or (null suffix) (zerop kept-suffix))
                          nil
                          (subseq suffix 0 kept-suffix))))
      (loop for entry in new-suffix
            for n from kept-suffix downto 1
            do (setf (list-length entry) n))
      (setf (suffix analyzer) new-suffix)))
  analyzer)

(defun analyzer-line-count (analyzer)
  "How many lines the analyzer currently believes the buffer has."
  (with-accessors ((prefix prefix) (suffix suffix)) analyzer
    (+ (if (null prefix) 0 (list-length (first prefix)))
       (if (null suffix) 0 (list-length (first suffix))))))

(defun reset-analyzer (analyzer)
  "Forget every scanned line, so the next SCAVENGE rebuilds from line 0."
  (setf (prefix analyzer) nil
        (suffix analyzer) nil
        (time-stamp analyzer) nil)
  analyzer)

(defun scavenge (analyzer buffer &optional (retry-p t))
  ;; A direct whole-buffer writer (the chat transcript mirror) does not go
  ;; through the per-line timestamps; the generation tells us to start over.
  (unless (eql (generation analyzer) (base:buffer-change-generation buffer))
    (reset-analyzer analyzer)
    (setf (generation analyzer) (base:buffer-change-generation buffer)))
  (let ((line-counter 0))
    (with-accessors ((prefix prefix) (suffix suffix)) analyzer
      (flet ((remove-deleted-lines (line)
               (loop for first = (first suffix)
                     until (eq line (line first))
                     do (pop-from-suffix analyzer))))
        (flet ((skip (count)
                 (incf line-counter count))
               (modify (line)
                 (adjust-prefix-and-suffix analyzer line-counter)
                 (remove-deleted-lines line)
                 (setf (contents (first suffix))
                       (eikonal.cluffer:items line))
                 (suffix-to-prefix analyzer)
                 (incf line-counter))
               (create (line)
                 (adjust-prefix-and-suffix analyzer line-counter)
                 (let ((temp (make-instance 'entry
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
          (trim-analyzer-to-buffer analyzer buffer)
          ;; UPDATE 只报它看见的变化；如果缓冲区被整段换掉、而分析器还停在中途
          ;; （上一次重画只扫到第 99 行），两边就会对不上。对不上就从头再来一遍：
          ;; 时间戳清成 NIL 会让 UPDATE 把每一行都当作 CREATE。
          (when (and retry-p
                     (/= (analyzer-line-count analyzer)
                         (eikonal.cluffer:line-count buffer)))
            (reset-analyzer analyzer)
            (scavenge analyzer buffer nil))))))
  analyzer)
