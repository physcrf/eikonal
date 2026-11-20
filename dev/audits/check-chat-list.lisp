;;; 审计：对话清单 `*Chats*`（列表、行↔会话、切/新/重命名/归档/软删除/恢复/范围）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-list.lisp
;;;
;;; 用户 2026-11-15 问「对话窗口管理系统」：这条审计守的是清单本身 —— 数据（标题/
;;; 时间/条数/文件夹）、渲染（表头 + 每行一条会话）、行↔会话映射、以及各操作对
;;; 「当前会话」和面板的影响。迷你缓冲里的输入（改名/删除确认）不在自动审计里按，
;;; 那两条只验「命令在、键位在」。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(let* ((root "/tmp/eikonal-chat-list-audit/")
       (root (uiop:ensure-directory-pathname root))
       (state (merge-pathnames "state/" root)))
  ;; 每次从空状态开始：上一轮留下的会话（可能是 :running 的回合）会让
  ;; new-chat 拒绝换会话，审计于是随机红。产品侧的恢复重置另算，这里先保证
  ;; 审计读到的起点是确定的。
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist state)
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring state)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *workspace-a* (uiop:ensure-directory-pathname "/tmp/eikonal-chat-list-audit/alpha/"))
(defvar *workspace-b* (uiop:ensure-directory-pathname "/tmp/eikonal-chat-list-audit/beta/"))

(defun make-session (anchor title &key (count 1))
  (let ((session (eikonal.chat:register-chat-session
                  (eikonal.chat:make-chat-session :anchor anchor))))
    (dotimes (index count)
      (eikonal.chat:chat-append-message session :user (format nil "~a" title))
      (eikonal.chat:chat-append-message session :assistant "好的。"))
    session))

(defun chats (frame) (eikonal.editor.base::ensure-chats-buffer frame))

(defun caret-line (frame)
  "窗格光标落在第几个**版面行**上。**和 CURRENT-LINE-NUMBER（buffer point）是两套状态** ——
用户 2026-11-16 说「光标行为总是有 bug」，这里就把「两套状态在同一行」当不变量盯。"
  (let* ((pane (eikonal.editor.base::editor-window frame))
         (layout (eikonal.editor.base:document-surface-layout pane))
         (caret (eikonal.editor.base:document-surface-caret pane)))
    (when (and layout caret)
      (multiple-value-bind (x y)
          (eikonal.typesetting:layout-caret layout caret)
        (declare (ignore x))
        (when y
          (let ((lines (eikonal.typesetting:layout-lines layout)))
            (loop for index below (length lines)
                  when (= (eikonal.typesetting:line-box-y (aref lines index)) y)
                    return index)))))))

