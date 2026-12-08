;;; API 分层审计（LM1-D）：eikonal.api 的共享 / 实验 / 内部三层。
;;;
;;;   sbcl --non-interactive --load check-api-surface.lisp
;;;
;;; 回答六个问题：
;;;   1. 分层表与 `EIKONAL.API` 的实际导出**一一对应**（多/少/重复都红）；
;;;   2. 每个导出符号都有层级，0 个未分类；稳定面非空；
;;;   3. 稳定面的每个符号都有文档字符串（承诺要写清楚）；
;;;   4. 六个同级包只引用 :STABLE 或单包私有的 :INTERNAL；两个包共用一个
;;;      :INTERNAL 即失败（要么升 :STABLE，要么拆开）。`documentation/extending.md`
;;;      仍只许引用 :STABLE；引用 :EXPERIMENTAL 一律失败；
;;;   5. **稳定面签名冻结**：整个导出面的 (层级, 名字, 种类, 参数表) 摘要与
;;;      `api-surface.sexp` 一致；`API_SURFACE_UPDATE=1` 重写基线（改稳定面必须
;;;      连基线一起改，并在 CHANGELOG 里记一笔）；
;;;   6. **只用稳定面的最小客户端**：define-mode / define-user-command /
;;;      define-file-type / find-mode / find-mode-for-pathname / find-command-by-name /
;;;      mode-lighter 能真的注册并查回来。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (require :sb-introspect)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *workspace-root*
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../../.." (uiop:pathname-directory-pathname
                                           *load-truename*))))
  "六个同级包所在的父目录（image 自 MG1 起随 eikonal.eikon 分发）。")

(defparameter *checkout-root*
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../../" (uiop:pathname-directory-pathname
                                          *load-truename*))))
  "本 checkout（文档与 asd 在这里）。")

(defparameter *package-directories*
  '("eikonal.pdf" "eikonal.eikon" "eikonal.markdown"
    "eikonal.ebib" "eikonal.latex" "eikonal.math"))

;;; ---------------------------------------------------------------------------
;;; 1. 表 ↔ 导出
;;; ---------------------------------------------------------------------------

