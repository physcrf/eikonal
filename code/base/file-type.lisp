;;; 文件类型 → 模式（FILE-TYPE）：打开一个文件时该进哪个 major mode。
;;;
;;; 这是 Lem 的 `*FILE-TYPE-RELATIONALS*` / Emacs 的 `AUTO-MODE-ALIST` 在 eikonal 里的
;;; 对应物。三种关联分开存，因为它们的匹配方式不同：
;;;
;;;   * 精确文件名（MAKEFILE）→ `*FILE-NAME-ASSOCIATIONS*`
;;;   * 后缀（.lisp、.md、.tar.gz）→ `*FILE-TYPE-ASSOCIATIONS*`
;;;   * shebang 里的程序名（python、bash）→ `*INTERPRETER-ASSOCIATIONS*`
;;;
;;; 再加一条文件第一行/第二行的 `-*- mode: foo; ... -*-`。匹配顺序是：
;;;
;;;   显式 modeline → 目录级 `.eikonal-modes` → 精确文件名 → shebang → 后缀
;;;
;;; 显式指令优先于命名约定，和 Emacs 的 `SET-AUTO-MODE` 一致；Lem 的顺序略不同（先
;;; 文件名/后缀再 shebang/modeline），这里取更不容易「猜错」的那一个。
;;;
;;; 关联值存的是模式**指称**（符号或对象），查的时候再 `FIND-MODE`，所以定义关联的
;;; 文件不必先加载模式系统；没有对应模式时安静地返回 NIL。
(cl:in-package #:eikonal.base)

(defvar *file-name-associations* '()
  "精确文件名（字符串，不分大小写）→ 模式指称。")

(defvar *file-type-associations* '()
  "后缀（不带点，字符串，不分大小写）→ 模式指称。")

(defvar *interpreter-associations* '()
  "shebang 程序名（字符串，不分大小写）→ 模式指称。")

(defvar *file-opener-associations* '()
  "后缀（不带点，字符串，不分大小写）→ 打开该文件的函数。

文件类型关联决定「读进来之后进哪个 mode」；这张表决定「这种后缀不按文本读进来」，
由插件自己的界面负责（例如 PDF 页查看器）。函数接收一个路径，返回非 NIL 表示已经
打开；核心不再为它建普通文本缓冲区。")

(defun %normalize-type (type)
  "把后缀写成不带点的字符串。"
  (string-downcase (string-left-trim "." (string type))))

(defun %normalize-name (name)
  (string-downcase (string name)))

(defun register-file-name-association (name mode)
  "登记「文件名 NAME（或一组 NAME）打开成 MODE」；同名后者覆盖前者，返回 MODE。"
  (dolist (one (if (listp name) name (list name)) mode)
    (let ((key (%normalize-name one)))
      (setf *file-name-associations*
            (acons key mode
                   (remove key *file-name-associations* :key #'car :test #'equal)))))
  mode)

(defun register-file-type (types mode)
  "登记一组后缀 TYPES（字符串或列表）→ MODE，返回 MODE。"
  (dolist (type (if (listp types) types (list types)) mode)
    (let ((key (%normalize-type type)))
      (setf *file-type-associations*
            (acons key mode
                   (remove key *file-type-associations* :key #'car :test #'equal)))))
  mode)

(defun register-interpreter-mode (programs mode)
  "登记一组 shebang 程序名 PROGRAMS → MODE，返回 MODE。"
  (dolist (program (if (listp programs) programs (list programs)) mode)
    (let ((key (%normalize-name program)))
      (setf *interpreter-associations*
            (acons key mode
                   (remove key *interpreter-associations* :key #'car :test #'equal)))))
  mode)

(defun register-file-opener (types function)
  "登记一组后缀 TYPES（字符串或列表）由 FUNCTION 打开，返回 FUNCTION。

FUNCTION 接一个路径；它自己负责显示（例如打开 PDF 页缓冲区）。同一个后缀后登记的
覆盖前者；`unregister-file-opener` 可以撤回。"
  (dolist (type (if (listp types) types (list types)) function)
    (let ((key (%normalize-type type)))
      (setf *file-opener-associations*
            (acons key function
                   (remove key *file-opener-associations* :key #'car :test #'equal)))))
  function)

(defun unregister-file-type (types)
  "摘掉后缀 TYPES（字符串或列表）的关联，返回摘掉的条数。

禁用/卸载扩展时用：ASDF 没有 unload，但关联表是可以撤回的。
"
  (let ((keys (mapcar #'%normalize-type
                      (if (listp types) types (list types))))
        (before (length *file-type-associations*)))
    (setf *file-type-associations*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *file-type-associations*))
    (- before (length *file-type-associations*))))

(defun unregister-file-opener (types)
  "摘掉后缀 TYPES（字符串或列表）的文件打开器，返回摘掉的条数。"
  (let ((keys (mapcar #'%normalize-type
                      (if (listp types) types (list types))))
        (before (length *file-opener-associations*)))
    (setf *file-opener-associations*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *file-opener-associations*))
    (- before (length *file-opener-associations*))))

(defun unregister-file-name-association (names)
  "摘掉精确文件名 NAMES 的关联，返回摘掉的条数。"
  (let ((keys (mapcar #'%normalize-name
                      (if (listp names) names (list names))))
        (before (length *file-name-associations*)))
    (setf *file-name-associations*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *file-name-associations*))
    (- before (length *file-name-associations*))))

(defun unregister-interpreter-mode (programs)
  "摘掉 shebang 程序名 PROGRAMS 的关联，返回摘掉的条数。"
  (let ((keys (mapcar #'%normalize-name
                      (if (listp programs) programs (list programs))))
        (before (length *interpreter-associations*)))
    (setf *interpreter-associations*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *interpreter-associations*))
    (- before (length *interpreter-associations*))))

(defmacro define-file-type (types mode)
  "把后缀 TYPES（如 (\"lisp\" \"asd\")）关联到 MODE。"
  `(register-file-type ',types ',mode))

(defmacro define-file-association (names mode)
  "把精确文件名 NAMES 关联到 MODE。"
  `(register-file-name-association ',names ',mode))

(defmacro define-file-associations (names mode)
  "DEFINE-FILE-ASSOCIATION 的复数拼写（Lem 的名字）。"
  `(define-file-association ,names ,mode))

(defmacro define-interpreter-mode (programs mode)
  "把 shebang 程序名 PROGRAMS 关联到 MODE。"
  `(register-interpreter-mode ',programs ',mode))

;;; ---------------------------------------------------------------------------
;;; 从文件内容里认
;;; ---------------------------------------------------------------------------

(defun %file-prefix-lines (pathname &optional (count 2))
  "读 PATHNAME 的前 COUNT 行；读不了就给 NIL。"
  (handler-case
      (with-open-file (stream pathname :direction :input
                                       :external-format :utf-8
                                       :if-does-not-exist nil)
        (when stream
          (loop repeat count
                for line = (read-line stream nil nil)
                while line
                collect line)))
    (error () nil)))

(defun %modeline-mode (line)
  "从 `-*- mode: foo; ... -*-` 里取出模式对象；没有就给 NIL。"
  (block modeline
    (let ((start (search "-*-" line)))
      (unless start (return-from modeline nil))
      (let ((end (search "-*-" line :start2 (+ start 3))))
        (unless end (return-from modeline nil))
        (let* ((body (subseq line (+ start 3) end))
               (pos (search "mode:" body :test #'char-equal)))
          (unless pos (return-from modeline nil))
          (let* ((rest (subseq body (+ pos 5)))
                 (semi (position #\; rest))
                 (name (string-trim '(#\Space #\Tab #\Return)
                                    (if semi (subseq rest 0 semi) rest))))
            (when (plusp (length name))
              (return-from modeline
                (or (find-mode name)
                    (find-mode (concatenate 'string name "-mode")))))))))))

(defun %shebang-program (line)
  "从 `#!/usr/bin/env python3` 里取出 `python3`；不是 shebang 给 NIL。"
  (when (and (>= (length line) 2)
             (string= line "#!" :end1 2 :end2 2))
    (let* ((body (string-trim '(#\Space #\Tab #\Return) (subseq line 2)))
           (parts (remove "" (uiop:split-string body
                                                :separator '(#\Space #\Tab))
                          :test #'string=)))
      (when parts
        (let* ((first (first parts))
               (program (car (last (uiop:split-string first :separator '(#\/))))))
          (cond ((and (string= program "env") (second parts))
                 (second parts))
                ((string= program "env")
                 nil)
                (t program)))))))

(defun %interpreter-mode (line)
  (let ((program (%shebang-program line)))
    (when program
      (cdr (assoc (%normalize-name program)
                  *interpreter-associations* :test #'equal)))))

(defun %mode-designator-mode (designator)
  (and designator (find-mode designator)))

(defun %string-ends-with-p (string suffix)
  "STRING 是否以 SUFFIX 结尾（都按已经小写化的字符串比较）。"
  (let ((start (- (length string) (length suffix))))
    (and (>= start 0)
         (string= string suffix :start1 start))))

(defun %file-type-mode (name)
  "NAME 的后缀关联里**最长**的那个后缀对应的模式；没有给 NIL。

按最长后缀匹配，不是按登记顺序：先登记 \"tar.gz\"、再登记 \"gz\" 时，`x.tar.gz` 仍然
落到 tar.gz 那一条。以前用 `(assoc ...)` 的顺序，后登记的短后缀会反压先登记的长后缀。
"
  (let ((normalized (%normalize-name name))
        (best nil)
        (best-length -1))
    (dolist (pair *file-type-associations* best)
      (let ((suffix (concatenate 'string "." (car pair))))
        (when (and (> (length suffix) best-length)
                   (%string-ends-with-p normalized suffix))
          (setf best pair
                best-length (length suffix)))))
    (and best (%mode-designator-mode (cdr best)))))

(defun %extensionless-file-name-p (name)
  "NAME 是否没有后缀（含 `.bashrc` 这种只有开头点的名字）。"
  (and (plusp (length name))
       (let ((dot (position #\. name :from-end t)))
         (or (null dot) (zerop dot) (= dot (1- (length name)))))))

(defun find-mode-for-pathname (pathname)
  "PATHNAME 该用的 major mode 对象；没有关联就给 NIL。

先看文件里显式的 `-*- mode: ... -*-`，再看精确文件名，再看 shebang，最后看后缀。
没有后缀的纯文本回落到 `text-mode`；有后缀但不认识的仍给 NIL，不把未知格式当纯文本。
目录、读不了的文件都当没有内容可认，只走文件名/后缀。"
  (let* ((pathname (pathname pathname))
         (name (file-namestring pathname))
         (lines (unless (uiop:directory-exists-p pathname)
                  (%file-prefix-lines pathname))))
    (or (and lines
             (loop for line in lines
                   for mode = (%modeline-mode line)
                   when mode return mode))
        (find-directory-mode-for-pathname pathname lines)
        (%mode-designator-mode
         (cdr (assoc (%normalize-name name)
                     *file-name-associations* :test #'equal)))
        (and lines
             (loop for line in lines
                   for designator = (%interpreter-mode line)
                   when designator
                     return (%mode-designator-mode designator)))
        (%file-type-mode name)
        (and (%extensionless-file-name-p name)
             (find-mode "text-mode")))))

(defun all-file-type-associations ()
  "所有后缀关联的副本，按后缀排序；给 `M-x describe`/审计用。"
  (sort (copy-list *file-type-associations*) #'string< :key #'car))

(defun find-file-opener-for-pathname (pathname)
  "PATHNAME 最长后缀对应的文件打开器；没有就给 NIL。

与文件类型关联一样按最长后缀匹配；这个查找只看名字，不碰磁盘。"
  (let* ((name (%normalize-name (file-namestring pathname)))
         (best nil)
         (best-length -1))
    (dolist (pair *file-opener-associations* (cdr best))
      (let ((suffix (concatenate 'string "." (car pair))))
        (when (and (> (length suffix) best-length)
                   (<= (length suffix) (length name))
                   (string= name suffix
                            :start1 (- (length name) (length suffix))))
          (setf best pair
                best-length (length suffix)))))))
