;;; 审计：包 API 边界（EC1）。eikonal.api 是九个同级包唯一的契约面。
;;;
;;;   sbcl --non-interactive --load check-package-api-boundary.lisp
;;;
;;; 回答五个问题（EC1 §2.3 + v13 单冒号收口）：
;;;
;;;   1. 九个包（排除 dist/）的源码与 .asd 里还有没有 `eikonal.editor.base::` /
;;;      `eikonal.base::`。tests/ 单独统计，但**一样算失败**：测试是包作者的示例，
;;;      示例里出现 `::` 会教坏下一个包，不降级成 warning。
;;;   2. **v13**：单冒号形式 `eikonal.editor.base:foo` / `eikonal.base:foo` 也必须是 0
;;;      （包只许读 eikonal.api；v13 把包用到的符号补进了契约面）。
;;;   3. 九个包的 .asd :depends-on 里还有没有 eikonal.base / eikonal.editor.base。
;;;   4. v12/v13 契约符号是否都在 eikonal.api 的外部符号里，且都有定义
;;;      （判据与 check-package-runtime「API 外部符号都有定义」一致）。
;;;   5. 基线白名单 *allowed-legacy* 只许减：条目必须仍然真实存在，修好一处就删掉
;;;      一条；出现没登记的 `::` 也直接失败。
;;;
;;; 不建 frame、不加载九个包：只 quickload eikonal.api（它带出 editor.base）。
;;;
;;; 为什么要它：`::` 只要求包在镜像里存在，不要求 asd 声明依赖；核心永远先加载，
;;; 所以这 37 处能一直躺着。这条审计把「下一次泄漏」挡在门禁上。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t))

(defparameter *workspace-root*
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../../.." *load-truename*)))
  "工作区根（九个同级包的父目录）；bootstrap 的 *WORKSPACE* 带 ../ 组件，
  ENOUGH-NAMESTRING 拿它对不上，所以这里取一次干净路径。")

;;; ---------------------------------------------------------------------------
;;; 九个同级包
;;; ---------------------------------------------------------------------------

(defparameter *package-directories*
  '(("pdf" . "eikonal.pdf")
    ("eikon" . "eikonal.eikon")
    ("smex" . "eikonal.smex")
    ("markdown" . "eikonal.markdown")
    ("link" . "eikonal.link")
    ("ebib" . "eikonal.ebib")
    ("latex" . "eikonal.latex")
    ("math" . "eikonal.math")
    ("image" . "eikonal.image"))
  "包名 → 同级 checkout 目录名（相对工作区根）。")

(defparameter *markers*
  '("eikonal.editor.base::" "eikonal.base::")
  "包不许出现的内部符号读取语法。")

(defparameter *plain-markers*
  '("eikonal.editor.base:" "eikonal.base:")
  "单冒号形式；`::` 由 *MARKERS* 单独统计（这里跳过后面跟 `:` 的匹配）。")

