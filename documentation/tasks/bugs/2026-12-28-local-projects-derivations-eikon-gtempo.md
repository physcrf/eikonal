# 2026-12-28 复制到 local-projects 的 derivations.eikon 打开后聊天框仍是 gtempo 那份的对话（锚点继承取最靠根）

- 状态：closed（ticket `20261228-203000-9461`）
- 用户报告：把 ~/Projects/gtempo/paper13 里的 derivations.eikon 复制到 ~/.quicklisp/local-projects，用 Eikonal 打开 local-projects 那份，聊天框显示的内容与打开 gtempo 那份时一样，工作区疑似串台。
- 种类：layer
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |
## 验收

- probe：（未登记）
- 父提交：（未登记）
- 证据：（未登记）
- commits：78eaa5e3

## 备注

根因：INHERIT-CHAT-ANCHOR 取最靠根祖先（最后一个命中），~ 有会话时把 ~ 下面所有文件都收进家目录工作区。live 读：chat-anchor-for-path 对两个路径都返回 #P"/home/crf/"。修法改为最近（最具体）祖先。探针 dev/probes/check-chat-anchor-nearest.lisp：HEAD^ 红（返回 home/）、HEAD 绿（4/4）。commit 78eaa5e3。
