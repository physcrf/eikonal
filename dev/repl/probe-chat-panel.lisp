;;; 聊天面板的活窗口探针：真开一个编辑器窗口，看左侧那块面板画出来什么、按键走不走得通。
;;;
;;;   sbcl --non-interactive --load probe-chat-panel.lisp
;;;
;;; 它检查这几件事：面板与文本区并排（两边的宽都对）、面板跟着当前标签页走（启动时接上
;;; 当前缓冲区的锚点会话）、点/按 C-M-R 之后**打字进的是聊天输入行**（缓冲区一个字都不长）、
;;; 回车把那句发出去、`Escape` 出来之后编辑器重新收键、C-M-O 打开一个目录对象再打开它
;;; 子目录下的文件时**文件继承那个目录的会话**。测完退出。
;;;
;;; 为什么要有它：这一整条路（面板布局、命令循环换查哪张表、打开对象后会话怎么接、回合
;;; 丢到别的线程）只有真窗口能证明，无窗审计碰不到。
(cl:in-package #:cl-user)
(load "/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))

(defun write-ppm (image path)
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put (string)
               (map nil (lambda (c) (write-byte (char-code c) out)) string)))
        (put (format nil "P6~%~a ~a~%255~%" w h))
        (dotimes (y h)
          (dotimes (x w)
            (let ((pixel (aref array y x)))
              (write-byte (ldb (byte 8 16) pixel) out)
              (write-byte (ldb (byte 8 8) pixel) out)
              (write-byte (ldb (byte 8 0) pixel) out))))))
    path))

