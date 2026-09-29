;;; 对象（OBJECT）：编辑器里的一个「东西」，一个目录或者一个文件。
;;;
;;; 这是编辑器里比缓冲区更外一层的概念，也是聊天框挂靠的那一层：一个对象就是磁盘上的
;;; 一条路径，外加它是个目录还是个文件。它**只记路径**，不读不写任何文件的内容 ——
;;; 文件读写不在核心里（见 README 的「目标与边界」）。
;;;
;;; AI 按**目录**管事儿（后端的工作目录永远是个目录，见 chat 的锚点与
;;; CHAT-ANCHOR-FOR-PATH）：目录对象就管它自己，文件对象管它所在的目录。所以对象要能
;;; 回答「我所在的目录是哪个」以及「我上面有哪些目录」（见 OBJECT-DIRECTORY 与
;;; DIRECTORY-ANCESTORS），后一条是「文件继承最上级祖先的 AI」那条规则的依据。
;;;
;;; 同一条路径只该有一个对象：它被登记进 *OBJECTS* 并按路径去重，反复打开同一个路径
;;; 拿到的是同一个对象。这个文件与界面管理器无关 —— 它不知道 CLIM，也不知道 frame。
(cl:in-package #:eikonal.base)

(defclass editor-object ()
  ((%path :initarg :path :reader object-path)
   (%kind :initarg :kind :initform :directory :reader object-kind)
   (%name :initarg :name :initform nil :accessor %object-name))
  (:documentation "一个对象：磁盘上的一条路径（目录或文件），外加一个给人看的名字。"))

(defun directory-pathname-p (path)
  "PATH 是不是一个目录 pathname（只看 pathname 本身，不碰磁盘）。"
  (uiop:directory-pathname-p path))

(defun path-last-segment (path kind)
  "PATH 的最后一段，用来给对象当默认名字：目录取目录名，文件取文件名。"
  (if (eq kind :directory)
      (directory-name path)
      (file-namestring path)))

(defun directory-name (directory)
  "目录 pathname DIRECTORY 的最后一段，用来给它当默认名字。"
  (let ((parts (rest (pathname-directory directory))))
    (if parts
        (car (last parts))
        (namestring directory))))

(defun object-name (object)
  "OBJECT 给人看的名字；没显式给过就取路径的最后一段。"
  (or (%object-name object)
      (path-last-segment (object-path object) (object-kind object))))

(defun object-directory (object)
  "OBJECT **所在**的目录：目录对象就是它自己（正规化成目录 pathname），文件对象是它
上一层目录。"
  (if (eq (object-kind object) :directory)
      (uiop:ensure-directory-pathname (object-path object))
      (uiop:pathname-directory-pathname (object-path object))))

(defmethod print-object ((object editor-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a ~a" (object-name object) (object-path object))))

;;; ---------------------------------------------------------------------------
;;; 路径的祖先目录
;;; ---------------------------------------------------------------------------

(defun directory-ancestors (directory)
  "DIRECTORY 以及它的各级父目录，从它自己往根排（最后一个元素是根目录）。

聊天框的锚点继承规则要沿着这条链往上找（见 CHAT 的 INHERIT-CHAT-ANCHOR），所以它是
个纯路径工具，与对象、会话都无关。"
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (loop for dir = directory then parent
          for parent = (uiop:pathname-parent-directory-pathname dir)
          collect dir
          until (equal dir parent))))

;;; ---------------------------------------------------------------------------
;;; 登记表
;;; ---------------------------------------------------------------------------

(defvar *objects* '()
  "已登记的对象，最近登记的在前。")

(defun object-same-path-p (object path)
  "OBJECT 的路径是不是 PATH（两个 pathname 都按 namestring 比）。"
  (and path
       (equal (namestring (object-path object)) (namestring path))))

(defun register-object (object)
  "把 OBJECT 登记进 *OBJECTS*，同一条路径只留一个；返回 OBJECT。

去掉旧的而不是推一个新的，是为了让「反复打开同一个路径」不攒出多个对象。"
  (setf *objects*
        (cons object
              (remove-if (lambda (other)
                           (or (eq other object)
                               (object-same-path-p other (object-path object))))
                         *objects*)))
  object)

(defun all-objects ()
  "所有已登记的对象，按登记顺序（最早的在前）。"
  (reverse *objects*))

(defun find-object (designator)
  "按对象、路径 pathname 或名字（不分大小写）找对象，没有就 NIL。"
  (typecase designator
    (editor-object designator)
    (null nil)
    (pathname (find-if (lambda (object) (object-same-path-p object designator))
                       *objects*))
    (string (find designator *objects* :key #'object-name :test #'string-equal))
    (symbol (find-object (string designator)))
    (t nil)))

(defun make-object (path &key kind name)
  "以 PATH 建一个对象并登记它；同一条路径已登记过就返回那一个。

KIND 是 :DIRECTORY 或 :FILE；目录会被正规化成带尾斜杠的目录 pathname，于是「同一个
目录」的两种写法（有没有尾斜杠）落到同一个对象上。"
  (let ((path (if (eq kind :directory)
                  (uiop:ensure-directory-pathname path)
                  path)))
    (or (find-object path)
        (register-object (make-instance 'editor-object :path path :kind kind :name name)))))
