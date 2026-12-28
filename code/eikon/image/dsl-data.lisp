;;;; DD1.1: drawing DSL data declarations, readers, expressions and cache.
;;;;
;;;; The DSL parser never opens data files.  Data declarations are static values;
;;;; this file owns the reader registry, CSV/TSV readers, restricted data
;;;; expressions, and the file-stamp/content-hash cache.  Relative paths are
;;;; resolved by the caller against the drawing's runtime base directory.

(cl:in-package #:eikonal.image)

(define-condition drawing-error (error)
  ((message :initarg :message :initform "" :reader drawing-error-message))
  (:report (lambda (condition stream)
             (format stream "绘图 DSL 错误：~a" (drawing-error-message condition)))))

(defun %drawing-error (format-control &rest arguments)
  (error 'drawing-error :message (apply #'format nil format-control arguments)))

(defparameter +drawing-data-max-bytes+ (* 4 1024 1024))
(defparameter +drawing-data-max-rows+ 100000)
(defparameter +drawing-data-max-columns+ 1024)
(defparameter +drawing-data-max-cell-length+ 65536)
(defparameter +drawing-data-max-expression-depth+ 64)
(defparameter +drawing-data-max-declarations+ 64)

(defun %drawing-data-format-key (format)
  (if (keywordp format)
      format
      (intern (string-upcase (string format)) :keyword)))

(defun %drawing-data-id-key (id)
  (if (keywordp id)
      id
      (intern (string-upcase (string id)) :keyword)))

(defun %drawing-data-boolean-symbol-p (symbol)
  (and (symbolp symbol)
       (member (string-upcase (symbol-name symbol)) '("T" "NIL") :test #'string=)))

(defun %drawing-data-boolean (value where)
  (cond
    ((eq value t) t)
    ((eq value nil) nil)
    ((%drawing-data-boolean-symbol-p value)
     (string= (string-upcase (symbol-name value)) "T"))
    (t (%drawing-error "~a 必须是 t 或 nil，得到 ~s" where value))))

