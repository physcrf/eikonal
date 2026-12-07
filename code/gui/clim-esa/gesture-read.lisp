;;; 共享的裸手势读取/规整：迷你缓冲、M-x 参数读取、提问面板共用。
;;;
;;; K4：这些函数原先住在 CHAT-INPUT-MINIBUFFER.LISP 里，别的读键路径也 import 它们；
;;; 现在单独成文件，读键形状（字符/键名/事件对象）只有这一份解释。
(cl:in-package #:eikonal.editor.base)

(defun gesture-character (gesture)
  "GESTURE 里那个**字符**；不是字符手势（键名、没有字符的事件）给 NIL。

**别只看 `CHARACTERP`**：真键盘上带 Shift 的字符（`#\\A`、`#\\!`，以及输入法在按住
Shift 时交出来的 `（`）在后端那边是**事件对象**，字符挂在 `KEYBOARD-EVENT-CHARACTER`
上而不是手势本身 —— SDL2 的 textinput 事件按当时的修饰键态构造，Shift 还按着就带着
Shift 位；命令表匹配会把 Shift 位清掉（见 CLIM 的 `EVENT-MATCHES-GESTURE-P`），
可「没人绑过的字符」这条回调拿到的是事件对象。只认 `CHARACTERP` 的话，按住 Shift 打
出来的非 ASCII 字（中文全角括号就是）会被当成认不出，报成「NIL is not bound」。"
  (typecase gesture
    (character gesture)
    (eikonal.clim:keyboard-event (eikonal.clim:keyboard-event-character gesture))
    (t nil)))

(defun gesture-command-modifier-p (gesture)
  "GESTURE 是不是带 Control/Meta/Super/Hyper 的键盘事件。

Shift 不算：Shift+A / 中文全角括号仍然是可以输入的字符。Control/Meta 之类的组合没有
绑定命令时不能退化成「把字符插进去」——C-f 应该报 C-f is not bound，而不是输入 f。
"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      (logior eikonal.clim.internals::+control-key+
                              eikonal.clim.internals::+meta-key+
                              eikonal.clim.internals::+super-key+
                              eikonal.clim.internals::+hyper-key+)))))

(defun gesture-char-or-key-name (gesture)
  "把手势规整成「字符或键名关键字」；认不出给 NIL。

**真键盘与合成按键送来的形状不一样**，读行那条路三种都要认：

  * 合成按键（`PUSH-KEY` / `DISTRIBUTE-EVENT`）自己带着 `:KEY-CHARACTER`，读手势直接拿到
    **字符**（`#\\Return` 之类）；
  * 真键盘上，SDL2 后端只给**编辑键**补字符（它自己的 `*KEY-NAME->CHARACTER*`：Return /
    Backspace / Tab / Delete），**小键盘回车之类没有那一格** —— 那种手势就是**键名**
    （`:KP-ENTER`），而且 `ACTIVATION-GESTURE-P` 也未必认；
  * 别的后端（或 CLIM 直接把事件交出来时）还可能是**事件对象**本身。

少了这一手，前两种里没被认出的那一半会被 `COND` 默默丢掉 —— 表现就是「字打进去了、
按回车没反应」（用户报的正是这个：那一问的答案是 `selected: []`、`custom: \"111111\"`，
前面几次回车全被吃掉，最后一次才把攒着的一行交上去）。"
  (cond ((gesture-character gesture))
        ((and (symbolp gesture) (keywordp gesture)) gesture)
        ((typep gesture 'eikonal.clim:keyboard-event)
         (eikonal.clim:keyboard-event-key-name gesture))
        (t nil)))

(defun gesture-control-key-p (gesture key-names)
  "GESTURE 是不是按着 Control 的 KEY-NAMES 之一（例如 C-n / C-p）。

迷你缓冲读的是裸手势，不是命令表；控制键在这里没有修饰键信息就分不出来（会当成可打印
字符打进去），所以从事件对象上读 `EVENT-MODIFIER-STATE`。"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      eikonal.clim.internals::+control-key+))
       ;; 键名的读法不固定（`:N` / `:n` 都见过），按符号名不分大小写比。
       (some (lambda (name)
               (string-equal (symbol-name
                              (eikonal.clim:keyboard-event-key-name gesture))
                             (symbol-name name)))
             key-names)))

(defun gesture-meta-key-p (gesture key-names)
  "GESTURE 是不是按着 Meta 的 KEY-NAMES 之一（例如 M-p / M-n）。"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      eikonal.clim.internals::+meta-key+))
       (some (lambda (name)
               (string-equal (symbol-name
                              (eikonal.clim:keyboard-event-key-name gesture))
                             (symbol-name name)))
             key-names)))

