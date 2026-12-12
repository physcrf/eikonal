;;;; 全项目一键自检的顺序编排（GT1，2026-11-30）。
;;;;
;;;; 纯层套件先跑，再加载 eikonal.checks（会拉进 editor/CLIM）；原因见
;;;; eikonal.test.asd 的头注释。
(defpackage #:eikonal.test
  (:use #:cl)
  (:export #:run-all))

(in-package #:eikonal.test)

(defun run-all ()
  "跑纯层套件与 4 条核心检查；全绿返回 T。"
  (let ((document-ok
          (handler-case (eikonal.document.tests:run-document-tests)
            (error (condition)
              (format t "~&@@@ 失败 [eikonal.document/tests] ~a~%" condition)
              nil)))
        (typesetting-ok
          (handler-case (eikonal.typesetting.tests:run-typesetting-tests)
            (error (condition)
              (format t "~&@@@ 失败 [eikonal.typesetting/tests] ~a~%" condition)
              nil)))
        (chat-store-ok
          (handler-case (eikonal.chat.tests:run-chat-store-tests)
            (error (condition)
              (format t "~&@@@ 失败 [eikonal.chat/tests] ~a~%" condition)
              nil)))
        (focus-ok
          (handler-case (eikonal.focus.tests:run-focus-tests)
            (error (condition)
              (format t "~&@@@ 失败 [eikonal.focus/tests] ~a~%" condition)
              nil))))
    ;; 纯层跑完之后再加载 editor：typesetting 的 inline-object stub 不能被
    ;; CLIM 的同名方法覆盖。
    (asdf:load-system "eikonal.checks")
    (let ((checks-ok (uiop:symbol-call :eikonal.checks :run-dev-checks)))
      (and document-ok typesetting-ok chat-store-ok focus-ok checks-ok))))
