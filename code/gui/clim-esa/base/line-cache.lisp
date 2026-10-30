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
   ;; BUFFER-CHANGE-GENERATION as of the last SCAVENGE.  A whole-buffer rewrite
   ;; bumps the buffer's generation without touching per-line timestamps, so a
   ;; difference here means "throw the cache away and rebuild".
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

;;; The update protocol reports lines that are modified, created or synced.  It
;;; does not report a line that disappears at the end of the buffer: when the
;;; last line is joined away cluffer ends the traversal in the :MODIFY state
;;; (no final SYNC), and CREATE never prunes.  The ENTRY of that line therefore
;;; stays in SUFFIX forever, PREFIX + SUFFIX overcounts the buffer, and the view
;;; draws the stale line again (measured: 3 lines, join the last one, buffer 2
;;; but cache 3).
;;;
;;; The invariant is that PREFIX covers lines [0, P) and SUFFIX covers
;;; [P, BUFFER-LINE-COUNT).  PREFIX is ordered highest line first and SUFFIX
;;; lowest line first, so the stale entries - which are always the highest line
;;; numbers - are at the FRONT of PREFIX and the TAIL of SUFFIX.
(defun trim-cache-to-buffer (analyzer buffer)
  "Drop the entries of lines BUFFER no longer has, restoring PREFIX/SUFFIX."
  (let* ((buffer-line-count (eikonal.cluffer:line-count buffer))
         (prefix (line-prefix analyzer))
         (suffix (line-suffix analyzer))
         (prefix-length (list-size prefix))
         (kept-prefix (min prefix-length buffer-line-count))
         ;; SUFFIX need not be full: the cache may have scanned only the
         ;; leading part (e.g. the buffer was replaced wholesale between two
         ;; SCAVENGEs and an intervening redisplay only saw the old first 99
         ;; lines). Taking SUBSEQ from "how many lines the buffer is short"
         ;; would run past the end; clamp by SUFFIX's own length first.
         (kept-suffix (min (max 0 (- buffer-line-count kept-prefix))
                           (length suffix))))
    ;; Keep the KEPT-PREFIX lowest lines of PREFIX (its tail), and relabel them
    ;; so that LIST-SIZE is again the entry's position from the top of the
    ;; buffer - ADJUST-PREFIX-AND-SUFFIX compares that number with a line index.
    (let ((new-prefix (if (zerop kept-prefix)
                          nil
                          (nthcdr (- prefix-length kept-prefix) prefix))))
      (loop for entry in new-prefix
            for n from kept-prefix downto 1
            do (setf (list-size entry) n))
      (setf (line-prefix analyzer) new-prefix))
    ;; Keep the KEPT-SUFFIX lowest lines of SUFFIX (its front).  A suffix entry's
    ;; LIST-SIZE is the count of the suffix as of the push that added it, so the
    ;; front entry carries the total count - LINE-COUNT reads exactly that slot.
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
  ;; A direct whole-buffer writer (the chat transcript mirror) does not go
  ;; through the per-line timestamps; the generation tells us to start over.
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
          ;; UPDATE reports only the changes it saw; if the buffer was replaced
          ;; wholesale while the cache was still midway (the last redisplay
          ;; only scanned up to line 99), the two no longer line up. When they
          ;; don't, start over: resetting the time stamp to NIL makes UPDATE
          ;; treat every line as a CREATE.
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
