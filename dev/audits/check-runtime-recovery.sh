#!/bin/sh
# 破坏性演练：进程 A 毒化 image，进程 B 全新启动并验证恢复。
# 这是 E4a 判据里「有且仅有一次 eval 把 image 弄坏、且能靠重启恢复」的证据。
# 由 dev/check-all.sh 的 run_audit 调用；输出沿用 @@@ 协议。
set -u
dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
sbcl_bin=${SBCL:-sbcl}
ok=0

if "$sbcl_bin" --non-interactive --load "$dir/runtime-recovery-poison.lisp" 2>&1 \
     | grep -q '@@@ DRILL-POISONED'; then
    echo "@@@ 通过 一次性进程被毒化"
else
    echo "@@@ 失败 毒化没有生效"
    ok=1
fi

if "$sbcl_bin" --non-interactive --load "$dir/runtime-recovery-check.lisp" 2>&1 \
     | grep -q '@@@ RECOVERED'; then
    echo "@@@ 通过 新进程恢复"
else
    echo "@@@ 失败 新进程没有恢复"
    ok=1
fi

if [ "$ok" -eq 0 ]; then
    echo "@@@ 检查数 = 2，失败数 = 0"
    echo "@@@ RUNTIME-RECOVERY-OK"
    exit 0
else
    echo "@@@ 失败数 = 1"
    exit 1
fi
