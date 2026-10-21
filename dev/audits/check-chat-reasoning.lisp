;;; 审计 18：思考过程的略缩框（状态那一半）。
;;;
;;; 用户报「思考过程太长了」。面板因此把思考画成一个框：默认略缩成一行「N 行 / M 字」，
;;; 点那个框展开，再点一下收回；`C-x t` 是「全部展开 / 全部收起」。这一份验的是**不开窗
;;; 就能验的**那一半：
;;;
;;;   1. 略缩说法怎么算（两端空白不算，行数是正文自己的行数）；
;;;   2. 默认全部略缩；展开状态**按消息对象**记，翻一条不动别的；翻两下回到原样；
;;;   3. 全部展开 / 全部收起：只要还有收着的就全展开，否则全收起；
;;;   4. 只有思考消息参与（同会话里的正文、工具消息不受影响）；
;;;   5. 行级展开（2026-10-13）：一串过程内容自己的状态与里面每条成员的状态分成两格记，
;;;      翻整串不动成员，翻成员不动整串；`C-x t` 两批都管。
;;;
;;; 「画出来与点得中」那一半要真窗口，在 dev/repl/probe-chat-panel.lisp 里。
;;;
;;;   sbcl --non-interactive --load check-chat-reasoning.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun reasoning (text)
  (eikonal.chat:make-chat-message :assistant text :kind :reasoning))

;;; ---------------------------------------------------------------------------
;;; 1. 略缩说法
;;; ---------------------------------------------------------------------------

(check "略缩说法：行数与字数"
       (string= "3 行 / 13 字"
                (eikonal.editor.base::chat-reasoning-summary
                 (format nil "one~%two~%three")))
       (eikonal.editor.base::chat-reasoning-summary (format nil "one~%two~%three")))

(check "略缩说法：两端空白不算（模型常把整段包在一串换行里）"
       (string= "1 行 / 3 字"
                (eikonal.editor.base::chat-reasoning-summary
                 (format nil "~%~%one~%~%"))))

(check "略缩说法：空正文是 0 行 0 字"
       (and (string= "0 行 / 0 字" (eikonal.editor.base::chat-reasoning-summary ""))
            (string= "0 行 / 0 字"
                     (eikonal.editor.base::chat-reasoning-summary
                      (format nil "   ~%  ")))))

;;; ---------------------------------------------------------------------------
;;; 2. 默认略缩；展开状态按消息记
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (first (eikonal.chat:chat-append-message session :assistant
                                                (format nil "one~%two")
                                                :kind :reasoning))
       (second (eikonal.chat:chat-append-message session :assistant
                                                 "three"
                                                 :kind :reasoning))
       (plain (eikonal.chat:chat-append-message session :assistant
                                                "the answer"
                                                :kind :text)))
  (check "默认全部略缩"
         (and (not (eikonal.editor.base::chat-reasoning-expanded-p first))
              (not (eikonal.editor.base::chat-reasoning-expanded-p second))))
  (check "只挑思考消息，按时间顺序"
         (equal (eikonal.editor.base::reasoning-messages session) (list first second)))
  (check "展开一条只翻那一条"
         (and (eikonal.editor.base::toggle-chat-reasoning first)
              (eikonal.editor.base::chat-reasoning-expanded-p first)
              (not (eikonal.editor.base::chat-reasoning-expanded-p second))))
  (check "再翻一下收回去"
         (and (not (eikonal.editor.base::toggle-chat-reasoning first))
              (not (eikonal.editor.base::chat-reasoning-expanded-p first))))
  (check "显式设成展开 / 略缩"
         (and (eikonal.editor.base::set-chat-reasoning-expanded first t)
              (eikonal.editor.base::chat-reasoning-expanded-p first)
              (not (eikonal.editor.base::set-chat-reasoning-expanded first nil))
              (not (eikonal.editor.base::chat-reasoning-expanded-p first))))
  (check "非思考消息不在那批里（正文不受影响）"
         (and (not (member plain (eikonal.editor.base::reasoning-messages session)))
              (not (eikonal.editor.base::chat-reasoning-expanded-p plain)))))

;;; 展开状态挂在**消息对象**上：同一条会话后来再长出来的思考不会继承前面那条的状态。
(let* ((session (eikonal.chat:make-chat-session))
       (first (eikonal.chat:chat-append-message session :assistant "one" :kind :reasoning)))
  (eikonal.editor.base::set-chat-reasoning-expanded first t)
  (let ((later (eikonal.chat:chat-append-message session :assistant
                                                 "two" :kind :reasoning)))
    (check "后长出来的那条是略缩的（状态不跟着位置跑）"
           (and (eikonal.editor.base::chat-reasoning-expanded-p first)
                (not (eikonal.editor.base::chat-reasoning-expanded-p later))))))

