# dev/repro — 每个 bug 的最小复现

GT1（2026-11-30）拆掉批处理门禁后，修 bug 的入口从「加一条审计」改成「先留一个能红的
最小脚本」：

1. 修之前把复现写成 `dev/repro/<kt>-<短名>.lisp`，跑一次确认它红；
2. 修完再跑，确认它绿；脚本留在仓库里，`git log` 与后来的读者都能顺着它回到现场；
3. 能收敛成长期断言的，再挑 `dev/checks/` 里最接近的一条加 `check`；不要为一个 bug
   新建一个门禁。

脚本约定：

- 开头 `(load (merge-pathnames "../bootstrap.lisp" *load-truename*))`；
- 需要窗口栈时自己设 `SDL_VIDEODRIVER=offscreen` 与 `EIKONAL_AUTOSAVE=0`；
- 结论打 `@@@` 行，失败 `(uiop:quit 1)`；
- 文件头写：哪个 bug、期望与实际、跑法。

```sh
sbcl --non-interactive --load dev/repro/<名字>.lisp
```