(defun shoot (frame path what)
  (let ((image (mirror-image frame)))
    (if image (progn (write-ppm image path)
                     (format t "~&@@@ 抓到了 ~a -> ~a~%" what path))
        (format t "~&@@@ 抓不到 ~a 的镜像~%" what))))

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "panel probe")
(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *climacs* 'eikonal.clim:application-frame)) :seconds 30))
(sleep 4)

(defun pane-of (frame type)
  (let ((found nil))
    (eikonal.clim:map-over-sheets
     (lambda (sheet) (when (typep sheet type) (setf found sheet)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defparameter *transcript* (eikonal.clim.base::frame-chat-transcript *climacs*))
(defparameter *input* (eikonal.clim.base::frame-chat-input *climacs*))
(defparameter *text* (pane-of *climacs* 'eikonal.clim.base::text-pane))

(defun current-buffer ()
  (let ((eikonal.esclados.frame:*esclados-instance* *climacs*))
    (eikonal.esclados.frame:current-buffer)))

(defun current-filepath ()
  (let ((buffer (current-buffer)))
    (and buffer (ignore-errors (eikonal.esclados.buffer:filepath buffer)))))

(defun panel-anchor ()
  (let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
    (and session (eikonal.chat:chat-session-anchor session))))

(defun same-path (a b)
  (and a b (equal (namestring a) (namestring b))))

(defun buffer-text ()
  (let ((eikonal.clim:*application-frame* *climacs*)
        (eikonal.esclados.frame:*esclados-instance* *climacs*))
    (ignore-errors
      (eikonal.clim.base::with-current-cursor (cursor)
        (let* ((buf (eikonal.cluffer:buffer cursor))
               (n (eikonal.cluffer:line-count buf)))
          (with-output-to-string (s)
            (loop for i from 0 below n
                  for line = (eikonal.cluffer:find-line buf i)
                  do (loop for item across (eikonal.cluffer:items line)
                           do (format s "~a" item)))))))))

(defun pane-native-x (pane)
  "PANE 原点在窗口坐标里的 x。"
  (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) 0 0))

(let ((tw (eikonal.clim:bounding-rectangle-width *transcript*))
      (xw (eikonal.clim:bounding-rectangle-width *text*)))
  (format t "~&@@@ 对话 ~ax~a 输入 ~ax~a 文本 ~ax~a~%"
          tw (eikonal.clim:bounding-rectangle-height *transcript*)
          (eikonal.clim:bounding-rectangle-width *input*)
          (eikonal.clim:bounding-rectangle-height *input*)
          xw (eikonal.clim:bounding-rectangle-height *text*))
  (check "面板宽就是指定的 560（差值 12 是滚动条那一列）" (<= 548 tw 560) (format nil "~a" tw))
  (check "文本区拿到剩下的一整块（窗口宽 1600 减掉面板 560，再减 gutter 与滚动条）"
         (<= 980 xw 1040) (format nil "~a" xw))
  ;; 面板在左、文本区在右：那笔 X 偏移是 WINDOWS.LISP 的 PLACE-WINDOWS 手工设的
  ;; （面板不是它摆的），所以这里量的是两块的绝对 x，钉住「没有一块盖在另一块上」。
  (check "面板在左、文本区在右（互不重叠）"
         (and (<= (pane-native-x *transcript*) 2)
              (>= (pane-native-x *text*) 572))
         (format nil "对话 x=~a 文本 x=~a"
                 (round (pane-native-x *transcript*))
                 (round (pane-native-x *text*)))))

(shoot *climacs* "/tmp/eikonal-panel-0.ppm" "初始窗口")

;;; 0) 面板跟着当前标签页：启动时接上当前缓冲区（还没有 filepath 的临时缓冲区）的
;;;    锚点会话，锚点就是进程当前目录。
(check "启动时面板就有了会话（跟着当前标签页）" (not (null (eikonal.clim.base::frame-chat-session *climacs*))))
(check "临时缓冲区的锚点是进程当前目录"
       (same-path (panel-anchor) (uiop:getcwd))
       (format nil "~a" (panel-anchor)))

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *climacs*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun type-string (string &optional (delay 0.03))
  (dolist (char (coerce string 'list)) (push-key char) (sleep delay)))

(defparameter +cm+ (logior eikonal.clim:+control-key+ eikonal.clim:+meta-key+))

;;; 1) C-M-R 进输入行，打字应该进聊天输入行、不进缓冲区
;;
;; 先往当前这块（还没落盘的）缓冲区里写一行标记：它是当前页面，正文该随回合带给 AI
;; （见 GUI 的 CURRENT-PAGE-CONTEXT）。第 4 节换到文件标签页之后，这一段不该再出现。
(defparameter *page-mark* "PROBE-PAGE-MARK")
(type-string *page-mark* 0.05)
(sleep 0.8)
(check "标记写进了当前缓冲区的正文" (search *page-mark* (buffer-text)))
(push-key #\r +cm+)
(sleep 1.5)
(check "C-M-R 之后进了输入行（开关打开）" (eikonal.clim.base::frame-chat-input-active *climacs*))
(let ((buffer-before (buffer-text)))
  (type-string "panel hello")
  (sleep 0.8)
  (format t "~&@@@ 输入行上：~s~%@@@ 缓冲区：~s~%"
          (eikonal.clim.base::frame-chat-input-text *climacs*) (buffer-text))
  (check "打进去的字进了聊天输入行（不是缓冲区）"
         (string= "panel hello" (eikonal.clim.base::frame-chat-input-text *climacs*)))
  (check "打字期间编辑器缓冲区一个字都没长" (string= buffer-before (buffer-text)))
  (shoot *climacs* "/tmp/eikonal-panel-1.ppm" "输入行里打了字")
  ;; 退格：删掉最后一个字符，再补回来
  (push-key #\Backspace)
  (sleep 0.5)
  (check "退格删掉一个字符"
         (string= "panel hell" (eikonal.clim.base::frame-chat-input-text *climacs*))
         (format nil "~s" (eikonal.clim.base::frame-chat-input-text *climacs*)))
  (push-key #\o)
  (sleep 0.3)
  ;; 回车发出
  (push-key #\Return)
  (sleep 2)
  (let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
         (messages (eikonal.chat:chat-session-messages session)))
    (loop for message in messages
          do (format t "~&@@@   ~a ~s~%" (eikonal.chat:chat-message-role message)
                     (eikonal.chat:chat-message-text message)))
    (check "回车把输入行上那句发了出去"
           (find "panel hello" messages
                 :key #'eikonal.chat:chat-message-text :test #'string=))
    (check "助手也回了一条"
           (find :assistant messages :key #'eikonal.chat:chat-message-role))
    (check "还没落盘的当前页面正文随回合传给了后端（echo 里看得见那段标记）"
           (let ((reply (find :assistant messages :key #'eikonal.chat:chat-message-role)))
             (and reply (search *page-mark* (eikonal.chat:chat-message-text reply)))))
    (check "回合跑完回到空闲" (eq (eikonal.chat:chat-session-state session) :idle))
    (check "发完输入行空了、人还在输入行里"
           (and (eikonal.clim.base::frame-chat-input-active *climacs*)
                (string= "" (eikonal.clim.base::frame-chat-input-text *climacs*))))))
(shoot *climacs* "/tmp/eikonal-panel-2.ppm" "发过一条之后")

;;; 2) Escape 出来，编辑器重新收键
(push-key #\Escape)
(sleep 1)
(check "Escape 之后退出了输入行" (not (eikonal.clim.base::frame-chat-input-active *climacs*)))
(let ((before (buffer-text)))
  (type-string "abc" 0.1)
  (sleep 1)
  (let ((after (buffer-text)))
    (format t "~&@@@ 缓冲区 ~s -> ~s~%" before after)
    (check "退出之后编辑器收得到键（缓冲区长了）"
           (and before after (> (length after) (length before))))))

;;; 3) C-M-O 打开一个目录对象：面板换成那个目录的会话
(defparameter *proj* #p"/tmp/eikonal-probe-proj/")
(defparameter *sub* #p"/tmp/eikonal-probe-proj/sub/")
(defparameter *file* (merge-pathnames "note.txt" *sub*))
(defparameter *file-mark* "PROBE-FILE-MARK")
(ensure-directories-exist *sub*)
;; OPEN-OBJECT 认的是「盘上真的有这条路径」（目录靠 DIRECTORY-EXISTS-P，文件靠
;; PROBE-FILE），所以这里要有一个真文件给它开。内容是个一眼认得出来的标记：文件标签页
;; 现在会把正文读进来，后面几节靠它分辨「盘上那份」与「改过的那份」。
(with-open-file (out *file* :direction :output :if-exists :supersede :if-does-not-exist :create)
  (format out "~a~%" *file-mark*))

(push-key #\o +cm+)
(sleep 0.8)
(type-string (namestring *proj*))
(sleep 0.3)
(push-key #\Return)
(sleep 1.5)
(check "打开目录对象后当前标签页的 filepath 是那个目录"
       (same-path (current-filepath) *proj*)
       (format nil "~a" (current-filepath)))
(check "面板换成那个目录的会话（锚点就是它）"
       (same-path (panel-anchor) *proj*)
       (format nil "~a" (panel-anchor)))
(defparameter *dir-session* (eikonal.clim.base::frame-chat-session *climacs*))
(shoot *climacs* "/tmp/eikonal-panel-3.ppm" "打开目录对象之后")

;;; 4) 再打开它子目录下的一个文件：继承**最上级**（那个目录）的会话；正文读进来
(push-key #\o +cm+)
(sleep 0.8)
(type-string (namestring *file*))
(sleep 0.3)
(push-key #\Return)
(sleep 1.5)
(check "打开文件对象后当前标签页的 filepath 是那个文件"
       (same-path (current-filepath) *file*)
       (format nil "~a" (current-filepath)))
(check "文件继承最上级祖先（那个目录）的会话"
       (eq (eikonal.clim.base::frame-chat-session *climacs*) *dir-session*))
(check "文件会话的锚点还是那个目录"
       (same-path (panel-anchor) *proj*)
       (format nil "~a" (panel-anchor)))
(check "打开文件时正文从盘上读进来了"
       (search *file-mark* (buffer-text))
       (format nil "~s" (buffer-text)))
(check "刚读进来的文件不算有改动"
       (not (eikonal.base:buffer-modified-p (current-buffer))))
(shoot *climacs* "/tmp/eikonal-panel-4.ppm" "打开子目录里的文件之后")

;;; 4b) 换到文件标签页之后再发一条：**上一块**的正文（已经不在当前页面了）不该再传；
;;;     这一块刚落盘、没改过，AI 要读盘上那份自己读得着，也不该传。
(push-key #\r +cm+)
(sleep 1.5)
(check "文件标签页上 C-M-R 也进得了输入行"
       (eikonal.clim.base::frame-chat-input-active *climacs*))
(type-string "second question" 0.03)
(sleep 0.5)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session)))))
  (format t "~&@@@ 换页之后那一条的答复：~s~%"
          (and reply (eikonal.chat:chat-message-text reply)))
  (check "换了当前页面之后，上一块缓冲区的正文不再传"
         (and reply (null (search *page-mark* (eikonal.chat:chat-message-text reply)))))
  (check "没改过的文件正文也不传（盘上那份 AI 自己读得着）"
         (and reply (null (search *file-mark* (eikonal.chat:chat-message-text reply))))))
(shoot *climacs* "/tmp/eikonal-panel-4b.ppm" "换页之后再发一条")
;; 发完**仍留在输入行里**（这是设计：接着写下一句），先退出来往编辑器里打字。
(push-key #\Escape)
(sleep 0.8)

;;; 4c) 在文件缓冲区里改一笔：**改了还没保存**的正文必须随回合带给 AI —— 盘上那份是
;;;     旧的，AI 只能 cat 磁盘，不带就等于骗它。
(type-string "EDITED" 0.05)
(sleep 0.8)
(check "改过之后这块缓冲区算有改动"
       (eikonal.base:buffer-modified-p (current-buffer))
       (format nil "~s" (buffer-text)))
(push-key #\r +cm+)
(sleep 1.2)
(type-string "third question" 0.03)
(sleep 0.4)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session))))
       (text (and reply (eikonal.chat:chat-message-text reply))))
  (format t "~&@@@ 改过之后那一条的答复：~s~%" text)
  (check "改了还没保存的正文随回合传给了 AI"
         (and text (search "EDITED" text)))
  (check "那句话说清了这一份是还没保存的（不是盘上那份）"
         (and text (search "还没保存" text))))
(shoot *climacs* "/tmp/eikonal-panel-4c.ppm" "改了还没保存就发一条")

;;; 4d) C-x C-s 存回去：盘上真的变了，缓冲区又「不算有改动」，再发一条就不再传
(push-key #\Escape)
(sleep 0.8)
(push-key #\x eikonal.clim:+control-key+)
(sleep 0.4)
(push-key #\s eikonal.clim:+control-key+)
(sleep 1.5)
(check "C-x C-s 之后盘上那份带着刚改的内容"
       (search "EDITED" (uiop:read-file-string *file*))
       (format nil "~s" (uiop:read-file-string *file*)))
(check "存过之后不算有改动"
       (not (eikonal.base:buffer-modified-p (current-buffer))))
(push-key #\r +cm+)
(sleep 1.2)
(type-string "fourth question" 0.03)
(sleep 0.4)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session))))
       (text (and reply (eikonal.chat:chat-message-text reply))))
  (format t "~&@@@ 存过之后那一条的答复：~s~%" text)
  (check "存过之后正文不再随回合传（盘上就是这份）"
         (and text (null (search "EDITED" text)))))
(shoot *climacs* "/tmp/eikonal-panel-4d.ppm" "存回去之后再发一条")
;; 同 4b：发完仍留在输入行里，退出来好让第 5 节从编辑器收键开始。
(push-key #\Escape)
(sleep 0.8)

;;; 5) 汉字：没人绑过的字符走 COMMAND-FOR-UNBOUND-GESTURES，两边都该收得下
(push-key #\c +cm+)
(sleep 1)  ; C-M-C 没绑了，按下不该出错，编辑器照常
(let ((before (buffer-text)))
  (type-string "汉字" 0.2)
  (sleep 1)
  (format t "~&@@@ 缓冲区（送了两个汉字之后）：~s~%" (buffer-text))
  (check "编辑器里汉字不再「is not bound」（插进了缓冲区）"
         (and (search "汉" (buffer-text)) (search "字" (buffer-text)))
         (format nil "~s" (buffer-text)))
  (check "汉字之前的内容还在" (and before (search before (buffer-text)))))

(push-key #\r +cm+)
(sleep 1.5)
(when (eikonal.clim.base::frame-chat-input-active *climacs*)
  (type-string "你好" 0.2)
  (sleep 0.8)
  (format t "~&@@@ 输入行（送了两个汉字之后）：~s~%"
          (eikonal.clim.base::frame-chat-input-text *climacs*))
  (check "聊天输入行里汉字也收得下"
         (string= "你好" (eikonal.clim.base::frame-chat-input-text *climacs*))
         (format nil "~s" (eikonal.clim.base::frame-chat-input-text *climacs*)))
  (shoot *climacs* "/tmp/eikonal-panel-5.ppm" "输入行里打了汉字")
  (push-key #\Escape)
  (sleep 1))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%" *checks* *failures*)
(format t "~&@@@ PROBE-DONE~%")
(finish-output)
(uiop:quit 0)
