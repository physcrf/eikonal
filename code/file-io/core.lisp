;;; 2026-11-02 LF1：本文件是拆分后的入口；页面编解码见 FILE-IO-PAGE.LISP，
;;; 页头/白名单/缺包占位见 PAGE-HEADER.LISP / PAGE-WHITELIST.LISP / PLACEHOLDER.LISP，
;;; 读与写见 FILE-IO-READ.LISP / FILE-IO-WRITE.LISP。
;;; 文件的读与写：把缓冲区的正文写进流、从流里读回来。两种外部表示 ——
;;;
;;;   * **纯文本**：一行行的字符，写出去就是正文本身（WRITE-BUFFER-TO-STREAM，
;;;     读回来是老早就有的 FILL-BUFFER-FROM-STREAM）；
;;;   * **eikonal 文档**（后缀 `.eikon`，见 DOCUMENT-FILE-P）：一个**页面**，写成一个
;;;     **可以直接运行的 Lisp 形式** —— 载入它就是跑它，跑完得到一个页面对象。
;;;
;;; 格式（`.eikon`）：
;;;
;;;   (preamble :version 1 :requires ("eikonal.math"))
;;;   (document
;;;     "第一行"
;;;     :line
;;;     (make-math-formula (seq 'x #\= 1)))
;;;
;;; 元素有四类：字符串（文本）、`:LINE`（换行）、块页面元素 `(:block :kind …)`（v2 起）、
;;; 对象。对象的写法由**它的类的
;;; MAKE-LOAD-FORM** 给出 —— 那是 CL 标准的「这个对象写下来该用什么形式造回来」机制
;;; （`compile-file` 也用同一个方法），所以扩展只要给公式、富文本写一个方法，文件里
;;; 就是 `(eikonal.math:make-math-formula (eikonal.math:seq … #\= …))` 这个样子：
;;; **真正的构造函数名（带包名）、真正的参数**（正文在页面命名空间里写短名）。
;;; 旧页面的 quoted list 不再支持，也没有迁移入口：`.eikon` 格式没有历史兼容层。
;;; 没写过方法的类写不出去，报错时说得出是哪一个类。
;;;
;;; **这是可执行文件。** 读的一侧就是求值（LOAD-DOCUMENT-FROM-STREAM 读一个形式、
;;; 求值一个形式，与 LOAD 一样把 `*PACKAGE*` 绑在 CL-USER 上，返回**最后一个**形式的
;;; 值），所以里面的顶层函数调用都会跑；`#.` 在读阶段被 `*READ-EVAL*` NIL 拒绝 ——
;;; 和打开一个 `.lisp` 文件是一个道理，
;;; 只该打开信得过的文件。相应地，文件里也可以有别的形式（`(in-package …)` 之类），
;;; 只要**最后一个**形式给出页面。写出去的这一份只有一个形式，就不必操这个心。
;;;
;;; 这个文件不认识 CLIM，也不认识任何界面：它只知道缓冲区、document 的行与节点、
;;; 一个页面长什么样，以及「对象怎么写成一个构造形式」。插进缓冲区那一步
;;; （INSERT-DOCUMENT）在界面层；CLIM 的几个对象（文本样式、颜色）**CLIM 自己就有
;;; MAKE-LOAD-FORM**，一句都不用我们写。
(cl:in-package #:eikonal.file-io)

;;; ---------------------------------------------------------------------------
;;; 哪些文件是 eikonal 文档
;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; 页面
;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; 缓冲区：正文、改动
;;; ---------------------------------------------------------------------------

(defgeneric buffer-text (buffer)
  (:documentation
   "BUFFER 的全部正文，一个字符串。行与行之间补上换行 —— document 的一行不含换行符。

行内的对象不参与纯文本；要原样保住它们，存成 .eikon（见 DOCUMENT-OF-BUFFER）。"))

(defmethod buffer-text ((document doc:document))
  "document 是存储时的正文：纯文本路径直接取退化 document 的纯文本。"
  (doc:document-plain-text document))

;; 下面两个在文件后半段才定义（页面那两节）：先告诉编译器一声，免得它以为没这函数。
(declaim (ftype (function (t) t) document-of-buffer document-form))

(defparameter +buffer-saved-state-key+ :eikonal.file-io/saved-state
  "BUFFER-PROPERTIES 里「盘上那份」的 O(1) 指纹。

2026-12-13：状态条每次光标移动都问 `BUFFER-MODIFIED-P`；旧实现每次构造整份
`DOCUMENT-FORM` 再做深比较，4000 行文本实测 ~20ms/次，编辑区快速移动明显卡顿。
这里记 revision / change-generation / 撤销栈顶（事务 + 编辑数）/ 对象编辑 epoch，
语义与 `TREE-DOCUMENT-MODIFIED-P` 相同：撤销回保存点算「没改」。
没有指纹的旧对象（热装载）仍退回整份页面形式深比较。")

(defun buffer-saved-state (buffer)
  (getf (buffer-properties buffer) +buffer-saved-state-key+))

(defun (setf buffer-saved-state) (value buffer)
  (setf (getf (buffer-properties buffer) +buffer-saved-state-key+) value))

(defun buffer-note-saved-state (buffer)
  "记下 BUFFER 当前状态的 O(1) 指纹；非 document 的 buffer 不记。"
  (when (typep buffer 'doc:document)
    (let ((top (doc:document-top-undo-transaction buffer)))
      (setf (buffer-saved-state buffer)
            (list :revision (doc:document-revision buffer)
                  :change-generation (buffer-change-generation buffer)
                  :undo-top top
                  :edit-count (if top
                                  (length (doc:document-transaction-edits top))
                                  0)
                  :object-epoch (doc:document-object-edit-epoch buffer))))))

(defun buffer-modified-p (buffer)
  "BUFFER 的正文和它上一次跟盘打交道时的那份是不是不一样。

**语义仍是页面形式相等**（`.eikon` 的缓冲区里有对象，按字符串比会把公式印成
`#<FORMULA …>`），但热路径不再每次深比较：保存时记下 revision、change-generation、
撤销栈顶与对象编辑 epoch，之后先用这些 O(1) 指纹判断。撤销/重做回保存点也算没改，
与 `TREE-DOCUMENT-MODIFIED-P` 是同一套。

直接写入者（`NOTE-WHOLE-BUFFER-CHANGE`）换了整块时 change-generation 会变，这里
保守地先按「改过」算；保存后指纹更新。没有指纹的旧对象（热装载）退回整份
`DOCUMENT-FORM` 深比较，语义不变。

从没读过也没写过的缓冲区算「不一样」—— 它的正文一个字都还没落过盘
（SAVED-DOCUMENT 还是 NIL）。"
  (let ((saved (buffer-saved-document buffer))
        (state (buffer-saved-state buffer)))
    (cond
      ((null saved) t)
      ((null state)
       (not (document-form-equal (document-form (document-of-buffer buffer))
                                 saved)))
      ((not (eql (buffer-change-generation buffer)
                 (getf state :change-generation)))
       t)
      ((eql (doc:document-revision buffer) (getf state :revision))
       nil)
      (t
       (let ((top (doc:document-top-undo-transaction buffer)))
         (not (and (eq top (getf state :undo-top))
                   (= (if top
                          (length (doc:document-transaction-edits top))
                          0)
                      (getf state :edit-count))
                   (= (doc:document-object-edit-epoch buffer)
                      (getf state :object-epoch)))))))))

(defun note-buffer-saved (buffer)
  "把 BUFFER 记成「盘上那份就是现在这份」：快照换成现在的页面形式并记 O(1) 指纹。

读盘与写盘之后都要叫它（见界面的 READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH）。
FILEPATH、写盘时间、NEEDS-SAVING 这些是工具层的事，这里一概不动。"
  (setf (buffer-saved-document buffer)
        (document-form (document-of-buffer buffer)))
  (buffer-note-saved-state buffer)
  buffer)