(defparameter *allowed-plain* '("document")
  "单冒号里唯一放行的符号：`eikonal.base:DOCUMENT` 是 base 的文档类，而
  `eikonal.api:DOCUMENT` 是 `eikonal.document` 的类——同名不同义，没有可替换的
  api 名字。link 的 `.eikon` 读取测试要断言 base 文档类型，放它一条；别的符号一律 0。")

(defun ignored-path-p (path)
  "发布快照、VCS 元数据、编译产物与测试临时目录都不算包源码。"
  (let ((name (namestring path)))
    (or (search "/dist/" name)
        (search "/.git/" name)
        (search "/_eikonal-fasl/" name)
        (search "/_test-tmp/" name))))

(defun package-source-files (directory)
  "DIRECTORY 下的 .lisp/.asd 文件（跳过目录：测试状态里也有叫 *.lisp 的目录）。"
  (remove-if (lambda (path)
               (or (uiop:directory-pathname-p path)
                   (ignored-path-p path)))
             (append (directory (merge-pathnames "**/*.lisp" directory))
                     (directory (merge-pathnames "**/*.asd" directory)))))

(defun test-path-p (path)
  (not (null (search "/tests/" (namestring path)))))

(defun marker-symbol (line marker-start marker-length)
  "`::` 之后的符号名（小写）；到括号、空白、引号为止。"
  (let* ((start (+ marker-start marker-length))
         (end (or (position-if (lambda (char)
                                 (not (or (alphanumericp char)
                                          (find char "-*+/._<>!?="))))
                               line :start start)
                  (length line))))
    (subseq line start end)))

(defun code-only (line)
  "LINE 里**真正是代码**的部分：去掉字符串字面量与行注释。

  扫描是文本级的，但「(EIKONAL.BASE:DOCUMENT」这种字符串是在断言序列化格式，
  不是包在读内部符号（eikon 的格式测试就有），不能算泄漏。"
  (with-output-to-string (out)
    (let ((in-string nil)
          (escaped nil))
      (loop for char across line
            do (cond (escaped (setf escaped nil))
                     ((and in-string (char= char #\\)) (setf escaped t))
                     ((char= char #\") (setf in-string (not in-string)))
                     ((and (not in-string) (char= char #\;)) (loop-finish))
                     ((not in-string) (write-char char out)))))))

(defun file-occurrences (path)
  "PATH 里所有 `eikonal.*.base::symbol` 的 (symbol . line-number) 列表。"
  (let ((found '()))
    (with-open-file (in path :external-format :utf-8)
      (loop for line = (read-line in nil nil)
            for number from 1
            while line
            ;; 只看代码：注释与字符串里提 `eikonal.base::x`（比如「别这么写」、
            ;; 或断言序列化格式）不算泄漏。
            do (let* ((code (code-only line))
                      (lower (string-downcase code)))
                 (dolist (marker *markers*)
                   (loop for start = (search marker lower)
                           then (search marker lower
                                        :start2 (+ start (length marker)))
                         while start
                           do (push (cons (marker-symbol
                                       lower start (length marker))
                                      number)
                              found))))))
    (nreverse found)))

(defun plain-occurrences (path)
  "PATH 里所有 `eikonal.*.base:symbol`（单冒号）的 (symbol . line-number) 列表。"
  (let ((found '()))
    (with-open-file (in path :external-format :utf-8)
      (loop for line = (read-line in nil nil)
            for number from 1
            while line
            do (let* ((code (code-only line))
                      (lower (string-downcase code)))
                 (dolist (marker *plain-markers*)
                   (loop for start = (search marker lower)
                           then (search marker lower :start2 (1+ start))
                         while start
                         do (let ((after (+ start (length marker))))
                              ;; `eikonal.base::x` 是 *MARKERS* 那一节的事，别重复算。
                              (unless (and (< after (length lower))
                                           (char= #\: (char lower after)))
                                (push (cons (marker-symbol
                                             lower start (length marker))
                                            number)
                                      found))))))))
    (nreverse found)))

;;; ---------------------------------------------------------------------------
;;; 基线（EC1 §1.1：37 处 / 10 文件 / 6 包）。只许减：修好一处删除一条。
;;; ---------------------------------------------------------------------------

(defparameter *allowed-legacy* '()
  "EC1 §1.1 的 37 处基线，EC2 已清零。**保持为空**：

  不再放行任何 `eikonal.base::` / `eikonal.editor.base::`；这个变量保留的是机制，
  不是额度。条目出现次数必须与文件里的处数对得上（修好一处不删条目也算失败），
  所以下次再有人加 `::`，要么直接红，要么被标成未登记。")

(defparameter *baseline-total* 37
  "EC1 §1.1 盘点数：白名单只许减到这个数以下，不许再加。")

;;; ---------------------------------------------------------------------------
;;; 1. 九个包里的 `::`
;;; ---------------------------------------------------------------------------

(let ((per-file (make-hash-table :test #'equal))
      (production 0)
      (tests 0)
      (scanned 0)
      (missing '()))
  (dolist (entry *package-directories*)
    (let ((dir (uiop:ensure-directory-pathname
                    (merge-pathnames (cdr entry) *workspace-root*))))
      (if (not (uiop:directory-exists-p dir))
          (push (cdr entry) missing)
          (progn
            (incf scanned)
            (dolist (file (package-source-files dir))
              (let* ((relative (enough-namestring file *workspace-root*))
                     (occurrences (file-occurrences file)))
                (when occurrences
                  (setf (gethash relative per-file) occurrences)
                  (if (test-path-p file)
                      (incf tests (length occurrences))
                      (incf production (length occurrences))))))))))
  (when missing
    (format t "~&@@@ 跳过（目录不存在）：~{~a~^, ~}~%" missing))
  (format t "~&@@@ 扫描 ~d/9 个包：生产代码 ~d 处，测试 ~d 处，合计 ~d 处~%"
          scanned production tests (+ production tests))

  (let ((whitelisted (make-hash-table :test #'equal)))
    (dolist (entry *allowed-legacy*)
      (incf (gethash entry whitelisted 0)))
    ;; 每个有 `::` 的文件一条；白名单只改报错措辞，不放行。
    (maphash
     (lambda (file occurrences)
       (let* ((keys (remove-duplicates (mapcar (lambda (occurrence)
                                                 (cons file (car occurrence)))
                                               occurrences)
                                       :test #'equal))
              (unregistered
                (remove-if (lambda (key)
                             (gethash key whitelisted))
                           keys)))
         (check (format nil "~a 不读内部符号（~d 处）" file (length occurrences))
                nil
                (format nil "符号 ~{~a~^, ~}~@[；未登记：~{~a~^, ~}~]"
                        (remove-duplicates (mapcar #'car occurrences))
                        (mapcar #'cdr unregistered)))))
     per-file)

    ;; 只许减：条目出现次数必须与文件里的处数对得上，修好了就删掉条目。
    (dolist (entry (remove-duplicates *allowed-legacy* :test #'equal))
      (let* ((file (car entry))
             (symbol (cdr entry))
             (actual (count symbol
                            (mapcar (lambda (occurrence)
                                      (symbol-name (car occurrence)))
                                    (gethash file per-file '()))
                            :test #'string=))
             (allowed (gethash entry whitelisted 0)))
        (when (< actual allowed)
          (check (format nil "白名单条目已修复，请删除：~a::~a" file symbol)
                 nil
                 (format nil "文件里只剩 ~d 处（基线 ~d）" actual allowed))))))

  (check "白名单不超过 37 处基线（只许减）"
         (<= (length *allowed-legacy*) *baseline-total*)
         (format nil "当前 ~d 处" (length *allowed-legacy*)))
  (check "九个包目录都在（缺目录时上面跳过，不计为绿）"
         (null missing)
         (format nil "~s" missing)))

;;; ---------------------------------------------------------------------------
;;; 1b. 单冒号引用（v13）：eikonal.base:foo / eikonal.editor.base:foo 也必须是 0
;;; ---------------------------------------------------------------------------

(let ((per-file (make-hash-table :test #'equal))
      (total 0)
      (scanned 0))
  (dolist (entry *package-directories*)
    (let ((dir (uiop:ensure-directory-pathname
                (merge-pathnames (cdr entry) *workspace-root*))))
      (when (uiop:directory-exists-p dir)
        (incf scanned)
        (dolist (file (package-source-files dir))
          (let ((hits (plain-occurrences file)))
            (when hits
              (setf (gethash (enough-namestring file *workspace-root*) per-file)
                    hits)
              (incf total (length hits))))))))
  (format t "~&@@@ 单冒号引用：~d 处（扫 ~d/9 个包）~%" total scanned)
  (maphash
   (lambda (file hits)
     (let ((unregistered
             (remove-if (lambda (occurrence)
                          (member (car occurrence) *allowed-plain*
                                  :test #'string=))
                        hits)))
       (when unregistered
         (check (format nil "~a 不读内部符号（单冒号 ~d 处）"
                        file (length unregistered))
                nil
                (format nil "符号 ~{~a~^, ~}"
                        (remove-duplicates (mapcar #'car unregistered)
                                           :test #'string=))))))
   per-file))

;;; ---------------------------------------------------------------------------
;;; 2. .asd 不许直接依赖内部系统
;;; ---------------------------------------------------------------------------

(let ((forbidden '("\"eikonal.base\"" "\"eikonal.editor.base\"")))
  (dolist (entry *package-directories*)
    (let* ((dir (uiop:ensure-directory-pathname
                         (merge-pathnames (cdr entry) *workspace-root*)))
           (asds (and (uiop:directory-exists-p dir)
                      (remove-if (lambda (path)
                                   (or (uiop:directory-pathname-p path)
                                       (ignored-path-p path)))
                                 (directory (merge-pathnames "**/*.asd" dir))))))
      (dolist (asd asds)
        (let ((hits '()))
          (with-open-file (in asd :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  for number from 1
                  while line
                  do (let* ((code (subseq line 0 (or (position #\; line)
                                                     (length line))))
                            (code (string-downcase code)))
                       (dolist (name forbidden)
                         (when (search name code)
                           (push (format nil "L~d:~a" number
                                         (string-trim " \"" name))
                                 hits))))))
          (check (format nil "~a 不依赖内部系统" (enough-namestring asd *workspace-root*))
                 (null hits)
                 (format nil "~{~a~^, ~}" hits)))))))

;;; ---------------------------------------------------------------------------
;;; 3. v12/v13 契约符号：在 eikonal.api 外部、且有定义
;;; ---------------------------------------------------------------------------

(defparameter *required-api-symbols*
  '(;; v12 窗口 / 缓冲区原语（EC1 §2.1 B）
    "EDITOR-WINDOW"
    "SHOW-BUFFER"
    "CLOSE-BUFFER"
    "SAVE-BUFFER"
    "UNIQUE-BUFFER-NAME"
    "SPLIT-WINDOW-IN-FRAME"
    "FRAME-EDITOR-VISIBLE-P"
    "SET-EDITOR-VISIBLE"
    "FRAME-MAIN-SURFACE-PANE"
    "FRAME-MAIN-SURFACE-EXTRA-PANES"
    "RETURN-MAIN-DOCUMENT-SURFACE"
    "OPEN-MAIN-DOCUMENT-SURFACE"
    ;; v12 转发（EC1 §2.1 A）
    "RUN-HOOK-FOR-BUFFER"
    "+DOCUMENT-FILE-TYPE+"
    ;; v12 新入口（EC1 §2.1 C 的替代入口）
    "MAKE-EDITOR-FRAME"
    "EXTENDED-COMMAND-HISTORY"
    ;; v13 模式 / 钩子原语
    "FIND-MODE"
    "FIND-MODE-FOR-PATHNAME"
    "FIND-HOOK"
    "BUFFER-MODE"
    "BUFFER-READ-ONLY-P"
    "ENABLE-MINOR-MODE"
    "READ-ONLY-MODE"
    "MODE-LIGHTER"
    "BUFFER-CLOSED-HOOK"
    "ADD-HOOK"
    "DOCUMENT-FILE-P"
    "FILE-FORMAT-FOR-PATH"
    ;; v13 surface / typeset 协议原语
    "SET-BUFFER-MODE"
    "DOCUMENT-SURFACE-PANE"
    "DOCUMENT-SURFACE-SESSION"
    "DOCUMENT-SURFACE-TABLE"
    "MAKE-CLIM-METRICS"
    "PAINT-TYPESET-LAYOUT"
    "TYPESET-OBJECT-BOX"
    "TYPESET-OBJECT-BOX-CHILDREN"
    "PRESENT-INLINE-OBJECT"
    "ANIMATED-INLINE-OBJECT-P"
    "ANIMATED-INLINE-OBJECT-FRAME-TOKEN"
    "ANIMATED-INLINE-OBJECT-NEXT-DELAY")
  "v12/v13 必须出现在 eikonal.api 的外部符号表里的名字。")

(dolist (name *required-api-symbols*)
  (multiple-value-bind (symbol status) (find-symbol name "EIKONAL.API")
    (check (format nil "eikonal.api 导出 ~a" name)
           (and symbol (eq status :external))
           (format nil "status=~s" status))
    (check (format nil "eikonal.api:~a 有定义" name)
           (and symbol
                (or (fboundp symbol)
                    (boundp symbol)
                    (find-class symbol nil)
                    ;; 命令表指称由 DEFINE-COMMAND-TABLE 登记，不是函数/变量/类。
                    (member name '("DOCUMENT-SURFACE-TABLE" "GLOBAL-TABLE"
                                   "FUNDAMENTAL-TABLE")
                            :test #'string=)))
           nil)))

;;; ---------------------------------------------------------------------------

(let ((ok (report-audit :label "包 API 边界检查")))
  (format t "~&@@@ ~:[PACKAGE-API-BOUNDARY-FAILED~;PACKAGE-API-BOUNDARY-OK~]~%"
          ok)
  (finish-output)
  (uiop:quit (if ok 0 1)))
