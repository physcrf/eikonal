;;; 窗口在屏幕上的位置：记住上次的位置，下次启动把窗口开回原处。
;;;
;;; 用户 2026-10-16 要求：「以后启动的时候，面板放现在这个位置」。面板（整幅窗口）被搬到
;;; 哪儿是个**本机状态**，跟聊天记录一样留在状态目录里，不写死进代码 —— 换显示器、换
;;; 分辨率都是用户自己再搬一次的事。
;;;
;;; **恢复**分两道，原因是本机实测：只走 CLIM 的 frame 几何（`:LEFT` / `:TOP` →
;;; `ADOPT-FRAME-PANES` 里的 `MOVE-AND-RESIZE-SHEET`）时，窗口在**显示之前**就被摆到目标，
;;; 而窗口管理器会按标题栏再补一道偏移（本机每次都多往下约 74 像素），于是重启一次漂一点、
;;; 直到被工作区底边夹住；只等窗口显示出来再摆，窗口又会先从窗口管理器的默认位置跳过去。
;;; 所以先交给几何槽让窗口**显示时就靠近**目标，再由 `WINDOW-CONFIGURATION-EVENT` 那一层在
;;; 显示后精确摆一次（`MOVE-AND-RESIZE-SHEET`，最多两次，不到位就认了现实位置）。这时拿到
;;; 的是客户端坐标，正是 `SDL_GetWindowPosition` 报的那一套，存进去的是它、拿出来的也是它，
;;; 稳定不动。
;;;
;;; **记录**走 SDL2 后端的 `WINDOW-CONFIGURATION-EVENT`：窗口每被搬动一次，后端就拿
;;; `SDL_GetWindowPosition` 查一遍、把这个事件发给顶层 sheet，事件的 native region 就是
;;; 新的窗口矩形。挂一个 `:AFTER` 方法把左上角记下来即可；如果还有一笔「启动时要摆回的
;;; 位置」，也在这时摆一次（见 RESTORE-WINDOW-POSITION-AT-STARTUP）。拖动时事件很密
;;; （每个像素一条），落盘按秒节流；退出时 `FLUSH-WINDOW-POSITION` 兜底写一次。
;;;
;;; 落盘形状是 Lisp 可读的 plist `(:X X :Y Y)`：跟 chats.lisp 一个路子（`PRIN1` /
;;; `READ`，不维护解析器），并且同样**原子替换**（临时文件 + rename）——状态目录在本机
;;; 是坚果云同步目录，不能让同步客户端看到半截文件。写不进去只 warning，绝不挡开窗或
;;; 退出；读不回来就当没存过，照旧交给窗口管理器摆。
;;;
;;; **没验到的**：显示器布局变了之后那个坐标可能落在屏幕外。现在只把存下的位置原样交给
;;; 窗口位置那一层，没有拿当前屏幕尺寸去夹（拿屏幕尺寸要在 frame 建好之前问 port，这一版
;;; 没做）。

(cl:in-package #:eikonal.editor.base)

(defparameter +window-position-file-name+ "window-position.lisp"
  "状态目录里那个文件的文件名。")

;;; 状态目录复用聊天落盘那一份（EIKONAL_STATE_DIR 非空就用它，否则 ~/.eikonal.d/）：两台
;;; 机器上它是同一处「本机状态」，再写一遍环境变量解析会漂。

(defvar *window-position* nil
  "最近一次从窗口事件听来的位置 `(X Y)`；还没听到任何窗口事件时是 NIL。")

(defvar *window-position-written* nil
  "最近一次落盘的位置；与 *WINDOW-POSITION* 相同就不用再写。")

(defvar *window-position-last-write* nil
  "上次落盘的时刻（GET-INTERNAL-REAL-TIME），用来给拖动节流。")

(defparameter +window-position-throttle-seconds+ 1
  "拖动窗口时两次落盘之间至少隔这么多秒；超过的位移靠退出时那次兜底落盘补。")

(defvar *window-position-target* nil
  "启动时要摆回的位置 `(X Y)`；摆到了（或被窗口管理器夹住、放弃）就清成 NIL。")

(defvar *window-position-target-tries* 0
  "已经为 *WINDOW-POSITION-TARGET* 搬过几次；防着窗口管理器不认账时来回搬。")

(defun window-position-pathname ()
  "窗口位置落盘文件：状态目录下的 window-position.lisp。"
  (merge-pathnames +window-position-file-name+ (eikonal.chat:chat-state-directory)))

(defun read-window-position ()
  "读回上次记住的窗口位置 `(X Y)`。

文件不在、读不动、或者内容不是两个整数都给 NIL（读不动时 warning 一声）—— 这一次就
照旧交给窗口管理器摆，下次搬完还会再存。"
  (let ((path (window-position-pathname)))
    (when (probe-file path)
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (let ((form (with-standard-io-syntax
                          (let ((*read-eval* nil))
                            (read in nil nil)))))
              (let ((x (getf form :x))
                    (y (getf form :y)))
                (when (and (integerp x) (integerp y))
                  (list x y)))))
        (error (condition)
          (warn "窗口位置读不回来，这次照旧摆窗口：~a" condition)
          nil)))))