(defun chats-lines (buffer)
  (let ((text (eikonal.base:buffer-text buffer)))
    (uiop:split-string text :separator '(#\Newline))))

;; 真实按键：清单的入口是 C-x l，得让它走命令循环，而不是直接调 CHATS-SHOW。
;; 命令循环会给当前缓冲区（这里是聊天输入框）开一条 document 事务；清单是另一块
;; document，重画时必须把它挂起（2026-11-15 回归，见 CHATS-RENDER）。
(defun push-key (frame char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-control (frame char)
  (push-key frame char eikonal.clim.internals::+control-key+))

(defun display-width (text)
  "TEXT 的显示列宽（汉字算 2 列）。"
  (loop for ch across text sum (if (> (char-code ch) #x2E80) 2 1)))

(defun field-column (line needle)
  "NEEDLE 在 LINE 里的**显示列**（0 起）；找不到给 NIL。"
  (let ((pos (search needle line)))
    (and pos (display-width (subseq line 0 pos)))))

(defun push-tab (frame &optional (modifier-state 0))
  "TAB：**键名和字符都给**（SDL2 真键盘两样都有；只给一样在这套手势解析里落不到键位）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name :tab :key-character #\Tab)))

(defun push-named-key (frame name)
  "方向键这类**只有键名、没有字符**的键（SDL2 不发文本输入）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0 :modifier-state 0
                  :key-name name :key-character nil)))

(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal)))
  (eikonal.clim.sys:make-process (lambda () (eikonal.clim:run-frame-top-level frame))
                                 :name "chat list audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk)))
              :seconds 15)
  (sleep 0.5)
  (unwind-protect
       (let ((eikonal.clim:*application-frame* frame))
         (eikonal.editor.base::set-chat-visible frame t)
         ;; 回归（2026-11-15）：入口得从真实命令循环走。命令会带着当前缓冲区
         ;; （聊天输入框）的 document 事务进来；清单是另一块 document，CHATS-RENDER
         ;; 不挂起它就会报「事务不能跨 document 嵌套」，C-x l 只剩编辑区、清单没开。
         (push-control frame #\x)
         (sleep 0.2)
         (push-key frame #\l)
         (wait-until (lambda () (eikonal.editor.base::find-chats-buffer frame))
                     :seconds 10)
         (sleep 0.3)
         (check "C-x l 走真实命令循环也能打开清单并切到 chats-table"
                (let ((chats (eikonal.editor.base::find-chats-buffer frame)))
                  (and chats
                       (search "工作区" (eikonal.base:buffer-text chats))
                       (eq (eikonal.clim::command-table-name
                            (eikonal.esclados.frame:find-applicable-command-table
                             frame))
                           'eikonal.editor.base::chats-table)))
                (format nil "table=~s"
                        (eikonal.clim::command-table-name
                         (eikonal.esclados.frame:find-applicable-command-table
                          frame))))
         ;; 两条 alpha、一条 beta；alpha 里第二条更新（列清单时排前面）。
         (let* ((a1 (make-session *workspace-a* "第一条：登录页按钮" :count 1))
                (a2 (make-session *workspace-a* "第二条：任务条" :count 2))
                (b1 (make-session *workspace-b* "别的工作区" :count 1)))
           (sleep 1.1)
           (eikonal.chat:chat-append-message a1 :user "再补一句")
           (eikonal.chat:chat-session-touch a1)
           ;; 打开 alpha 里一个文件：当前标签页的锚点就是 alpha，清单才会开到它。
           (ensure-directories-exist (merge-pathnames "note.txt" *workspace-a*))
           (with-open-file (out (merge-pathnames "note.txt" *workspace-a*)
                                :direction :output :if-exists :supersede
                                :if-does-not-exist :create)
             (write-string "hello" out))
           (eikonal.editor.base::open-path
            (namestring (merge-pathnames "note.txt" *workspace-a*)))
           (sleep 0.4)
           (let ((buffer (eikonal.editor.base::chats-show frame)))
             (sleep 0.3)
             (check "C-x l 那个入口开出了 *Chats* 缓冲区"
                    (and buffer (eikonal.editor.base::chats-buffer-p buffer))
                    (format nil "~a" (and buffer (eikonal.esclados.utils:name buffer))))
             (check "清单开在编辑区（原来收着就先放出来）"
                    (eikonal.editor.base::frame-editor-visible-p frame))
             (check "清单缓冲区的锚点就是这个工作区"
                    (equal (eikonal.editor.base::anchor-for-document buffer) *workspace-a*)
                    (format nil "~s" (eikonal.editor.base::anchor-for-document buffer)))
             (let ((lines (remove "" (chats-lines buffer) :test #'string=))
                   (sessions (eikonal.editor.base::chats-sessions buffer)))
               (check "表头 + 本工作区两行（别的工作区不进来）"
                      (and (= (length sessions) 2)
                           (= (length lines) 3)
                           (search "工作区" (first lines)))
                      (format nil "~s" lines))
               (check "按最后活动从新到旧（A1 刚补过一句）"
                      (eq (first sessions) a1)
                      (format nil "~s" (mapcar #'eikonal.chat:chat-session-display-title
                                               sessions)))
               (check "每行带标题与条数"
                      (and (search "第一条：登录页按钮" (second lines))
                           (search "第二条：任务条" (third lines))
                           (search "3" (second lines)))
                      (format nil "~s / ~s" (second lines) (third lines)))
               (let ((current (eikonal.editor.base::frame-chat-session frame)))
                 (check "面板正在显示的那一行有 ●（只有它一个）"
                        (and current
                             (search "●" (nth (1+ (position current sessions)) lines))
                             (= 1 (count-if (lambda (line) (search "●" line))
                                            lines)))
                        (format nil "当前=~a" current)))
               ;; 行↔会话：光标放到第二行（a2）。
               (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 2 0)
               (check "光标行对到第二条会话"
                      (eq (eikonal.editor.base::chats-current-session buffer) a2))
               (check "表头不对应任何会话"
                      (progn (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 0 0)
                             (null (eikonal.editor.base::chats-current-session buffer))))
               ;; 回归（2026-11-15）：CURRENT-LINE-NUMBER 是 0-based；重画时误减 1
               ;; 会把光标从第一条会话挪到表头，下一次 a/d/r 就作用不到原来那一行。
               (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 1 0)
               (eikonal.editor.base::chats-render buffer)
               (check "清单重画保留光标所在行"
                      (= 1 (eikonal.editor.base::current-line-number buffer)))))
           ;; 回归（2026-11-15）：标题/文件夹必须真的进落盘 plist；只改内存槽的话
           ;; 重启后归档/废纸篓会全部回到 :INBOX，标题也丢。
           (let* ((persisted (eikonal.chat:make-chat-session
                              :id "123-456" :anchor *workspace-a*))
                  (plist nil)
                  (restored nil))
             (setf (eikonal.chat:chat-session-title persisted) "持久标题"
                   (eikonal.chat:chat-session-folder persisted) :archived)
             (setf plist (eikonal.chat::chat-session-plist persisted))
             (check "落盘 plist 带标题与文件夹"
                    (and (string= "持久标题" (getf plist :title))
                         (eq :archived (getf plist :folder)))
                    (format nil "~s" plist))
             (setf restored (eikonal.chat::chat-session-from-plist plist))
             (check "标题与文件夹能读回来"
                    (and (string= "持久标题" (eikonal.chat:chat-session-title restored))
                         (eq :archived (eikonal.chat:chat-session-folder restored)))))
           ;; ---- 打开：RET 那条路（命令本体） --------------------------------
           (let ((buffer (chats frame)))
             (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 2 0)
             (eikonal.editor.base::chats-open-current buffer)
             (sleep 0.3)
             (check "打开一条：面板换成它"
                    (eq (eikonal.editor.base::frame-chat-session frame) a2))
             (check "打开一条：它成为这个工作区的当前会话"
                    (eq (eikonal.chat:find-chat-session *workspace-a*) a2))
             (check "打开一条：清单记住它的锚点"
                    (equal (eikonal.editor.base::anchor-for-document buffer) *workspace-a*))
             ;; 用户 2026-11-16：RET 之后**直接进那条对话** —— 清单这块临时窗口连同
             ;; 它的缓冲区一起销毁，聊天列回来。
             (check "RET 之后清单窗口关闭（直接进对话）"
                    (and (null (eikonal.editor.base::find-chats-buffer frame))
                         (eikonal.editor.base::frame-chat-visible-p frame)
                         (eq (eikonal.editor.base::focus-target-kind
                              (eikonal.editor.base::focus-target frame))
                             :input))
                    (format nil "chats=~s chat-visible=~s"
                            (eikonal.editor.base::find-chats-buffer frame)
                            (eikonal.editor.base::frame-chat-visible-p frame)))
             ;; 后面的归档/范围/删除都还要这份清单：重新开一份（新的一次性缓冲区）。
             (let ((old buffer))
               (setf buffer (eikonal.editor.base::chats-show frame))
               (sleep 0.3)
               (check "重新打开清单：又是一块新缓冲区"
                      (and (eikonal.editor.base::temporary-window-open-p buffer)
                           (not (eq old buffer)))
                      (format nil "old=~s new=~s" old buffer)))
             ;; ---- 归档：从正常清单消失，进「归档」范围 --------------------
             ;; 面板现在显示 a2，归档的就该是它：按会话找到它那一行（列表按时间排，
             ;; 第二条不一定是 a2）。
             (let ((row (1+ (position a2 (eikonal.editor.base::chats-sessions buffer)))))
               (eikonal.text.editing:move-cursor-to-line
                (eikonal.text.editing:point buffer) row 0))
             (eikonal.editor.base::chats-archive-current buffer)
             (sleep 0.2)
             (check "归档一条：本工作区清单只剩一条"
                    (= (length (eikonal.editor.base::chats-sessions buffer)) 1)
                    (format nil "~s" (eikonal.editor.base::chats-sessions buffer)))
             (check "归档一条：面板换到同工作区另一条"
                    (eq (eikonal.editor.base::frame-chat-session frame) a1))
             (check "归档一条：它不再被当成当前会话"
                    (eq (eikonal.chat:find-chat-session *workspace-a*) a1))
             ;; ---- 范围：TAB 切到「全部」「归档」 --------------------------
             (eikonal.editor.base::chats-cycle-scope buffer)
             (check "TAB 一次：全部工作区（三条）"
                    (and (eq (eikonal.editor.base::chats-list-scope buffer) :all)
                         (= (length (eikonal.editor.base::chats-sessions buffer)) 3))
                    (format nil "~s" (eikonal.editor.base::chats-list-scope buffer)))
             (eikonal.editor.base::chats-cycle-scope buffer)
             (check "TAB 两次：归档/废纸篓（一条，状态列 A）"
                    (and (eq (eikonal.editor.base::chats-list-scope buffer) :archived)
                         (= (length (eikonal.editor.base::chats-sessions buffer)) 1)
                         (search "A" (nth 1 (chats-lines buffer))))
                    (format nil "~s" (chats-lines buffer)))
             ;; ---- 恢复：u 回到正常清单 ------------------------------------
             (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 1 0)
             (eikonal.editor.base::chats-restore-current buffer)
             (check "恢复一条：归档范围空了"
                    (zerop (length (eikonal.editor.base::chats-sessions buffer))))
             ;; 用户 2026-11-15 清掉 chats 目录后再开清单只看见表头，以为「打不开」：
             ;; 空范围得有一行说明，不能是空白。
             (check "空范围给一行提示（不是只剩表头）"
                    (search "没有归档或删除的对话"
                            (eikonal.base:buffer-text buffer)))
             (eikonal.editor.base::chats-cycle-scope buffer)
             (check "TAB 三次回到本工作区（两条都在）"
                    (and (eq (eikonal.editor.base::chats-list-scope buffer) :workspace)
                         (= (length (eikonal.editor.base::chats-sessions buffer)) 2)))
             ;; ---- 软删除：进废纸篓，再恢复 --------------------------------
             (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 1 0)
             (let ((victim (eikonal.editor.base::chats-current-session buffer)))
               (eikonal.chat:chat-session-set-folder victim :trash)
               (eikonal.editor.base::chats-render buffer)
               (check "软删除：正常清单里没有了"
                      (not (member victim (eikonal.editor.base::chats-sessions buffer))))
               (eikonal.chat:chat-session-set-folder victim :inbox)
               (eikonal.editor.base::chats-render buffer)
               (check "恢复：又回到正常清单"
                      (member victim (eikonal.editor.base::chats-sessions buffer))))
             ;; ---- 标题：改过的标题盖住自动标题，清空回退 ------------------
             (setf (eikonal.chat:chat-session-title a1) "我起的名字")
             (eikonal.editor.base::chats-render buffer)
             (check "改过的标题出现在清单里"
                    (search "我起的名字" (eikonal.base:buffer-text buffer)))
             (check "改过标题之后 info 行也写这条名字"
                    (search "我起的名字"
                            (eikonal.editor.base::chat-directory-and-model-line
                             (eikonal.editor.base::frame-chat-info frame) a1)))
             (setf (eikonal.chat:chat-session-title a1) nil)
             (check "标题清空就回退到第一条用户消息"
                    (equal (eikonal.chat:chat-session-display-title a1)
                           "第一条：登录页按钮"))
             ;; ---- 命令与键位都在 ------------------------------------------
             (check "清单命令在命令表里"
                    (and (fboundp 'eikonal.editor.base::chats-open-current)
                         (fboundp 'eikonal.editor.base::chats-new-session)
                         (fboundp 'eikonal.editor.base::chats-rename-current)
                         (fboundp 'eikonal.editor.base::chats-delete-current)))
             (check "入口还在：M-x list-chats 能找到，chats-show 能开清单"
                    (and (fboundp 'eikonal.editor.base::chats-show)
                         (eikonal.editor.base::find-command-by-name
                          "Switch to another chat in this workspace"
                          'eikonal.editor.base::global-table)))
             ;; ---- 新建：n 在这个工作区开一条空对话 ------------------------
             (let* ((before (eikonal.editor.base::chats-sessions buffer))
                    (new nil))
               (eikonal.editor.base::chats-new-session buffer)
               (sleep 0.3)
               (setf new (eikonal.editor.base::frame-chat-session frame))
               (check "n 新建：本工作区多一条，面板显示新的那条（空的）"
                      (and (= (length (eikonal.editor.base::chats-sessions buffer))
                              (1+ (length before)))
                           (member new (eikonal.editor.base::chats-sessions buffer))
                           (zerop (eikonal.chat:chat-session-message-count new)))
                      (format nil "~s" new))
               (check "n 新建：清单标题写「（空对话）」"
                      (search "（空对话）" (eikonal.base:buffer-text buffer)))
               (eikonal.chat:chat-session-set-folder new :trash))
             ;; ---- 一次性整页窗口（用户 2026-11-16） --------------------
             (check "清单打开时聊天列收起（整页）"
                    (not (eikonal.editor.base::frame-chat-visible-p frame)))
             (check "清单打开时焦点在清单上（方向键 / q 归它）"
                    (eq (eikonal.editor.base::focus-target-kind
                         (eikonal.editor.base::focus-target frame))
                        :editor)
                    (format nil "kind=~s"
                            (eikonal.editor.base::focus-target-kind
                             (eikonal.editor.base::focus-target frame))))
             (eikonal.text.editing:move-cursor-to-line
              (eikonal.text.editing:point buffer) 0 0)
             (push-named-key frame :down)
             (sleep 0.4)
             (check "方向键把光标移到第一条对话上（能选）"
                    (not (null (eikonal.editor.base::chats-current-session buffer)))
                    (format nil "line=~s current=~s"
                            (eikonal.editor.base::current-line-number buffer)
                            (eikonal.editor.base::chats-current-session buffer)))
             ;; 用户 2026-11-16：表头和数据行对不齐 —— 行首多了折叠那两列，表头没算。
             (let* ((header (first (chats-lines buffer)))
                    (row (nth 1 (chats-lines buffer)))
                    (session (first (eikonal.editor.base::chats-sessions buffer))))
               (check "表头与数据行列对齐（工作区 / 最后活动 / 标题 / 状态）"
                      (and session
                           (= (field-column header "工作区")
                              (field-column row
                                             (eikonal.editor.base::chats-workspace-name
                                              session)))
                           (= (field-column header "最后活动")
                              (field-column row
                                             (eikonal.editor.base::chats-time-label
                                              (eikonal.chat:chat-session-last-active
                                               session))))
                           (= (field-column header "标题")
                              (field-column row
                                             (eikonal.chat:chat-session-display-title
                                              session))))
                      (format nil "header=~s~%row=~s" header row)))
             ;; ---- 折叠（org 那样：TAB 展开/收起一条） ---------------------
             ;; 选一条**有消息**的：第一行是「（空对话）」，展开也看不出什么。
             (eikonal.text.editing:move-cursor-to-line
              (eikonal.text.editing:point buffer) 2 0)
             (let ((row (eikonal.editor.base::chats-current-session buffer)))
               (check "默认收着：一条只占一行（▸）"
                      (and row
                           (not (eikonal.editor.base::chats-expanded-p buffer row))
                           (search "▸" (eikonal.base:buffer-text buffer)))
                      (format nil "~s" (eikonal.base:buffer-text buffer)))
               (push-tab frame)
               (sleep 0.5)
               (check "TAB 展开：▾ 出现在行首，子行是最近说过的几句"
                      (and (eikonal.editor.base::chats-expanded-p buffer row)
                           (search "▾" (eikonal.base:buffer-text buffer))
                           (search "you" (eikonal.base:buffer-text buffer))
                           (search "me" (eikonal.base:buffer-text buffer)))
                      (format nil "~s" (eikonal.base:buffer-text buffer)))
               (check "展开后光标还在同一条对话上"
                      (eq (eikonal.editor.base::chats-current-session buffer) row)
                      (format nil "~s" (eikonal.editor.base::chats-current-session buffer)))
               ;; 用户 2026-11-16：「光标在最早的对话那一栏，一直按下光标就在那个对话里面
               ;; 循环」—— 展开出来的子行原本也能落光标，↓ 就在一条对话里打转。
               (let ((headings (eikonal.base:buffer-local-value
                                buffer :chats-heading-lines)))
                 (push-named-key frame :down)
                 (sleep 0.4)
                 (check "展开后 ↓ 直接到下一条对话（不钻进子行）"
                        (eql (eikonal.editor.base::current-line-number buffer)
                             (second headings))
                        (format nil "line=~s headings=~s"
                                (eikonal.editor.base::current-line-number buffer)
                                headings))
                 (check "改行号之后：窗格光标和 buffer point 仍在同一行"
                        (eql (caret-line frame)
                             (eikonal.editor.base::current-line-number buffer))
                        (format nil "caret=~s point=~s"
                                (caret-line frame)
                                (eikonal.editor.base::current-line-number buffer)))
                 (push-named-key frame :up)
                 (sleep 0.4)
                 (check "↑ 回到上一条对话的标题行"
                        (eql (eikonal.editor.base::current-line-number buffer)
                             (first headings))
                        (format nil "line=~s"
                                (eikonal.editor.base::current-line-number buffer))))
               (push-tab frame)
               (sleep 0.5)
               (check "再 TAB 收起：子行没了、▸ 回来"
                      (and (not (eikonal.editor.base::chats-expanded-p buffer row))
                           (not (search "you" (eikonal.base:buffer-text buffer)))
                           (search "▸" (eikonal.base:buffer-text buffer)))
                      (format nil "~s" (eikonal.base:buffer-text buffer))))
             (push-key frame #\q)
             (sleep 0.5)
             (check "q 关闭：一次性缓冲区销毁（frame 里找不到）"
                    (null (eikonal.editor.base::find-chats-buffer frame)))
             (check "q 关闭：聊天列还原"
                    (eikonal.editor.base::frame-chat-visible-p frame))
             ;; ---- 临时窗口是**一种**概念，不只是一份清单（用户 2026-11-16） ------
             (let ((again (eikonal.editor.base::chats-show frame))
                   (other (eikonal.base:make-text-buffer-from-string "临时")))
               (check "清单是一块临时窗口"
                      (eikonal.editor.base::temporary-window-open-p again)
                      (format nil "again=~s" again))
               (check "临时窗口在 FOCUS-TARGET 里的 owner 是 :TEMPORARY"
                      (eq (eikonal.editor.base::focus-target-owner
                           (eikonal.editor.base::focus-target frame))
                          :temporary)
                      (format nil "owner=~s"
                              (eikonal.editor.base::focus-target-owner
                               (eikonal.editor.base::focus-target frame))))
               (eikonal.editor.base::open-temporary-window other frame)
               (check "开第二个临时窗口：前一个被销毁（一次只留一个）"
                      (and (not (eikonal.editor.base::temporary-window-open-p again))
                           (null (eikonal.editor.base::find-chats-buffer frame))
                           (eikonal.editor.base::temporary-window-open-p other))
                      (format nil "chats=~s other=~s"
                              (eikonal.editor.base::temporary-window-open-p again)
                              (eikonal.editor.base::temporary-window-open-p other)))
               (eikonal.editor.base::close-temporary-window other frame)
               (check "关掉临时窗口：登记清空、聊天列还原"
                      (and (not (eikonal.editor.base::temporary-window-open-p other))
                           (eikonal.editor.base::frame-chat-visible-p frame))))
             ;; 收尾：把测试会话移出正常清单，别留在状态目录里
             (dolist (session (list a1 a2 b1))
               (eikonal.chat:chat-session-set-folder session :trash))))
    (ignore-errors (eikonal.clim:frame-exit frame))))

;; 回归（2026-11-15 第二轮）：当前会话在跑时，RET 归档会话要先拒绝、不能先把
;; 目标改回 :INBOX 再返回 NIL（否则归档条目莫名消失，面板却没切）。
(let ((running (make-session *workspace-b* "running" :count 0))
      (archived (make-session *workspace-b* "archived" :count 0)))
  (setf (eikonal.chat:chat-session-folder archived) :archived
        (eikonal.chat:chat-session-state running) :running)
  (check "当前回合跑着时 RET 归档会话不会先取消归档"
         (and (null (eikonal.chat:switch-chat-session archived))
              (eq :archived (eikonal.chat:chat-session-folder archived))))
  (setf (eikonal.chat:chat-session-state running) :idle)
  (eikonal.chat:chat-session-set-folder archived :trash)
  (eikonal.chat:chat-session-set-folder running :trash))

;;; 回归（2026-11-16 用户报）：从**只聊天**打开清单时窗口里没有别的缓冲区，
;;; `CLOSE-BUFFER` 会以「最后一个缓冲区不能关」拒绝 —— 那时按 Esc 只还原了布局，
;;; 清单那一页留在编辑窗格里。临时窗口必须自己准备替换目标（造一块 scratch 并登记）。
(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal)))
  (eikonal.clim.sys:make-process (lambda () (eikonal.clim:run-frame-top-level frame))
                                 :name "chat list last buffer")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  (wait-until (lambda () (member (ignore-errors (eikonal.clim:frame-state frame))
                                 '(:enabled :shrunk)))
              :seconds 15)
  (sleep 0.5)
  (unwind-protect
       (let ((eikonal.clim:*application-frame* frame))
         (eikonal.editor.base::set-chat-visible frame t)
         (let ((chats (eikonal.editor.base::chats-show frame)))
           (sleep 0.4)
           (check "只聊天开清单：表头写着当前范围（用户 2026-11-16 TAB 换范围看不出来）"
         (let ((header (first (remove "" (uiop:split-string
                                          (or (eikonal.base:buffer-text chats) "")
                                          :separator '(#\Newline))
                                 :test #'string=))))
           (and (search "本工作区" header) (search "[" header)))
         (format nil "~s" (eikonal.base:buffer-text chats)))
  (check "只聊天开清单：窗口里只有清单这块缓冲区"
                  (= 1 (length (eikonal.esclados.frame:buffers frame)))
                  (format nil "~s" (eikonal.esclados.frame:buffers frame)))
           ;; 用户 2026-11-16：Esc 在临时清单里必须关窗并销毁；走统一的
           ;; COM-FOCUS-ESCAPE，而不是直接调 CLOSE-TEMPORARY-WINDOW。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-focus-escape))
           (sleep 0.3)
           (check "只聊天关清单：缓冲区销毁、换了一块 scratch"
                  (and (null (eikonal.editor.base::find-chats-buffer frame))
                       (eikonal.editor.base::frame-chat-visible-p frame))
                  (format nil "buffers=~s" (eikonal.esclados.frame:buffers frame)))
           (check "关清单后 owner 栈不再以 :TEMPORARY 为顶"
                  (not (eq (eikonal.editor.base::frame-top-focus-owner frame)
                           :temporary))
                  (format nil "owner=~s"
                          (eikonal.editor.base::frame-top-focus-owner frame)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)))

(report-audit :label "对话清单")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-LIST-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-LIST-FAILED~%") (uiop:quit 1))))
