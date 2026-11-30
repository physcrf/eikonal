;; dev/audits/revision-keys.sexp --- document-revision 使用点分类（Q2-A2）
;;
;; 规则见 documentation/document-model.md §2.8「缓存键：revision 还是 edit-epoch」。
;; 每个在 code/ 里出现 document-revision 的文件都必须在这里登记；新增使用点
;; 不登记就会红（check-revision-keys）。类别只有两种：
;;
;;   :rev   —— 提交后才算数：CAS / 落盘 / 自省快照 / 定义与导出
;;   :epoch —— 绘制与派生视图：事务内的编辑也必须让缓存失效
;;   :test  —— 测试代码（断言 revision/epoch 语义）；不算缓存键决策，只能出现在 test/ 下
;;
;; :epoch 的文件还必须真的引用 document-edit-epoch（否则就是「登记了却没用」）。
(:format 1
 :updated "2026-11-10"
 :files
 ((:path "code/api/packages.lisp"
   :category :rev
   :note "eikonal.api 的导出表")
  (:path "code/chat/harness/harness-tool-registration.lisp"
   :category :rev
   :note "editor-edit 的 expect-revision 参数说明（CAS）")
  (:path "code/document/notify.lisp"
   :category :rev
   :note "写入点：事务提交时 incf")
  (:path "code/document/packages.lisp"
   :category :rev
   :note "协议包导出")
  (:path "code/document/protocol-document.lisp"
   :category :rev
   :note "defgeneric / 默认方法")
  (:path "code/document/simple-document.lisp"
   :category :rev
   :note "槽与访问器")
  (:path "code/gui/clim-esa/autosave.lisp"
   :category :rev
   :note "落盘快照与「跳过未变化」判断")
  (:path "code/gui/clim-esa/document-surface-layout.lisp"
   :category :epoch
   :note "版面缓存键；edit-epoch 是主键，revision 留作提交态冗余校验")
  (:path "code/gui/clim-esa/editor-edit-apply.lisp"
   :category :rev
   :note "CAS 检查与调用报告的 before/after")
  (:path "code/gui/clim-esa/editor-tools.lisp"
   :category :rev
   :note "取当前 revision 当 expect-revision")
  (:path "code/gui/clim-esa/gui-frame.lisp"
   :category :rev
   :note "buffer 自省快照")
  (:path "code/gui/clim-esa/platform.lisp"
   :category :rev
   :note "platform 自省快照（agent/工具看到的内容版本）")
  (:path "code/document/test/packages.lisp"
   :category :test
   :note "测试包 import 了 document-revision")
  (:path "code/document/test/protocol.lisp"
   :category :test
   :note "断言「revision 只在提交时前进、edit-epoch 每次编辑就前进」")
  (:path "code/typesetting/engine-document.lisp"
   :category :epoch
   :note "排版缓存键；edit-epoch 让事务内编辑也重排")))