;;; ---------------------------------------------------------------------------
;;; 3. 全部展开 / 全部收起
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (first (eikonal.chat:chat-append-message session :assistant "one" :kind :reasoning))
       (second (eikonal.chat:chat-append-message session :assistant "two" :kind :reasoning)))
  (check "只要还有收着的，按一下全展开"
         (progn (eikonal.editor.base::toggle-all-chat-reasoning session)
                (and (eikonal.editor.base::chat-reasoning-expanded-p first)
                     (eikonal.editor.base::chat-reasoning-expanded-p second))))
  (check "再按一下全收起"
         (progn (eikonal.editor.base::toggle-all-chat-reasoning session)
                (and (not (eikonal.editor.base::chat-reasoning-expanded-p first))
                     (not (eikonal.editor.base::chat-reasoning-expanded-p second)))))
  (check "半开半合时按一下也全展开（不留半开半合）"
         (progn (eikonal.editor.base::set-chat-reasoning-expanded first t)
                (eikonal.editor.base::toggle-all-chat-reasoning session)
                (and (eikonal.editor.base::chat-reasoning-expanded-p first)
                     (eikonal.editor.base::chat-reasoning-expanded-p second))))
  (check "显式全收起"
         (progn (eikonal.editor.base::set-all-chat-reasoning-expanded session nil)
                (and (not (eikonal.editor.base::chat-reasoning-expanded-p first))
                     (not (eikonal.editor.base::chat-reasoning-expanded-p second))))))

;;; 一条思考都没有时，那个开关不该把别的东西也翻一遍。
(let* ((session (eikonal.chat:make-chat-session))
       (plain (eikonal.chat:chat-append-message session :assistant "answer" :kind :text)))
  (check "会话里没有思考时按一下什么也不做"
         (progn (eikonal.editor.base::toggle-all-chat-reasoning session)
                (not (eikonal.editor.base::chat-reasoning-expanded-p plain)))))

;;; ---------------------------------------------------------------------------
;;; 5. 行级展开（2026-10-13）：串自己的状态与里面每条成员的状态分开
;;; ---------------------------------------------------------------------------
;;;
;;; 一串过程内容打开之后，里面每条各自是一个折叠行（GUI 的 CHAT-DRAW-FOLDED-MEMBER）。
;;; 这里验的是**状态那一半**：整串与第一条不是同一个开关（键都是第一条消息，所以必须用
;;; 两张表）、翻一条不动别的、`C-x t` 两批都管、`FOLDABLE-MESSAGES` 不再只算串头。

(let* ((session (eikonal.chat:make-chat-session))
       (first (eikonal.chat:chat-append-message session :assistant "one" :kind :reasoning))
       (second (eikonal.chat:chat-append-message session :assistant "two" :kind :reasoning))
       (group (list first second)))
  (check "默认整串与里面每一条都收着"
         (and (not (eikonal.editor.base::chat-fold-item-expanded-p group))
              (not (eikonal.editor.base::chat-message-expanded-p first))
              (not (eikonal.editor.base::chat-message-expanded-p second))))
  (check "展开整串不动里面每一条（串与第一行不是同一个开关）"
         (and (eikonal.editor.base::toggle-chat-fold-item group)
              (eikonal.editor.base::chat-group-expanded-p first)
              (not (eikonal.editor.base::chat-message-expanded-p first))
              (not (eikonal.editor.base::chat-message-expanded-p second))))
  (check "单翻第一条：串还开着、第二条不动"
         (and (eikonal.editor.base::toggle-chat-message first)
              (eikonal.editor.base::chat-group-expanded-p first)
              (eikonal.editor.base::chat-message-expanded-p first)
              (not (eikonal.editor.base::chat-message-expanded-p second))))
  (check "整串收起：第一条自己的状态留着（再打开整串那条还开着）"
         (and (not (eikonal.editor.base::toggle-chat-group first))
              (not (eikonal.editor.base::chat-group-expanded-p first))
              (eikonal.editor.base::chat-message-expanded-p first)))
  (check "FOLDABLE-MESSAGES 现在每条成员都算，FOLDABLE-GROUPS 只列串头"
         (let ((foldable (eikonal.editor.base::foldable-messages session))
               (groups (eikonal.editor.base::foldable-groups session)))
           (and (member first foldable :test #'eq)
                (member second foldable :test #'eq)
                (equal groups (list first)))))
  (check "C-x t 全展开：串与里面每一条都开；再按一次全收"
         (and (eikonal.editor.base::toggle-all-chat-message-expanded session)
              (eikonal.editor.base::chat-group-expanded-p first)
              (eikonal.editor.base::chat-message-expanded-p first)
              (eikonal.editor.base::chat-message-expanded-p second)
              (not (eikonal.editor.base::toggle-all-chat-message-expanded session))
              (not (eikonal.editor.base::chat-group-expanded-p first))
              (not (eikonal.editor.base::chat-message-expanded-p first))
              (not (eikonal.editor.base::chat-message-expanded-p second)))))

;;; 折叠框配色（2026-10-12 起报错也并进折叠块）：整串里只要含报错就画红，普通过程串仍是灰。
(check "折叠框配色：一串里含报错就是红的（报错不再整段铺开，靠颜色提示）"
       (eq (eikonal.editor.base::chat-fold-item-ink
            (list (reasoning "想")
                  (eikonal.chat:make-chat-message
                   :assistant "boom" :kind :tool-result :error-p t)))
           eikonal.clim:+red+))
(check "折叠框配色：普通过程串是折叠灰（比正文淡、比原来的 +GRAY+ 深，见 +CHAT-FOLD-INK+）"
       (eq (eikonal.editor.base::chat-fold-item-ink (list (reasoning "想")))
           eikonal.editor.base::+chat-fold-ink+))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
