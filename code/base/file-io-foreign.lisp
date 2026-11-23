;;; 缺包占位：找缺包/搬走的构造名，改写 token 后绑定 FOREIGN-OBJECT 求值。
;;; 扫描原语见 FILE-IO-SCAN.LISP；载入入口见 FILE-IO-READ.LISP。
(cl:in-package #:eikonal.base)


;;; --- 找缺包的限定符号 ------------------------------------------------------
;;;
;;; 词法扫描只做一件事：在「该求值的位置」找出包不存在的限定符号，以及旧的
;;; eikonal.document:make-link 构造名。它同时记下每个符号是不是它所在列表的头
;;; （调用位置）、外层列表的原文区间，以及是不是处于 quote 数据里。

(defstruct (%source-frame (:constructor %make-source-frame))
  open close (head-seen nil) (data-p nil))

(defstruct (%source-token (:constructor %make-source-token))
  start end text package name (call-p nil) (data-p nil) (missing-p nil) frame)

(defun %read-source-atom (stream)
  "读一个符号/数字 token 的字符，返回字符串（含 `\\` 转义）。"
  (let ((out (make-string-output-stream)))
    (loop for character = (peek-char nil stream nil nil)
          while (and character
                     (not (member character +form-whitespace+))
                     (not (member character '(#\( #\) #\" #\' #\` #\, #\; #\| #\#))))
          do (let ((character (read-char stream)))
               (if (char= character #\\)
                   (let ((next (read-char stream nil nil)))
                     (write-char character out)
                     (when next (write-char next out)))
                   (write-char character out))))
    (get-output-stream-string out)))

(defun %split-qualified-symbol (text)
  "TEXT 是 `pkg:name` / `pkg::name` 时返回 (values 包名 名字)，否则 NIL。"
  (when (plusp (length text))
    (let ((colon (position #\: text)))
      (cond
        ((null colon) nil)
        ((zerop colon) nil)             ; 关键字 :FOO
        ((and (< (1+ colon) (length text))
              (char= (char text (1+ colon)) #\:))
         (values (subseq text 0 colon) (subseq text (+ colon 2))))
        (t
         (values (subseq text 0 colon) (subseq text (1+ colon))))))))

;;; Legacy constructor names: old pages say (eikonal.document:make-link ...)
;;; while the implementation now lives in eikonal.link.  The migration table is
;;; data, not a branch in FILE-IO; a package may add its own row when loaded.
(defparameter *legacy-constructors*
  '(("eikonal.document" "MAKE-LINK" "eikonal.link")
    ("eikonal.document" "MAKE-LINK-NODE" "eikonal.link"))
  "List of (OLD-PACKAGE OLD-NAME TARGET-PACKAGE), all strings.")

(defun register-legacy-constructor (package name target-package)
  "Register OLD-PACKAGE:OLD-NAME as moved to TARGET-PACKAGE; returns the entry."
  (let ((entry (list (string-upcase package)
                     (string-upcase name)
                     (string-upcase target-package))))
    (setf *legacy-constructors*
          (cons entry
                (remove entry *legacy-constructors*
                        :test (lambda (a b)
                                (and (string-equal (first a) (first b))
                                     (string-equal (second a) (second b)))))))
    entry))

(defun legacy-constructor-target (package name)
  "TARGET-PACKAGE for OLD-PACKAGE:OLD-NAME, or NIL."
  (third (find-if (lambda (entry)
                    (and (string-equal (first entry) package)
                         (string-equal (second entry) name)))
                  *legacy-constructors*)))

(defun %legacy-constructor-missing-p (package name)
  "PACKAGE:NAME is a moved constructor whose target package is not loaded?"
  (let ((target (legacy-constructor-target package name)))
    (and target (null (find-package (string-upcase target))))))

(defun %source-symbol-tokens (text)
  "TEXT（一个顶层形式的源文本）里所有「包不存在的限定符号/旧构造名」。
返回按出现顺序排列的 %SOURCE-TOKEN 表。"
  (with-input-from-string (stream text)
    (let ((frames '())
          (tokens '())
          (quote-pending nil))
      (labels ((frame () (first frames))
               (data-context-p ()
                 (or quote-pending
                     (loop for frame in frames thereis (%source-frame-data-p frame))))
               (note-head ()
                 (let ((frame (frame)))
                   (when (and frame (not (%source-frame-head-seen frame)))
                     (setf (%source-frame-head-seen frame) t))))
               (done-datum ()
                 (setf quote-pending nil)))
        (loop
          for character = (peek-char nil stream nil nil)
          while character
          do (cond
               ((member character +form-whitespace+)
                (read-char stream))
               ((char= character #\;)
                (read-char stream)
                (%skip-source-line-comment stream))
               ((char= character #\")
                (read-char stream)
                (%skip-source-string stream)
                (note-head)
                (done-datum))
               ((char= character #\|)
                (read-char stream)
                (%skip-source-bar stream)
                (note-head)
                (done-datum))
               ((char= character #\\)
                (read-char stream)
                (read-char stream)
                (note-head)
                (done-datum))
               ((char= character #\()
                (read-char stream)
                (let ((frame (%make-source-frame
                              :open (1- (file-position stream))
                              :data-p (data-context-p))))
                  (note-head)
                  (push frame frames))
                (done-datum))
               ((char= character #\))
                (read-char stream)
                (let ((frame (pop frames)))
                  (when frame
                    (setf (%source-frame-close frame) (file-position stream)))))
               ((member character '(#\' #\` #\,))
                (read-char stream)
                (when (and (char= character #\,)
                           (eql (peek-char nil stream nil nil) #\@))
                  (read-char stream))
                (setf quote-pending t))
               ((char= character #\#)
                (read-char stream)
                (let ((next (peek-char nil stream nil nil)))
                  (cond
                    ((eql next #\\)
                     (read-char stream)
                     (%skip-source-character-literal stream)
                     (note-head)
                     (done-datum))
                    ((eql next #\|)
                     (read-char stream)
                     (%skip-source-block-comment stream))
                    ((eql next #\;)
                     (read-char stream)
                     (%scan-datum stream (make-broadcast-stream)))
                    ((eql next #\()
                     (read-char stream)
                     (let ((frame (%make-source-frame
                                   :open (- (file-position stream) 2)
                                   :data-p (data-context-p))))
                       (note-head)
                       (push frame frames))
                     (done-datum))
                    ((eql next #\')
                     (read-char stream)
                     (setf quote-pending t))
                    (t (note-head)))))
               (t
                (let* ((start (file-position stream))
                       (text (%read-source-atom stream))
                       (end (file-position stream))
                       (data-p (data-context-p))
                       (frame (frame))
                       (call-p (and (not data-p) frame
                                    (not (%source-frame-head-seen frame)))))
                  (note-head)
                  (setf quote-pending nil)
                  ;; (quote ...) / (function ...) 的其余元素是数据，不是调用。
                  (when (and call-p frame
                             (member (string-upcase text)
                                     '("QUOTE" "FUNCTION" "QUASIQUOTE")
                                     :test #'string=))
                    (setf (%source-frame-data-p frame) t))
                  (multiple-value-bind (package name)
                      (%split-qualified-symbol text)
                    (when (and package name
                               (plusp (length package)) (plusp (length name))
                               (or (null (find-package (string-upcase package)))
                                   ;; 搬走的旧构造名只在**代码位置**才走占位；
                                   ;; quote 数据里的同名符号仍是普通数据，不能改写。
                                   (and (not data-p)
                                        (%legacy-constructor-missing-p package name))))
                      (push (%make-source-token
                             :start start :end end :text text
                             :package package :name name
                             :call-p call-p :data-p data-p
                             :missing-p t :frame frame)
                            tokens))))))))
        (nreverse tokens))))

(defun %form-needs-foreign-fallback-p (text)
  "TEXT 这个形式里有没有缺包符号，需要走占位读取？"
  (not (null (%source-symbol-tokens text))))

;;; --- 改写 token / 绑定占位符号 -------------------------------------------

(defstruct (%foreign-substitution (:constructor %make-foreign-substitution))
  id start end call-p source arguments object)

(defun %call-argument-texts (source)
  "调用形式的各参数原文（不含开头的构造名）；SOURCE 从 `(` 到匹配的 `)`。"
  (with-input-from-string (stream source)
    (read-char stream)                  ; (
    (let ((texts '()))
      ;; 先丢掉构造名本身。
      (%skip-form-noise stream)
      (unless (member (peek-char nil stream nil nil) '(nil #\)))
        (%scan-datum stream (make-broadcast-stream)))
      (loop
        (%skip-form-noise stream)
        (let ((next (peek-char nil stream nil nil)))
          (when (or (null next) (char= next #\))) (return)))
        (let ((out (make-string-output-stream)))
          (unless (%scan-datum stream out) (return))
          (push (string-trim +form-whitespace+ (get-output-stream-string out))
                texts)))
      (nreverse texts))))

(defun %foreign-substitutions (text)
  "为 TEXT 里的每个缺包符号造一条替换记录（各自唯一 id）。"
  (let ((id 0))
    (loop for token in (%source-symbol-tokens text)
          collect (let* ((id (incf id))
                         (call-p (%source-token-call-p token))
                         (frame (%source-token-frame token))
                         (source (if (and call-p frame
                                          (%source-frame-close frame))
                                     (subseq text (%source-frame-open frame)
                                             (%source-frame-close frame))
                                     (%source-token-text token)))
                         (arguments (and call-p (%call-argument-texts source)))
                         (object (eikonal.document:make-foreign-object
                                  (%source-token-text token) source
                                  :arguments arguments)))
                    (%make-foreign-substitution
                     :id id
                     :start (%source-token-start token)
                     :end (%source-token-end token)
                     :call-p call-p
                     :source source
                     :arguments arguments
                     :object object)))))

(defun %rewrite-source (text substitutions)
  "把每个缺包 token 换成 `eikonal.foreign::|ph-<id>|`；别的一律不动。"
  (with-output-to-string (out)
    (let ((position 0))
      (dolist (substitution substitutions)
        (write-string text out :start position
                             :end (%foreign-substitution-start substitution))
        (format out "eikonal.foreign::|ph-~d|"
                (%foreign-substitution-id substitution))
        (setf position (%foreign-substitution-end substitution)))
      (write-string text out :start position))))

(defun %eval-foreign-form (text)
  "把 TEXT 里的缺包 token 换成占位符号，绑定成 FOREIGN-OBJECT，再求值改写后的形式。

占位符号与绑定只在这一次读取期间存在；读完就摘掉，不污染 EIKONAL.FOREIGN。
绑定在读之前完成：占位符号要在 `EVAL` 解析调用位置/值位置之前就绪；`#.` 已由
`*READ-EVAL*` NIL 关掉，不会在读阶段执行。"
  (let* ((substitutions (%foreign-substitutions text))
         (rewritten (%rewrite-source text substitutions))
         (symbols '()))
    (unless substitutions
      (error "内部错误：~s 里没有缺包符号却按占位读取。" text))
    (unwind-protect
         (progn
           (dolist (substitution substitutions)
             (let* ((id (%foreign-substitution-id substitution))
                    (symbol (intern (format nil "ph-~d" id) '#:eikonal.foreign))
                    (object (%foreign-substitution-object substitution)))
               (push symbol symbols)
               (if (%foreign-substitution-call-p substitution)
                   ;; 调用位置：参数照常求值，但缺包的函数不执行，直接给占位对象。
                   (setf (symbol-function symbol)
                         (lambda (&rest arguments)
                           (declare (ignore arguments))
                           object))
                   ;; 值位置：符号的值就是占位对象。
                   (setf (symbol-value symbol) object))))
           (let ((*read-eval* nil))
             (eval (read-from-string rewritten))))
      (dolist (symbol symbols)
        (when (fboundp symbol) (fmakunbound symbol))
        (when (boundp symbol) (makunbound symbol))))))

