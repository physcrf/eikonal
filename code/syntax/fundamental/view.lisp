;;; 基础视图：VIEW 是 BASE:VIEW 的子类，构造时按缓冲区的模式建立 ANALYZER，
;;; 视图名为 "fundamental"。
;;;
;;; 分析器由 `MAKE-MODE-ANALYZER` 决定：模式可以声明 `:ANALYZER-CLASS`，也可以直接
;;; 给这个泛型写方法（语言模式通常连视图类一起子类化）。
(cl:in-package #:eikonal.syntax.fundamental)

(defgeneric make-mode-analyzer (mode buffer)
  (:documentation "给 BUFFER 造分析器；MODE 是它的模式（可能 NIL）。

默认：模式声明了 `BASE:MODE-ANALYZER-CLASS` 就用它，否则用基础 `ANALYZER`。
需要按缓冲区初始化自己的解析状态就特化这个方法（或声明一个分析器类）。"))

(defmethod make-mode-analyzer ((mode base:mode) buffer)
  (let ((class (base:mode-analyzer-class mode)))
    (if class
        (make-instance class :buffer buffer)
        (make-instance 'analyzer :buffer buffer))))

(defmethod make-mode-analyzer ((mode null) buffer)
  (make-instance 'analyzer :buffer buffer))

(defclass view (base:view) ())

(defmethod initialize-instance :after ((instance view) &key buffer)
  (let ((analyzer (make-mode-analyzer (and buffer (base:buffer-mode buffer))
                                      buffer)))
    (reinitialize-instance instance :analyzer analyzer)))

(defmethod base:view-name ((view view))
  "fundamental")