(defstruct drawing-data-declaration
  (id nil :type symbol)
  (path "" :type string)
  (format :csv :type keyword)
  (options '() :type list))

(defstruct drawing-data-row
  columns
  (values #()))
(defstruct drawing-data
  columns
  rows)

(defun drawing-data-cell (row key)
  "ROW's field for KEY (column name, symbol/keyword, or integer index)."
  (unless (drawing-data-row-p row)
    (%drawing-error "cell 的第一个参数必须是数据行，得到 ~s" row))
  (let* ((columns (drawing-data-row-columns row))
         (values (drawing-data-row-values row))
         (index
           (cond
             ((integerp key) key)
             ((or (stringp key) (symbolp key) (characterp key))
              (position (if (characterp key) (string key) (string key))
                        columns :test #'string-equal))
             (t nil))))
    (unless (and (integerp index) (<= 0 index) (< index (length values)))
      (%drawing-error "数据行没有字段 ~s" key))
    (aref values index)))

;;; ---------------------------------------------------------------------------
;;; Reader registry
;;; ---------------------------------------------------------------------------

(defvar *drawing-data-readers* (make-hash-table :test #'eq)
  "format keyword -> function (TEXT OPTIONS) -> DRAWING-DATA.")

(defun register-drawing-data-reader (format function)
  "Register FUNCTION as the reader for data format FORMAT.

FUNCTION receives the complete file text and the static :options plist and must
return a DRAWING-DATA value.  Readers do no file I/O themselves."
  (check-type function function)
  (setf (gethash (%drawing-data-format-key format) *drawing-data-readers*)
        function)
  function)

(defun unregister-drawing-data-reader (format)
  (let ((key (%drawing-data-format-key format)))
    (prog1 (not (null (gethash key *drawing-data-readers*)))
      (remhash key *drawing-data-readers*))))

(defun find-drawing-data-reader (format)
  (gethash (%drawing-data-format-key format) *drawing-data-readers*))

;;; ---------------------------------------------------------------------------
;;; CSV/TSV readers
;;; ---------------------------------------------------------------------------

(defun %drawing-trim-cell (text)
  (string-trim '(#\Space #\Tab #\Newline #\Return) text))

(defun %drawing-parse-real (text where)
  (let* ((trimmed (%drawing-trim-cell text))
         (*read-eval* nil)
         (*package* (find-package "EIKONAL.IMAGE.DSL-READER")))
    (when (zerop (length trimmed))
      (%drawing-error "~a 不是数字：空字符串" where))
    (handler-case
        (multiple-value-bind (value position)
            (read-from-string trimmed)
          (unless (and (realp value) (= position (length trimmed)))
            (%drawing-error "~a 不是数字：~s" where text))
          value)
      (drawing-error (condition) (error condition))
      (error () (%drawing-error "~a 不是数字：~s" where text)))))

(defun %drawing-parse-integer (text where)
  (let ((trimmed (%drawing-trim-cell text)))
    (handler-case
        (parse-integer trimmed)
      (error () (%drawing-error "~a 不是整数：~s" where text)))))

(defun %drawing-parse-delimited-text (text separator)
  "Parse TEXT into raw rows of strings; quoted fields may contain separators and
newlines.  The parser is deliberately small and does not execute anything."
  (when (and (plusp (length text))
             (char= (char text 0) #\uFEFF))
    (setf text (subseq text 1)))
  (let ((length (length text))
        (index 0)
        (rows '())
        (row '())
        (field (make-string-output-stream))
        (in-quotes nil)
        (after-quote nil)
        (fresh-field t))
    (labels ((push-field ()
               (push (get-output-stream-string field) row)
               (setf field (make-string-output-stream)
                     fresh-field t
                     after-quote nil))
             (push-row ()
               (when row
                 (push (nreverse row) rows)
                 (setf row nil)))
             (skip-newline (character)
               (incf index)
               (when (and (char= character #\Return)
                          (< index length)
                          (char= (char text index) #\Newline))
                 (incf index))))
      (loop while (< index length)
            for character = (char text index)
            do (cond
                 (in-quotes
                  (if (char= character #\")
                      (if (and (< (1+ index) length)
                               (char= (char text (1+ index)) #\"))
                          (progn
                            (write-char #\" field)
                            (incf index 2))
                          (progn
                            (setf in-quotes nil
                                  after-quote t)
                            (incf index)))
                      (progn
                        (write-char character field)
                        (incf index))))
                 (after-quote
                  (cond
                    ((char= character separator)
                     (push-field)
                     (incf index))
                    ((member character '(#\Newline #\Return))
                     (push-field)
                     (push-row)
                     (skip-newline character))
                    (t
                     (%drawing-error "引号字段后出现多余字符 ~s" character))))
                 (t
                  (cond
                    ((char= character separator)
                     (push-field)
                     (incf index))
                    ((member character '(#\Newline #\Return))
                     (push-field)
                     (push-row)
                     (skip-newline character))
                    ((and (char= character #\")
                          fresh-field)
                     (setf in-quotes t
                           fresh-field nil)
                     (incf index))
                    (t
                     (write-char character field)
                     (setf fresh-field nil)
                     (incf index))))))
      (when in-quotes
        (%drawing-error "引号字段没有闭合"))
      (when (or after-quote (not fresh-field) row)
        (push-field)
        (push-row))
      (nreverse rows))))

(defun %drawing-type-from-key (key type)
  (let ((normalized
          (cond
            ((keywordp type) type)
            ((symbolp type) (intern (string-upcase (symbol-name type)) :keyword))
            ((stringp type) (intern (string-upcase type) :keyword))
            (t type))))
    (unless (member normalized '(:string :number :integer) :test #'eq)
      (%drawing-error "列 ~s 的类型不支持：~s" key type))
    normalized))

(defun %drawing-type-index (key columns)
  (cond
    ((integerp key)
     (unless (<= 0 key (1- (length columns)))
       (%drawing-error "类型列下标越界：~s" key))
     key)
    ((or (stringp key) (symbolp key) (characterp key))
     (let ((position (position (if (characterp key) (string key) (string key))
                               columns :test #'string-equal)))
       (unless position
         (%drawing-error "类型声明引用了不存在的列：~s" key))
       position))
    (t (%drawing-error "类型列必须是列名或下标：~s" key))))

(defun %drawing-parse-csv-options (options columns)
  (unless (or (null options) (listp options))
    (%drawing-error ":options 必须是 plist"))
  (when (oddp (length options))
    (%drawing-error ":options 必须是 plist"))
  (loop for (key value) on options by #'cddr
        unless (member key '(:header :types) :test #'eq)
          do (%drawing-error "CSV/TSV 不接受选项 ~s" key))
  (let* ((header (%drawing-data-boolean (getf options :header t) ":header"))
         (types (getf options :types nil))
         (type-vector (make-array (length columns) :initial-element :string))
         (seen (make-hash-table :test #'eql)))
    (when (and types (not (listp types)))
      (%drawing-error ":types 必须是 ((列 类型) ...) 形式"))
    (dolist (entry types)
      (unless (and (consp entry)
                   (consp (cdr entry))
                   (null (cddr entry)))
        (%drawing-error ":types 每项必须是 (列 类型)，得到 ~s" entry))
      (let* ((column (%drawing-type-index (first entry) columns))
             (type (%drawing-type-from-key (first entry) (second entry))))
        (when (gethash column seen)
          (%drawing-error "列 ~s 的类型重复声明" (first entry)))
        (setf (gethash column seen) t
              (aref type-vector column) type)))
    type-vector))

(defun %drawing-convert-cell (text type where)
  (when (> (length text) +drawing-data-max-cell-length+)
    (%drawing-error "~a 超过单元格长度上限" where))
  (case type
    (:string text)
    (:number (%drawing-parse-real text where))
    (:integer (%drawing-parse-integer text where))
    (t (%drawing-error "~a 类型不支持" where))))

(defun %drawing-data-from-delimited (text separator options)
  (unless (and (listp options) (evenp (length options)))
    (%drawing-error ":options 必须是 plist"))
  (let* ((raw-rows (%drawing-parse-delimited-text text separator))
         (header-p (%drawing-data-boolean (getf options :header t) ":header"))
         (header-row (and header-p (first raw-rows)))
         (data-rows (if header-p (rest raw-rows) raw-rows))
         (columns
           (cond
             ((null raw-rows) '())
             (header-p
              (mapcar #'%drawing-trim-cell header-row))
             (t
              (loop for i below (length (first raw-rows))
                    collect (princ-to-string i)))))
         (types (%drawing-parse-csv-options options columns)))
    (when (> (length columns) +drawing-data-max-columns+)
      (%drawing-error "数据列数超过 ~d" +drawing-data-max-columns+))
    (when (> (length data-rows) +drawing-data-max-rows+)
      (%drawing-error "数据行数超过 ~d" +drawing-data-max-rows+))
    (when header-p
      (when (some (lambda (name) (zerop (length name))) columns)
        (%drawing-error "表头列名不能为空"))
      (loop for tail on columns
            when (member (first tail) (rest tail) :test #'string-equal)
              do (%drawing-error "表头列名重复：~s" (first tail))))
    (when (and raw-rows (not header-p) (= 0 (length (first raw-rows))))
      ;; A header-less empty row is still one empty cell, not zero columns.
      nil)
    (let ((rows '()))
      (loop for cells in data-rows
            for row-number from 1
            do (unless (= (length cells) (length columns))
                 (%drawing-error "第 ~d 行的列数与表头不一致（~d vs ~d）"
                                 row-number (length cells) (length columns)))
               (let ((values (make-array (length columns))))
                 (loop for cell in cells
                       for column from 0
                       do (setf (aref values column)
                                (%drawing-convert-cell
                                 cell (aref types column)
                                 (format nil "第 ~d 行第 ~d 列"
                                         row-number (1+ column)))))
                 (push (make-drawing-data-row
                        :columns columns :values values)
                       rows)))
      (make-drawing-data :columns columns :rows (nreverse rows)))))

(defun %drawing-csv-reader (text options)
  (%drawing-data-from-delimited text #\, options))

(defun %drawing-tsv-reader (text options)
  (%drawing-data-from-delimited text #\Tab options))

(eval-when (:load-toplevel :execute)
  (register-drawing-data-reader :csv #'%drawing-csv-reader)
  (register-drawing-data-reader :tsv #'%drawing-tsv-reader))

;;; ---------------------------------------------------------------------------
;;; File stamp / content cache
;;; ---------------------------------------------------------------------------

(defstruct drawing-data-cache-entry
  stamp
  hash
  path
  data
  error)

(defstruct drawing-data-file-entry
  stamp
  hash
  text
  error)

(defvar *drawing-data-cache* (make-hash-table :test #'equal)
  "Parsed data keyed by (resolved path, format, options, render generation).")

(defvar *drawing-data-file-cache* (make-hash-table :test #'equal)
  "Raw file snapshots keyed by resolved path; shared by all readers/options.")

(defvar *drawing-data-watch-objects* (make-hash-table :test #'eq
                                                     :weakness :key)
  "Weak image-object key -> list of resolved data-file path strings.")

(defvar *drawing-data-lock* (bordeaux-threads:make-lock)
  "Serializes data/file cache updates, watch sweeps and watcher registration.")

(defun clear-drawing-data-cache ()
  "Clear parsed drawing data and raw file snapshots.

The next render re-reads declared files.  Image data watchers stay registered;
their next sweep sees new file entries.  Returns the number of parsed data
entries removed."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
    (let ((count (hash-table-count *drawing-data-cache*)))
      (clrhash *drawing-data-cache*)
      (clrhash *drawing-data-file-cache*)
      count)))

(defun clear-drawing-data-cache-for-paths (paths)
  "Drop file snapshots and parsed entries for resolved data path strings/objects."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
    (dolist (path paths)
      (let* ((name (namestring path))
             (keys '()))
        (remhash name *drawing-data-file-cache*)
        (maphash (lambda (key value)
                   (declare (ignore value))
                   (when (equal (first key) name)
                     (push key keys)))
                 *drawing-data-cache*)
        (dolist (key keys)
          (remhash key *drawing-data-cache*)))))
  (values))

(defun %drawing-data-file-stamp (path)
  (let ((probe (probe-file path)))
    (if (null probe)
        :missing
        (handler-case
            (with-open-file (in probe :direction :input
                                      :element-type '(unsigned-byte 8)
                                      :if-does-not-exist nil)
              (if in
                  (list (file-write-date probe) (file-length in))
                  :missing))
          (error () (list :unreadable (file-write-date probe)))))))

(defun %drawing-data-read-text (path)
  (let ((size (handler-case
                  (with-open-file (in path :direction :input
                                           :element-type '(unsigned-byte 8)
                                           :if-does-not-exist nil)
                    (and in (file-length in)))
                (error () nil))))
    (when (and size (> size +drawing-data-max-bytes+))
      (%drawing-error "数据文件超过 ~d 字节：~a"
                      +drawing-data-max-bytes+ (namestring path))))
  (with-open-file (in path :direction :input
                           :external-format :utf-8
                           :if-does-not-exist nil)
    (unless in
      (%drawing-error "数据文件不存在或无法打开：~a" (namestring path)))
    (with-output-to-string (out)
      (let ((buffer (make-string 8192)))
        (loop for count = (read-sequence buffer in)
              while (plusp count)
              do (write-string buffer out :end count))))))

(defun %drawing-data-file-error-message (stamp path)
  (cond
    ((eq stamp :missing)
     (format nil "数据文件不存在或无法读取：~a" (namestring path)))
    ((and (consp stamp) (eq (first stamp) :unreadable))
     (format nil "数据文件无法读取：~a" (namestring path)))
    (t nil)))

(defun %drawing-data-file-refresh (path)
  "Refresh PATH's raw snapshot and return (values ENTRY CHANGED-P).

ENTRY is NIL while the file is observed changing underneath a read; callers wait
for a later tick instead of publishing a partial read.  CHANGED-P is true only
when content identity (or error state) changed, not when only the stamp changed."
  (let* ((key (namestring path))
         (old (gethash key *drawing-data-file-cache*))
         (before (%drawing-data-file-stamp path)))
    (cond
      ((and old (equal before (drawing-data-file-entry-stamp old)))
       (values old nil))
      ((or (eq before :missing)
           (and (consp before) (eq (first before) :unreadable)))
       (let* ((message (%drawing-data-file-error-message before path))
              (same-error (and old
                               (drawing-data-file-entry-error old)
                               (equal (drawing-data-file-entry-error old)
                                      message))))
         (if same-error
             (progn
               (setf (drawing-data-file-entry-stamp old) before)
               (values old nil))
             (let ((new (make-drawing-data-file-entry
                         :stamp before :hash nil :text nil :error message)))
               (setf (gethash key *drawing-data-file-cache*) new)
               (values new t)))))
      (t
       (labels ((accept (text stamp)
                  (let ((hash (%fnv1a-64-string text)))
                    (if (and old
                             (null (drawing-data-file-entry-error old))
                             (equal hash (drawing-data-file-entry-hash old)))
                        (progn
                          (setf (drawing-data-file-entry-stamp old) stamp)
                          (values old nil))
                        (let ((new (make-drawing-data-file-entry
                                    :stamp stamp :hash hash :text text :error nil)))
                          (setf (gethash key *drawing-data-file-cache*) new)
                          (values new t))))))
         (handler-case
             (let* ((text (%drawing-data-read-text path))
                    (after (%drawing-data-file-stamp path)))
               (if (equal before after)
                   (accept text after)
                   ;; The file changed while being read.  Retry once; if it is
                   ;; still moving, keep the old snapshot and wait for the next
                   ;; sweep rather than publishing a partial read.
                   (let* ((retry-before (%drawing-data-file-stamp path))
                          (text2 (%drawing-data-read-text path))
                          (after2 (%drawing-data-file-stamp path)))
                     (if (equal retry-before after2)
                         (accept text2 after2)
                         (if old
                             (values old nil)
                             (values nil nil))))))
           (error (condition)
             (let ((message (format nil "数据文件读取失败：~a" condition)))
               (if (and old
                        (drawing-data-file-entry-error old)
                        (equal (drawing-data-file-entry-error old) message))
                   (progn
                     (setf (drawing-data-file-entry-stamp old) before)
                     (values old nil))
                   (let ((new (make-drawing-data-file-entry
                               :stamp before :hash nil :text nil :error message)))
                     (setf (gethash key *drawing-data-file-cache*) new)
                     (values new t)))))))))))

(defun %drawing-data-cache-key (path format options)
  (list (namestring path) format options *drawing-render-generation*))

(defun %drawing-data-resolve-path (path base-directory)
  (let* ((path-name (pathname path))
         (base (or base-directory *default-pathname-defaults*)))
    (when (search "://" path)
      (%drawing-error "数据路径不支持远程 URL：~s" path))
    (if (uiop:absolute-pathname-p path-name)
        path-name
        (merge-pathnames path-name
                         (uiop:pathname-directory-pathname base)))))

(defun drawing-data-declaration-paths (declarations base-directory)
  "Resolve DECLARATIONS to unique data-file path strings; does not open files."
  (remove-duplicates
   (mapcar (lambda (declaration)
             (namestring
              (%drawing-data-resolve-path
               (drawing-data-declaration-path declaration) base-directory)))
           declarations)
   :test #'equal))

(defun register-drawing-data-watcher (object paths)
  "Remember PATHS as OBJECT's data dependencies (weak object registry)."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
    (if paths
        (setf (gethash object *drawing-data-watch-objects*) paths)
        (remhash object *drawing-data-watch-objects*)))
  object)

(defun clear-drawing-data-watchers ()
  "Forget all active drawing data dependencies (e.g. on module unload)."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
    (clrhash *drawing-data-watch-objects*))
  (values))

(defun load-drawing-data (declaration base-directory)
  "Load and validate DECLARATION's data file; return (values DATA ENTRY).

Raw file reads are shared through *DRAWING-DATA-FILE-CACHE*.  Parsed values are
cached per (path, format, options, generation).  Stamp-only changes reuse the
parsed value; content changes re-run the reader; errors are cached by stamp."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
   (let* ((path (%drawing-data-resolve-path
                (drawing-data-declaration-path declaration) base-directory))
         (format (drawing-data-declaration-format declaration))
         (options (drawing-data-declaration-options declaration))
         (key (%drawing-data-cache-key path format options))
         (entry (gethash key *drawing-data-cache*)))
    (multiple-value-bind (file-entry file-changed)
        (%drawing-data-file-refresh path)
      (declare (ignore file-changed))
      (unless file-entry
        (%drawing-error "数据 ~s（~a）正在被改写，稍后重试"
                        (drawing-data-declaration-id declaration)
                        (namestring path)))
      (let ((stamp (drawing-data-file-entry-stamp file-entry))
            (hash (drawing-data-file-entry-hash file-entry))
            (text (drawing-data-file-entry-text file-entry))
            (file-error (drawing-data-file-entry-error file-entry)))
        (cond
          (file-error
           (let ((message (format nil "数据 ~s（~a）读取失败：~a"
                                  (drawing-data-declaration-id declaration)
                                  (namestring path) file-error)))
             (setf (gethash key *drawing-data-cache*)
                   (make-drawing-data-cache-entry
                    :stamp stamp :hash nil :path path :data nil :error message))
             (error 'drawing-error :message message)))
          (t
           (labels ((parse-reader ()
                      (handler-case
                          (let* ((reader (find-drawing-data-reader format))
                                 (data (progn
                                         (unless reader
                                           (%drawing-error "数据格式没有 reader：~s" format))
                                         (funcall reader text options))))
                            (unless (drawing-data-p data)
                              (%drawing-error "数据 reader ~s 没有返回数据表" format))
                            (let ((new-entry
                                    (make-drawing-data-cache-entry
                                     :stamp stamp :hash hash :path path
                                     :data data :error nil)))
                              (setf (gethash key *drawing-data-cache*) new-entry)
                              (values data new-entry)))
                        (error (condition)
                          (let ((message (format nil "数据 ~s（~a）读取失败：~a"
                                                 (drawing-data-declaration-id declaration)
                                                 (namestring path) condition)))
                            (setf (gethash key *drawing-data-cache*)
                                  (make-drawing-data-cache-entry
                                   :stamp stamp :hash hash :path path
                                   :data nil :error message))
                            (error 'drawing-error :message message))))))
             (cond
               ((and entry
                     (null (drawing-data-cache-entry-error entry))
                     (equal hash (drawing-data-cache-entry-hash entry))
                     (drawing-data-cache-entry-data entry))
                (setf (drawing-data-cache-entry-stamp entry) stamp
                      (drawing-data-cache-entry-hash entry) hash)
                (values (drawing-data-cache-entry-data entry) entry))
               ((and entry
                     (drawing-data-cache-entry-error entry)
                     (equal hash (drawing-data-cache-entry-hash entry))
                     (equal stamp (drawing-data-cache-entry-stamp entry)))
                (%drawing-error "~a" (drawing-data-cache-entry-error entry)))
               (t (parse-reader)))))))))))

(defun drawing-resolve-data (declarations base-directory)
  "Load every declaration; return (values ID->DATA FINGERPRINT)."
  (let ((table (make-hash-table :test #'eq))
        (fingerprint '()))
    (when (> (length declarations) +drawing-data-max-declarations+)
      (%drawing-error "数据声明超过 ~d 个" +drawing-data-max-declarations+))
    (dolist (declaration declarations)
      (multiple-value-bind (data entry)
          (load-drawing-data declaration base-directory)
        (setf (gethash (drawing-data-declaration-id declaration) table) data)
        (push (list (drawing-data-declaration-id declaration)
                    (namestring (drawing-data-cache-entry-path entry))
                    (drawing-data-declaration-format declaration)
                    (drawing-data-declaration-options declaration)
                    (drawing-data-cache-entry-hash entry))
              fingerprint)))
    (values table (nreverse fingerprint))))

(defun sweep-drawing-data ()
  "Stat active drawings' data files; invalidate patterns whose content changed.

Each watched file is statted once per sweep.  A stamp-only change does not
invalidate any drawing; an error becoming valid (or vice versa), or a content
hash change, invalidates only drawings that declared the file.  Returns the
number of invalidated image objects.  The caller requests redraw."
  (bordeaux-threads:with-lock-held (*drawing-data-lock*)
   (let ((paths (make-hash-table :test #'equal))
         (changed (make-hash-table :test #'equal))
         (invalidated 0))
    (maphash (lambda (object path-list)
               (declare (ignore object))
               (dolist (path path-list)
                 (setf (gethash path paths) t)))
             *drawing-data-watch-objects*)
    (maphash (lambda (path key)
               (declare (ignore key))
               (multiple-value-bind (entry changed-p)
                   (%drawing-data-file-refresh (pathname path))
                 (declare (ignore entry))
                 (when changed-p
                   (setf (gethash path changed) t))))
             paths)
    (maphash (lambda (object path-list)
             (when (some (lambda (path)
                           (gethash path changed))
                         path-list)
                 (if (eikonal.conditions:with-noted-errors
                         ("image: refresh drawing object")
                         (progn (refresh-image-object object) t))
                     (incf invalidated)
                     ;; Leave the file entries out of the cache so the next
                     ;; sweep sees a change and retries instead of keeping the
                     ;; stale drawing forever.
                     (dolist (path path-list)
                       (remhash (namestring (pathname path))
                                *drawing-data-file-cache*)))))
             *drawing-data-watch-objects*)
    invalidated)))

;;; ---------------------------------------------------------------------------
;;; Restricted data expressions
;;; ---------------------------------------------------------------------------

(defun %drawing-data-operator-name (symbol)
  (and (symbolp symbol)
       (string-downcase (symbol-name symbol))))

(defun %drawing-data-literal-id (form)
  (and (or (keywordp form) (symbolp form) (stringp form))
       (not (member form '(t nil) :test #'eq))
       (%drawing-data-id-key form)))

(defun %drawing-validate-expression (form scope &optional (depth 0))
  "Statically validate expression FORM; SCOPE lists bound loop variables."
  (when (> depth +drawing-data-max-expression-depth+)
    (%drawing-error "数据表达式嵌套超过 ~d 层" +drawing-data-max-expression-depth+))
  (cond
    ((or (numberp form) (stringp form) (characterp form) (keywordp form)
         (member form '(t nil) :test #'eq)
         (%drawing-data-boolean-symbol-p form))
     form)
    ((symbolp form)
     (unless (member form scope :test #'eq)
       (%drawing-error "数据表达式引用了未绑定变量 ~s" form))
     form)
    ((consp form)
     (let* ((operator (first form))
            (name (%drawing-data-operator-name operator))
            (arguments (rest form)))
       (unless name
         (%drawing-error "数据表达式函数必须是符号：~s" operator))
       (cond
         ((string= name "rows")
          (unless (and (= (length arguments) 1)
                       (%drawing-data-literal-id (first arguments)))
            (%drawing-error "rows 需要一个字面数据 id：~s" form))
          form)
         ((member name '("+" "*") :test #'string=)
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((member name '("-" "/" "min" "max") :test #'string=)
          (when (null arguments)
            (%drawing-error "~a 至少需要一个参数" name))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((member name '("=" "/=" "<" "<=" ">" ">=") :test #'string=)
          (when (< (length arguments) 2)
            (%drawing-error "~a 至少需要两个参数" name))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((member name '("abs" "floor" "ceiling" "round" "truncate" "sqrt"
                          "number" "integer" "not")
                  :test #'string=)
          (unless (= (length arguments) 1)
            (%drawing-error "~a 需要一个参数" name))
          (%drawing-validate-expression (first arguments) scope (1+ depth))
          form)
         ((member name '("expt" "mod" "rem") :test #'string=)
          (unless (= (length arguments) 2)
            (%drawing-error "~a 需要两个参数" name))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((member name '("and" "or") :test #'string=)
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((string= name "if")
          (unless (= (length arguments) 3)
            (%drawing-error "if 需要三个参数"))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((string= name "cell")
          (unless (= (length arguments) 2)
            (%drawing-error "cell 需要行和列两个参数"))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         ((string= name "xy-points")
          (unless (= (length arguments) 3)
            (%drawing-error "xy-points 需要行列表、x 列和 y 列三个参数"))
          (dolist (argument arguments)
            (%drawing-validate-expression argument scope (1+ depth)))
          form)
         (t
          (%drawing-error "数据表达式函数未登记：~s" operator)))))
    (t (%drawing-error "数据表达式不合法：~s" form))))

(defun %drawing-data-number (value where)
  (unless (realp value)
    (%drawing-error "~a 需要数字，得到 ~s" where value))
  value)

(defun %drawing-data-eval-args (arguments environment data-table depth)
  (mapcar (lambda (argument)
            (drawing-eval-expression argument environment data-table depth))
          arguments))

(defun drawing-eval-expression (form environment data-table &optional (depth 0))
  "Evaluate a validated data expression with bound loop variables."
  (when (> depth +drawing-data-max-expression-depth+)
    (%drawing-error "数据表达式嵌套超过 ~d 层" +drawing-data-max-expression-depth+))
  (cond
    ((or (numberp form) (stringp form) (characterp form) (keywordp form)
         (member form '(t nil) :test #'eq)
         (%drawing-data-boolean-symbol-p form))
     (if (%drawing-data-boolean-symbol-p form)
         (string= (string-upcase (symbol-name form)) "T")
         form))
    ((symbolp form)
     (let ((binding (assoc form environment :test #'eq)))
       (unless binding
         (%drawing-error "数据表达式变量未绑定：~s" form))
       (cdr binding)))
    ((consp form)
     (let* ((name (%drawing-data-operator-name (first form)))
            (arguments (rest form)))
       (unless name
         (%drawing-error "数据表达式函数必须是符号：~s" (first form)))
       (cond
         ((string= name "rows")
          (let ((id (%drawing-data-literal-id (first arguments))))
            (unless id
              (%drawing-error "rows 的数据 id 不合法：~s" (first arguments)))
            (let ((data (gethash id data-table)))
              (unless data
                (%drawing-error "rows 引用了未声明的数据 id ~s" id))
              (drawing-data-rows data))))
         ((string= name "cell")
          (let ((row (drawing-eval-expression (first arguments)
                                              environment data-table (1+ depth)))
                (key (drawing-eval-expression (second arguments)
                                              environment data-table (1+ depth))))
            (drawing-data-cell row key)))
         ((string= name "xy-points")
          (let* ((rows (drawing-eval-expression (first arguments)
                                                environment data-table (1+ depth)))
                 (x-key (drawing-eval-expression (second arguments)
                                                 environment data-table (1+ depth)))
                 (y-key (drawing-eval-expression (third arguments)
                                                 environment data-table (1+ depth))))
            (unless (listp rows)
              (%drawing-error "xy-points 需要行列表，得到 ~s" rows))
            (loop for row in rows
                  for x = (drawing-data-cell row x-key)
                  for y = (drawing-data-cell row y-key)
                  unless (and (realp x) (realp y))
                    do (%drawing-error "xy-points 的坐标不是数字：~s/~s" x y)
                  append (list x y))))
         ((member name '("+" "*") :test #'string=)
          (let ((values (%drawing-data-eval-args arguments environment data-table
                                                 (1+ depth))))
            (dolist (value values)
              (%drawing-data-number value name))
            (if (string= name "+")
                (apply #'+ values)
                (apply #'* values))))
         ((member name '("-" "/") :test #'string=)
          (let ((values (%drawing-data-eval-args arguments environment data-table
                                                 (1+ depth))))
            (when (null values)
              (%drawing-error "~a 至少需要一个参数" name))
            (dolist (value values) (%drawing-data-number value name))
            (if (string= name "-")
                (if (rest values)
                    (apply #'- values)
                    (- (first values)))
                (if (rest values)
                    (progn
                      (dolist (divisor (rest values))
                        (when (zerop divisor)
                          (%drawing-error "/ 除数为零")))
                      (apply #'/ values))
                    (progn
                      (when (zerop (first values))
                        (%drawing-error "/ 除数为零"))
                      (/ (first values)))))))
         ((member name '("min" "max") :test #'string=)
          (let ((values (%drawing-data-eval-args arguments environment data-table
                                                 (1+ depth))))
            (when (null values) (%drawing-error "~a 至少需要一个参数" name))
            (dolist (value values) (%drawing-data-number value name))
            (if (string= name "min")
                (apply #'min values)
                (apply #'max values))))
         ((member name '("=" "/=" "<" "<=" ">" ">=") :test #'string=)
          (let ((values (%drawing-data-eval-args arguments environment data-table
                                                 (1+ depth))))
            (when (< (length values) 2)
              (%drawing-error "~a 至少需要两个参数" name))
            (flet ((compare (left right)
                     (if (member name '("=" "/=") :test #'string=)
                         (if (and (realp left) (realp right))
                             (if (string= name "=") (= left right) (/= left right))
                             (if (string= name "=") (equal left right) (not (equal left right))))
                         (progn
                           (%drawing-data-number left name)
                           (%drawing-data-number right name)
                           (cond ((string= name "<") (< left right))
                                 ((string= name "<=") (<= left right))
                                 ((string= name ">") (> left right))
                                 (t (>= left right)))))))
              (loop for tail on values
                    while (rest tail)
                    always (compare (first tail) (second tail))))))
         ((member name '("abs" "floor" "ceiling" "round" "truncate" "sqrt")
                  :test #'string=)
          (let ((value (drawing-eval-expression (first arguments)
                                                 environment data-table (1+ depth))))
            (%drawing-data-number value name)
            (let ((result
                    (cond ((string= name "abs") (abs value))
                          ((string= name "floor") (floor value))
                          ((string= name "ceiling") (ceiling value))
                          ((string= name "round") (round value))
                          ((string= name "truncate") (truncate value))
                          (t (sqrt value)))))
              (unless (realp result)
                (%drawing-error "~a 的结果不是实数：~s" name result))
              result)))
         ((member name '("number" "integer") :test #'string=)
          (let ((value (drawing-eval-expression (first arguments)
                                                 environment data-table (1+ depth))))
            (cond
              ((stringp value)
               (if (string= name "number")
                   (%drawing-parse-real value name)
                   (%drawing-parse-integer value name)))
              ((realp value)
               (if (string= name "integer")
                   (if (integerp value)
                       value
                       (%drawing-error "integer 需要整数，得到 ~s" value))
                   value))
              (t (%drawing-error "~a 需要字符串或数字" name)))))
         ((member name '("expt" "mod" "rem") :test #'string=)
          (let ((left (drawing-eval-expression (first arguments)
                                               environment data-table (1+ depth)))
                (right (drawing-eval-expression (second arguments)
                                                environment data-table (1+ depth))))
            (%drawing-data-number left name)
            (%drawing-data-number right name)
            (let ((result (cond ((string= name "expt") (expt left right))
                                ((string= name "mod") (mod left right))
                                (t (rem left right)))))
              (unless (realp result)
                (%drawing-error "~a 的结果不是实数：~s" name result))
              result)))
         ((member name '("and" "or") :test #'string=)
          (if (string= name "and")
              (let ((result t))
                (dolist (argument arguments result)
                  (setf result (drawing-eval-expression
                                argument environment data-table (1+ depth)))
                  (unless result (return nil))))
              (let ((result nil))
                (dolist (argument arguments result)
                  (setf result (drawing-eval-expression
                                argument environment data-table (1+ depth)))
                  (when result (return result))))))
         ((string= name "not")
          (null (drawing-eval-expression (first arguments)
                                         environment data-table (1+ depth))))
         ((string= name "if")
          (if (drawing-eval-expression (first arguments)
                                       environment data-table (1+ depth))
              (drawing-eval-expression (second arguments)
                                       environment data-table (1+ depth))
              (drawing-eval-expression (third arguments)
                                       environment data-table (1+ depth))))
         (t (%drawing-error "数据表达式函数未登记：~s" (first form))))))
    (t (%drawing-error "数据表达式不合法：~s" form))))
