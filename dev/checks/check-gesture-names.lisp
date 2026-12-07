;;; 审计：手势 / 键名的显示与匹配（CM1 附带，2026-12-07）。
;;;
;;; 回答：用户按下的那个键，在**名字**和**匹配**两条路上有没有说清。
;;;
;;; 起因：作者按 `C-S-2`，迷你缓冲报 `C-2 is not bound` —— 一个他没按过的键名。
;;; 排查下来是同一把键的两处缺口：
;;;
;;;   1. **名字**：`TRANSLATE-NAME-AND-MODIFIERS` 的前缀表里没有 Shift，而能表达
;;;      Shift 的只有「字符已经把移位折进去」这一条路（`#\@`）。
;;;   2. **字符**：`standard-keys.lisp` 的标准键表里**从来没定义过数字键**（它自己
;;;      的头注释却列着 `:|2| #\@'、`:|6| #\^'…）。Ctrl 压掉 :TEXTINPUT 之后，
;;;      后端 `KEYBOARD-EVENT-CHARACTER-FROM-KEY' 查不到字符，事件既没有字符、
;;;      键名又是 `:|2|`：`(#\@ :control)` 的绑定永远匹配不到。
;;;
;;; 钉住的不变量：
;;;   1. 数字键在标准键表里，移位字符按 US 布局（`2→@`、`6→^`、`0→)`）；
;;;   2. 已被字符吸收的 Shift 不重复写（`C-@`，不是 `C-S-@`）；
;;;   3. 没被字符吸收的 Shift 必须写出来（`C-S-<backspace>`、`S-a`）；
;;;   4. 前缀顺序与 `HELP-MODIFIER-PREFIX' 一致（`C-M-S-`）。
;;;
;;;   sbcl --non-interactive --load check-gesture-names.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.esclados.utilities" :silent t))

(defun name-of (key-name modifiers)
  (eikonal.esclados.utils::translate-name-and-modifiers key-name modifiers))

(defun keysym-char (key-name modifiers)
  (eikonal.clim.internals::find-keysym-character key-name modifiers))

(defun key-press (key-name character modifiers)
  "合成一条按键事件：不挂 sheet，只用来问名字。"
  (make-instance 'eikonal.clim:key-press-event
                 :sheet nil :x 0 :y 0
                 :key-name key-name
                 :modifier-state modifiers
                 :key-character character))

(let ((control eikonal.clim:+control-key+)
      (shift eikonal.clim:+shift-key+)
      (meta eikonal.clim:+meta-key+))
  ;; ---- 1. 标准键表里的数字 ----
  (check "数字键已定义：:|2| 无修饰给 #\\2"
         (eql #\2 (keysym-char :|2| 0))
         (keysym-char :|2| 0))
  (check "Shift+2 给 #\\@（表里原本缺数字）"
         (eql #\@ (keysym-char :|2| shift))
         (keysym-char :|2| shift))
  (check "Ctrl+Shift+2 也拿得到字符 #\\@（Ctrl 压掉 :TEXTINPUT 时靠它）"
         (eql #\@ (keysym-char :|2| (logior control shift)))
         (keysym-char :|2| (logior control shift)))
  (check "US 布局的其它移位字符：6→^、0→)"
         (and (eql #\^ (keysym-char :|6| shift))
              (eql #\) (keysym-char :|0| shift)))
         (list (keysym-char :|6| shift) (keysym-char :|0| shift)))
  (check "字母不受影响：Shift+a 仍是 #\\A"
         (eql #\A (keysym-char :a shift))
         (keysym-char :a shift))

  ;; ---- 2. 名字：整条路（事件 → 名字） ----
  (check "C-S-2 的整条路显示 C-@（用户按的就是这个键）"
         (string= "C-@" (eikonal.esclados.utils:gesture-name
                         (key-press :|2| #\@ (logior control shift))))
         (eikonal.esclados.utils:gesture-name
          (key-press :|2| #\@ (logior control shift))))
  (check "没有字符可吸收时写出 Shift：C-S-<backspace>"
         (string= "C-S-<backspace>"
                  (eikonal.esclados.utils:gesture-name
                   (key-press :backspace nil (logior control shift))))
         (eikonal.esclados.utils:gesture-name
          (key-press :backspace nil (logior control shift))))
  (check "多字符键名走 <name> 写法，不是大写 PRINC"
         (string= "<kp-enter>"
                  (eikonal.esclados.utils:gesture-name
                   (key-press :kp-enter nil 0)))
         (eikonal.esclados.utils:gesture-name
          (key-press :kp-enter nil 0)))
  (check "已被字符吸收时不重复写：C-@ 而不是 C-S-@"
         (string= "C-@" (name-of #\@ control))
         (name-of #\@ control))
  (check "C-2 不变（没有 Shift 就没有 S-）"
         (string= "C-2" (name-of #\2 control))
         (name-of #\2 control))
  (check "Shift+a 没被吸收：S-a"
         (string= "S-a" (name-of #\a shift))
         (name-of #\a shift))
  (check "前缀顺序 C-S-（不是 S-C-）"
         (string= "C-S-" (subseq (name-of #\2 (logior control shift)) 0 4))
         (name-of #\2 (logior control shift)))
  (check "三修饰键：C-M-S-x"
         (string= "C-M-S-x" (name-of #\x (logior control meta shift)))
         (name-of #\x (logior control meta shift)))
  (check "列表方法（迷你缓冲/顶层消息走这条）同样带 Shift"
         (string= "C-S-2"
                  (eikonal.esclados.utils:gesture-name
                   (list :keyboard #\2 (logior control shift))))
         (eikonal.esclados.utils:gesture-name
          (list :keyboard #\2 (logior control shift))))
  (check "没有修饰键时只有键名"
         (string= "2" (name-of #\2 0))
         (name-of #\2 0)))

(report-audit :label "手势键名")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