(defun exported-symbols ()
  (let ((symbols '()))
    (do-external-symbols (symbol (find-package :eikonal.api))
      (push symbol symbols))
    (sort symbols #'string-lessp :key #'symbol-name)))

(defun table-groups ()
  eikonal.api::*api-surface*)

(defparameter *exported-layers* '(:stable :experimental :internal)
  "会从 eikonal.api 导出的三层；:PRIVATE 只登记、不导出（C1a）。")

(let* ((exported (exported-symbols))
       (groups (table-groups))
       (listed (loop for group in groups
                     when (member (first group) *exported-layers*)
                       append (rest group)))
       (all-listed (loop for group in groups append (rest group)))
       (private (rest (assoc :private groups)))
       (duplicates (loop for symbol in all-listed
                         when (> (count symbol all-listed :test #'eq) 1)
                           collect symbol))
       (missing (set-difference exported all-listed :test #'eq))
       (extra (set-difference all-listed exported :test #'eq)))
  (check "分层表覆盖全部 eikonal.api 导出" (null missing)
         (format nil "未分类 ~d 个：~s" (length missing)
                 (mapcar #'symbol-name (subseq missing 0 (min 10 (length missing))))))
  (check "表外符号只允许是 :PRIVATE"
         (every (lambda (symbol) (eq :private (eikonal.api:api-stability symbol)))
                extra)
         (format nil "多出 ~d 个：~s" (length extra)
                 (mapcar #'symbol-name (subseq extra 0 (min 10 (length extra))))))
  (check "分层表没有重复归类" (null duplicates)
         (format nil "~s" (mapcar #'symbol-name duplicates)))
  (check "导出符号数 = 导出层（stable+experimental+internal）项数"
         (= (length exported) (length listed))
         (format nil "导出 ~d，表 ~d" (length exported) (length listed)))
  (check "private 符号不在 eikonal.api 的外部符号里"
         (null (intersection private exported :test #'eq))
         (format nil "~d 个仍导出" (length (intersection private exported :test #'eq))))
  (check "private 符号住在自己的 home 包里（不是 eikonal.api 的私有符号）"
         (every (lambda (symbol)
                  (let ((home (symbol-package symbol)))
                    (and home (not (eq home (find-package :eikonal.api))))))
                private)
         (format nil "~d 个" (length private)))
  (check "每个导出符号都有层级（0 未分类）"
         (every (lambda (symbol) (eikonal.api:api-stability symbol)) exported))
  ;; 个人工作室口径：stable 只留共享/文档面（2026-11-07 从 200 收到 92）；
  ;; 阈值只防「整层被搬空」，不是目标值。
  (check "稳定面非空（>= 50）"
         (>= (length (eikonal.api:api-symbols :stable)) 50)
         (format nil "~d" (length (eikonal.api:api-symbols :stable))))
  (check "内部面非空（把历史导出收在一层）"
         (plusp (length (eikonal.api:api-symbols :internal))))
  (check "分层表版本是正整数"
         (and (integerp eikonal.api::+api-surface-version+)
              (plusp eikonal.api::+api-surface-version+)))
  (format t "~&@@@ 分层：稳定 ~d / 实验 ~d / 内部 ~d / 私有 ~d（不导出），导出合计 ~d~%"
          (length (eikonal.api:api-symbols :stable))
          (length (eikonal.api:api-symbols :experimental))
          (length (eikonal.api:api-symbols :internal))
          (length private)
          (length exported)))

;;; ---------------------------------------------------------------------------
;;; 1b. manifest ↔ 导出（Cut 3c：导出表从 manifest 生成，不再手维护）
;;; ---------------------------------------------------------------------------

(defparameter *api-manifest*
  (merge-pathnames "code/api/api-manifest.sexp" *checkout-root*))

(defun read-api-manifest ()
  (when (probe-file *api-manifest*)
    (with-open-file (in *api-manifest* :external-format :utf-8)
      (let ((*read-eval* nil) (*package* (find-package '#:cl-user)))
        (read in)))))

(defun manifest-symbols (manifest &optional layer)
  "MANIFEST 里某一层（或三层合并）的符号名，大写字符串。"
  (let ((layers (if layer (list layer) '(:stable :experimental :internal))))
    (loop for key in layers
          append (mapcar (lambda (symbol) (string-upcase (symbol-name symbol)))
                         (getf manifest key)))))

(let* ((manifest (read-api-manifest))
       (declared (and manifest (manifest-symbols manifest)))
       (exported (mapcar #'symbol-name (exported-symbols)))
       (missing (and declared (set-difference declared exported :test #'string=)))
       (extra (and declared (set-difference exported declared :test #'string=)))
       (listed (loop for group in (table-groups)
                     when (member (first group) *exported-layers*)
                       append (rest group)))
       (layers-match-p
         (and manifest
              (loop for layer in '(:stable :experimental :internal)
                    always (equal (sort (manifest-symbols manifest layer) #'string<)
                                  (sort (mapcar #'symbol-name
                                                (rest (assoc layer (table-groups))))
                                        #'string<))))))
  (check "api-manifest.sexp 存在且格式为 2"
         (and manifest (eql 2 (getf manifest :format)))
         (format nil "~a" *api-manifest*))
  (check "api-manifest 三层与 *api-surface* 一致"
         layers-match-p
         "manifest 的 :stable/:experimental/:internal 与 surface.lisp 分层表逐层比较")
  (check "api-manifest 与 eikonal.api 导出一一对应"
         (and declared (null missing) (null extra))
         (format nil "manifest ~d，导出 ~d；缺 ~s，多 ~s"
                 (length declared) (length exported)
                 (subseq (or missing '()) 0 (min 5 (length missing)))
                 (subseq (or extra '()) 0 (min 5 (length extra)))))
  (check "api-manifest 与导出层项数一致"
         (and declared (= (length declared) (length listed)))
         (format nil "manifest ~d，导出层 ~d" (length declared) (length listed)))
  (check "manifest 不列 :PRIVATE 符号"
         (null (intersection (mapcar #'symbol-name (rest (assoc :private (table-groups))))
                             declared :test #'string=))
         "private 只登记在 surface.lisp，不进导出清单"))

;;; ---------------------------------------------------------------------------
;;; 2. 稳定面必须有文档字符串
;;; ---------------------------------------------------------------------------

(defun documented-p (symbol)
  (or (documentation symbol 'function)
      (documentation symbol 'variable)
      (documentation symbol 'type)
      (documentation symbol 'compiler-macro)))

(let* ((stable (eikonal.api:api-symbols :stable))
       (undocumented (remove-if #'documented-p stable)))
  (check "稳定面的每个符号都有文档字符串"
         (null undocumented)
         (format nil "缺 ~d 个：~s" (length undocumented)
                 (mapcar #'symbol-name (subseq undocumented 0 (min 10 (length undocumented)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 六个包与 extending.md 只引用稳定面（HX1：link 并入 core；SM1：smex 并入 core）
;;; ---------------------------------------------------------------------------

(defun code-only (line)
  "去掉字符串与行注释，只留代码部分。"
  (with-output-to-string (out)
    (let ((in-string nil) (escaped nil))
      (loop for char across line
            do (cond (escaped (setf escaped nil))
                     ((and in-string (char= char #\\)) (setf escaped t))
                     ((char= char #\") (setf in-string (not in-string)))
                     ((and (not in-string) (char= char #\;)) (loop-finish))
                     ((not in-string) (write-char char out)))))))

(defparameter *api-marker* "eikonal.api:")

(defun file-code-text (path)
  "文件内容去掉字符串与行注释后拼成一段（跨行搜索用）。"
  (with-open-file (in path :external-format :utf-8)
    (format nil "~{~a~%~}"
            (loop for line = (read-line in nil nil)
                  while line collect (code-only line)))))

(defun api-references (path)
  "PATH 里所有 `api:name` / `eikonal.editor.api:name` 的符号名（大写），
   外加 `(:import-from #:eikonal.api ...)` 显式导入的名字。
   包从 `(:use #:eikonal.api)` 改成显式导入后，引用仍然要算进来。"
  (let* ((text (string-downcase (file-code-text path)))
         (found '()))
    ;; 1) 前缀引用：api:name / eikonal.editor.api:name
    (loop for start = (search *api-marker* text)
            then (search *api-marker* text :start2 (1+ start))
          while start
          do (let* ((from (+ start (length *api-marker*)))
                    (to (or (position-if
                             (lambda (char)
                               (not (or (alphanumericp char)
                                        (find char "-*+/<>!?=._"))))
                             text :start from)
                            (length text))))
               (when (> to from)
                 (push (string-upcase (subseq text from to)) found))))
    ;; 2) (:import-from #:eikonal.api ...)
    (loop with marker = "(:import-from #:eikonal.api"
          for at = (search marker text)
            then (search marker text :start2 (1+ at))
          while at
          do (let ((depth 0) (end at))
               (loop for i from at below (length text)
                     do (cond ((char= (char text i) #\() (incf depth))
                              ((char= (char text i) #\))
                               (decf depth)
                               (when (zerop depth)
                                 (setf end i)
                                 (return)))))
               (dolist (token (uiop:split-string
                               (subseq text (1+ at) end)
                               :separator '(#\Space #\Tab #\Newline)))
                 (when (and (>= (length token) 2)
                            (string= "#:" token :end2 2))
                   (push (string-upcase (subseq token 2)) found)))))
    found))

(defun package-files (directory)
  (remove-if (lambda (path)
               (let ((name (namestring path)))
                 (or (uiop:directory-pathname-p path)
                     (search "/dist/" name)
                     (search "/.git/" name)
                     (search "/_eikonal-fasl/" name)
                     (search "/_test-tmp/" name))))
             (append (directory (merge-pathnames "**/*.lisp" directory))
                     (directory (merge-pathnames "**/*.asd" directory)))))

(let ((use (make-hash-table :test #'equal))
      (scanned 0))
  (dolist (name *package-directories*)
    (let ((directory (uiop:ensure-directory-pathname (merge-pathnames name *workspace-root*))))
      (when (uiop:directory-exists-p directory)
        (incf scanned)
        (dolist (file (package-files directory))
          (dolist (reference (remove-duplicates (api-references file)
                                                :test #'string=))
            (let ((symbol (find-symbol reference (find-package :eikonal.api))))
              (when symbol
                (pushnew name (gethash reference use) :test #'string=))))))))
  ;; MG1：eikonal.image 并入 eikonal.eikon（它仍随 eikonal.eikon 的目录扫描）。
  (check "扫描到六个包" (= scanned 6) (format nil "~d" scanned))
  ;; 个人工作室口径（2026-11-07）：stable 只承诺共享面（>=2 包或 extending.md）。
  ;; 单包私有的 :internal 允许该包使用；一旦第二个包也用它，就必须升 stable。
  (let ((offenders '())
        (shared-internal '()))
    (maphash
     (lambda (reference packages)
       (let ((symbol (find-symbol reference (find-package :eikonal.api))))
         (when symbol
           (let ((layer (eikonal.api:api-stability symbol))
                 (package-names (sort (copy-list packages) #'string<)))
             (cond
               ((eq layer :stable))
               ((eq layer :internal)
                (when (> (length package-names) 1)
                  (push (list reference package-names) shared-internal)))
               (t
                (push (list reference layer package-names) offenders)))))))
     use)
    (check "六个包只引用 :STABLE 或单包私有的 :INTERNAL"
           (null offenders)
           (format nil "~d 处：~s" (length offenders)
                   (subseq offenders 0 (min 8 (length offenders)))))
    (check "没有两个包共用一个 :INTERNAL 符号"
           (null shared-internal)
           (format nil "~d 个：~s" (length shared-internal)
                   (subseq shared-internal 0 (min 8 (length shared-internal)))))))

(let* ((file (merge-pathnames "documentation/extending.md" *checkout-root*))
       (offenders '()))
  (dolist (reference (remove-duplicates (api-references file) :test #'string=))
    (let ((symbol (find-symbol reference (find-package :eikonal.api))))
      (when (and symbol
                 (not (eq :stable (eikonal.api:api-stability symbol))))
        (push (list reference (eikonal.api:api-stability symbol)) offenders))))
  (check "extending.md 只引用 :STABLE 符号"
         (null offenders)
         (format nil "~s" offenders)))

(check "define-minor-mode / define-global-minor-mode 在核心稳定面"
       (every (lambda (name)
                (eq :stable (eikonal.api:api-stability
                             (find-symbol name :eikonal.api))))
              '("DEFINE-MINOR-MODE" "DEFINE-GLOBAL-MINOR-MODE"))
       "B7 卡点：模式入口仍在核心稳定面；user-command-p 随命令面移到 editor.api")

;;; §1 的代码块只许用 eikonal.api（B7 卡点 1 的反例：示例里的
;;; eikonal.clim:define-command-table / eikonal.editor.base:fundamental-table）。
(let ((in-section nil)
      (in-fence nil)
      (offenders '()))
  (with-open-file (in (merge-pathnames "documentation/extending.md" *checkout-root*)
                      :external-format :utf-8)
    (loop for line = (read-line in nil nil)
          while line
          do (cond
               ((search "## 1." line) (setf in-section t in-fence nil))
               ((and in-section (search "## 2." line)) (setf in-section nil))
               (in-section
                (cond ((search "```" line) (setf in-fence (not in-fence)))
                      (in-fence
                       (when (or (search "eikonal.clim:" line)
                                 (search "eikonal.editor.base:" line)
                                 (search "eikonal.base:" line))
                         (push line offenders))))))))
  (check "§1 的代码块只引用 eikonal.api（不出现 clim/editor.base 单冒号）"
         (null offenders)
         (format nil "~s" offenders)))

(check "§1 有「只用稳定面」的自检查询表，且给出 find-command-by-name 两参数用法"
       (with-open-file (in (merge-pathnames "documentation/extending.md" *checkout-root*)
                           :external-format :utf-8)
         (loop for line = (read-line in nil nil)
               while line
               thereis (and (search "find-command-by-name" line)
                            (search "eikonal.editor.api:global-table" line)))))

;;; ---------------------------------------------------------------------------
;;; 4. 文档与门禁
;;; ---------------------------------------------------------------------------

(check "api-stability.md 存在并写明冻结规则"
       (let ((path (merge-pathnames "documentation/api-stability.md"
                                    *checkout-root*)))
         (and (probe-file path)
              (with-open-file (in path :external-format :utf-8)
                (loop for line = (read-line in nil nil)
                      while line
                      thereis (search "冻结" line))))))

(check "eikonal.api 系统加载了 surface.lisp"
       (let ((path (merge-pathnames "code/api/eikonal.api.asd" *checkout-root*)))
         (with-open-file (in path :external-format :utf-8)
           (loop for line = (read-line in nil nil)
                 while line
                 thereis (search "\"surface\"" line)))))

;;; ---------------------------------------------------------------------------
;;; 5. 稳定面签名冻结（Q1-A1 升级候选第 5 条，2026-11-05）
;;; ---------------------------------------------------------------------------

(defparameter *surface-baseline*
  (merge-pathnames "api-surface.sexp" *load-truename*))

(defun surface-kind (symbol)
  (cond ((macro-function symbol) :macro)
        ((special-operator-p symbol) :special-operator)
        ((fboundp symbol) :function)
        ((find-class symbol nil) :class)
        ((boundp symbol) :variable)
        (t :other)))

(defun surface-arglist (symbol)
  "函数的 lambda list；拿不到给 NIL（不参与摘要的那一段）。"
  (when (and (fboundp symbol) (not (macro-function symbol)))
    (handler-case
        (format nil "~s" (sb-introspect:function-lambda-list symbol))
      (error () nil))))

(defun surface-canonical-lines ()
  "只对导出的三层取指纹；:PRIVATE 不是契约面，变了不用重写基线。"
  (loop for (layer . symbols) in (table-groups)
        when (member layer *exported-layers*)
          append (loop for symbol in symbols
                       collect (format nil "~(~a~)|~(~a~)|~(~a~)|~@[~a~]"
                                       layer
                                       (symbol-name symbol)
                                       (surface-kind symbol)
                                       (surface-arglist symbol)))))

(defun fnv1a-64 (text)
  "FNV-1a 64 位；不引 harness 的加密库，够用作「面变了没有」的指纹。"
  (eikonal.util:fnv1a-64-hex text))

(defun surface-digest ()
  (let ((lines (sort (surface-canonical-lines) #'string<)))
    (list :digest (fnv1a-64 (format nil "~{~a~%~}" lines))
          :exports (length lines))))

(defun read-surface-baseline ()
  (when (probe-file *surface-baseline*)
    (with-open-file (in *surface-baseline* :external-format :utf-8)
      (let ((*read-eval* nil) (*package* (find-package '#:cl-user)))
        (read in)))))

(defun write-surface-baseline (digest exports)
  (with-open-file (out *surface-baseline* :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
    (format out ";;; eikonal.api 导出面的签名指纹（Q1-A1 候选 #5）。~%")
    (format out ";;; 改稳定/实验/内部面之后跑：API_SURFACE_UPDATE=1 sbcl --load check-api-surface.lisp~%")
    (format out ";;; 再把变更记进 CHANGELOG（这是共享面冻结的唯一机械依据）。~%~%")
    (let ((*print-pretty* t) (*print-case* :downcase))
      (prin1 (list :version 1 :digest digest :exports exports
                   :recorded (format nil "~d-~2,'0d-~2,'0d"
                                     (nth-value 5 (get-decoded-time))
                                     (nth-value 4 (get-decoded-time))
                                     (nth-value 3 (get-decoded-time))))
             out))
    (terpri out)))

(let ((current (surface-digest)))
  (when (uiop:getenv "API_SURFACE_UPDATE")
    (write-surface-baseline (getf current :digest) (getf current :exports))
    (format t "~&@@@ 已重写 ~a（exports=~d digest=~a）~%"
            *surface-baseline* (getf current :exports) (getf current :digest)))
  (let ((baseline (read-surface-baseline)))
    (check "api-surface.sexp 存在（导出面签名基线）"
           (not (null baseline)))
    (check "导出面签名与基线一致"
           (and baseline
                (string= (getf current :digest) (getf baseline :digest)))
           (format nil "当前 ~a/~d，基线 ~a/~d；改了这一面就 API_SURFACE_UPDATE=1 重写并记 CHANGELOG"
                   (getf current :digest) (getf current :exports)
                   (getf baseline :digest) (getf baseline :exports)))
    (check "导出面条目数与基线一致"
           (and baseline (= (getf current :exports) (getf baseline :exports)))
           (format nil "~d vs ~d" (getf current :exports) (getf baseline :exports)))
    (check "基线版本号是 1"
           (and baseline (eql 1 (getf baseline :version))))))

(check "PB1 核心协议：document/mode/file-type 入口在 stable"
       (every (lambda (name)
                (eq :stable (eikonal.api:api-stability
                             (find-symbol name :eikonal.api))))
              '("NODE" "MAKE-TEXT-RUN" "DOCUMENT-NODE-COUNT"
                "DEFINE-MODE" "DEFINE-FILE-TYPE" "LOAD-DOCUMENT"))
       "PB1 把 GUI/命令导出移到 eikonal.editor.api；核心协议仍在 stable")

;;; ---------------------------------------------------------------------------
;;; 6. 只用稳定面的最小客户端
;;;
;;; 这一段刻意只引用 `eikonal.api` 导出的符号：它同时是「稳定面够不够写一个包」的
;;; 可执行证据（Q1-B7 的演练结论在这里变成门禁）。
;;; ---------------------------------------------------------------------------

(eikonal.api:define-mode eikonal.audit.api-probe-mode
  (:description "API probe" :lighter "AP")
  nil)

(eikonal.api:define-file-type ("apiprobe") eikonal.audit.api-probe-mode)

(check "只依赖稳定面的模式注册能被查回来"
       (let ((mode (eikonal.api:find-mode "eikonal.audit.api-probe-mode")))
         (and mode
              (string= "AP" (eikonal.api:mode-lighter mode)))))

(check "只依赖稳定面的文件类型能被 find-mode-for-pathname 认出来"
       (let ((mode (eikonal.api:find-mode-for-pathname #p"probe.apiprobe")))
         (and mode
              (string= "AP" (eikonal.api:mode-lighter mode)))))

;;; 命令/键绑定/命令表是 GUI 面：PB1 后它们在 EIKONAL.EDITOR.API，不在核心
;;; EIKONAL.API。这里仍验证「一个包只用 editor.api 就能定义命令」。
(eikonal.editor.api:define-user-command (eikonal.audit.api-probe-command
                                         :name "API probe command"
                                         :command-table eikonal.editor.api:global-table) ()
  "审计用的 editor.api 命令。"
  nil)

(check "只依赖 editor.api 能定义用户命令（命令符号已注册）"
       (fboundp 'eikonal.audit.api-probe-command))

(check "只依赖 editor.api 能在 M-x 表里按名字找回用户命令"
       (eq (eikonal.editor.api:find-command-by-name
            "API probe command" 'eikonal.editor.api:global-table)
           'eikonal.audit.api-probe-command))

(check "GLOBAL-TABLE 从 editor.api 导出"
       (eq :external (nth-value 1 (find-symbol "GLOBAL-TABLE" :eikonal.editor.api))))

;;; ---------------------------------------------------------------------------
;;; 7. 帧类符号 EIKONAL 在 GUI 包里是同一个
;;; ---------------------------------------------------------------------------
;;;
;;; GUI 文件按名字引用帧类：`(typep frame 'eikonal)`。包没有 `(:import-from
;;; #:eikonal.editor.base #:eikonal)` 时，读到的 `eikonal` 会 intern 进本包，
;;; TYPEP 直接报 `unknown type specifier: EIKONAL`。platform 包曾漏掉这一个
;;; import：帧读取 / 截图 / eval 的平台入口在活镜像里全报 unknown type
;;; （2026-12-08 用户报迷你缓冲 unknown type）。这里钉住符号同一性，不是类型行为。

(check "GUI 包里的 EIKONAL 都解析到编辑器帧类"
       (let ((class (find-class 'eikonal.editor.base:eikonal)))
         (and class
              (loop for name in '("EIKONAL.EDITOR.PLATFORM" "EIKONAL.EDITOR.SURFACE"
                                  "EIKONAL.EDITOR.CHAT" "EIKONAL.EDITOR.API")
                    for package = (find-package name)
                    always (and package
                                (let ((symbol (find-symbol "EIKONAL" package)))
                                  (and symbol
                                       (eq (find-class symbol nil) class))))))))

(let ((ok (report-audit :label "API 分层检查")))
  (format t "~&@@@ ~:[API-SURFACE-FAILED~;API-SURFACE-OK~]~%" ok)
  (finish-output)
  (unless *check-runner-active* (sb-ext:exit :code (if ok 0 1))))