(defun restore-window-position-at-startup (position)
  "记下启动时要摆回的窗口位置（`(X Y)` 或 NIL），等窗口显示出来再摆（见文件头）。

返回 POSITION，方便调用方把它当一条普通配置读。"
  (setf *window-position-target* position
        *window-position-target-tries* 0)
  position)

(defun write-window-position (position)
  "把 POSITION（`(X Y)`）原子地写进状态目录，返回写没写。

先写同目录的临时文件再 rename 覆盖（见文件头）；失败时把临时文件删掉，别留在状态目录里
被同步上去，并 warning 一声。"
  (let* ((path (window-position-pathname))
         (temporary (merge-pathnames
                     (format nil ".window-position-~d-~d.tmp"
                             (get-universal-time) (random 1000000))
                     (uiop:pathname-directory-pathname path))))
    (ensure-directories-exist path)
    (handler-case
        (progn
          (with-open-file (out temporary :direction :output :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format :utf-8)
            (with-standard-io-syntax
              (prin1 (list :x (first position) :y (second position)) out))
            (terpri out))
          (uiop:rename-file-overwriting-target temporary path)
          t)
      (error (condition)
        (ignore-errors (delete-file temporary))
        (warn "窗口位置记不下来（下次开机回到旧位置）：~a" condition)
        nil))))

(defun save-window-position ()
  "把当前知道的窗口位置落盘；位置没变就不写。返回写没写。"
  (when (and *window-position*
             (not (equal *window-position* *window-position-written*))
             (write-window-position *window-position*))
    (setf *window-position-written* *window-position*
          *window-position-last-write* (get-internal-real-time))
    t))

(defun flush-window-position ()
  "退出前把还没落盘的位置写掉：拖动时按秒节流，最后那一下可能还没写（见 GUI.LISP 的
EIKONAL）。"
  (save-window-position))

(defun note-window-position (x y)
  "SDL 报告窗口左上角搬到了 (X, Y)：记住，必要时立刻落盘。

拖动时每个像素一条事件，落盘按 `+WINDOW-POSITION-THROTTLE-SECONDS+` 节流；位置真的变了
才动文件（缩放窗口也会发这个事件，但左上角没变）。"
  (unless (equal (list x y) *window-position*)
    (setf *window-position* (list x y))
    (when (or (null *window-position-last-write*)
              (>= (- (get-internal-real-time) *window-position-last-write*)
                  (* +window-position-throttle-seconds+ internal-time-units-per-second)))
      (save-window-position))))

(defmethod eikonal.clim:handle-event :after
    ((sheet t) (event eikonal.clim:window-configuration-event))
  ;; 只有带窗口的顶层 sheet 会收到这个事件；认一下 frame，别把别的窗口的位置记到 eikonal
  ;; 头上（本进程目前只有一个 eikonal frame，但方法挂宽一点更稳）。
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet)))
        (moved-p nil))
    (when (typep frame 'eikonal)
      (multiple-value-bind (x y x2 y2)
          (eikonal.clim:bounding-rectangle*
           (eikonal.clim:window-event-native-region event))
        ;; 窗口显示出来之后才摆启动时记下的位置：这时的坐标是客户端坐标，与存盘的那套一致
        ;; （见文件头）。搬过两次还不认账就放弃 —— 屏幕布局变了或者被工作区夹住时，再搬只
        ;; 会来回跳。
        (when *window-position-target*
          (destructuring-bind (target-x target-y) *window-position-target*
            (cond ((and (= x target-x) (= y target-y))
                   (setf *window-position-target* nil))
                  ((>= *window-position-target-tries* 2)
                   (setf *window-position-target* nil))
                  (t
                   (incf *window-position-target-tries*)
                   (setf moved-p t)
                   (eikonal.clim:move-and-resize-sheet sheet target-x target-y
                                                       (- x2 x) (- y2 y))))))
        ;; **搬走之前那个位置不算数**：它是窗口管理器给的起点（见 GUI.LISP 的 :LEFT /
        ;; :TOP 那一道），既不是用户要的、记下来还会在退出前覆盖掉存好的那份。摆完等新的
        ;; 事件报真实位置再记。
        (unless moved-p
          (note-window-position x y))))))
