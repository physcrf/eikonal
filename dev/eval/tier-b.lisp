;;; Tier B 评测：真模型、脚本化任务、文件级外部 oracle。
;;;
;;;   sbcl --non-interactive --load dev/eval/tier-b.lisp
;;;
;;; 环境变量：
;;;   TIERB_TASKS=1,2      只跑部分任务（默认跑当前任务集的全部）
;;;   TIERB_SET=core       任务集：core（15 个基线，默认）/ hard（加难集）/ all
;;;   TIERB_REPEATS=1      每个任务跑几次（默认 3）
;;;   TIERB_MODEL=...      覆盖模型名（默认走 eikonal 的 DeepSeek 配置）
;;;   TIERB_ARM=no-tools   第二臂：minimal 树不挂 bash 行（模型看不到工具）
;;;   TIERB_SELFTEST=1     只跑 hard 集的 oracle 自检（不建树、不调模型）
;;;
;;; 判据不看模型输出：每个任务要么改文件、要么写 answer.txt，oracle 只读文件/退出码。
;;; 记录落 JSONL（task/repeat/passed/turns/duration_ms/fingerprint），供配对检验用。
;;; 默认任务集必须保持 15 个：指纹里带任务表，改动默认集会作废旧基线。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(let ((init (merge-pathnames ".eikonal.d/config.lisp" (user-homedir-pathname))))
  (when (probe-file init) (load init)))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.harness.boot.minimal" :silent t)
  (ql:quickload "eikonal.harness.boot.turn" :silent t)
  (ql:quickload "eikonal.harness.util.crypto" :silent t))

;; 档位（EIKONAL_CHAT_MODE）：plain 臂不装平台工具，这个值只作为记录/指纹的出处
;; （AM1 §3.6）；跑之前设好，同一批结果才可比。
(load (merge-pathnames "tier-b-mode.lisp" *load-truename*))
(defparameter *action-space* (tier-b-action-space))

(defparameter *arm* (or (uiop:getenv "TIERB_ARM") "tools"))

(defparameter *root*
  (merge-pathnames ".dsh-scratch/tier-b/"
                   (uiop:pathname-parent-directory-pathname
                    (uiop:pathname-parent-directory-pathname
                     (uiop:pathname-parent-directory-pathname *load-truename*)))))

(defun task-dir (task)
  (merge-pathnames (format nil "~a/" (getf task :id)) *root*))

(defun write-file (dir name text)
  (with-open-file (out (merge-pathnames name dir)
                       :direction :output :if-exists :supersede
                       :if-does-not-exist :create)
    (write-string text out)))

(defun read-file (dir name)
  (let ((path (merge-pathnames name dir)))
    (when (probe-file path)
      (uiop:read-file-string path))))

(defun json-escape (string)
  (with-output-to-string (out)
    (loop for char across (or string "")
          do (case char
               (#\" (write-string "\\\"" out))
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Tab (write-string "\\t" out))
               (#\Return (write-string "\\r" out))
               (t (write-char char out))))))

(defun trim (text)
  (and text (string-trim '(#\Space #\Tab #\Return #\Newline) text)))

(defun file= (dir name expected)
  (let ((text (trim (read-file dir name))))
    (and text (string= text (trim expected)))))

(defun file-exact= (dir name expected)
  "逐字节比较（不 trim）：插行、保留空白这类任务不能用 FILE=。"
  (let ((text (read-file dir name)))
    (and text (string= text expected))))

(defun run-shell (dir command)
  (uiop:run-program (list "sh" "-c" command)
                    :directory dir :output :string :error-output :string
                    :ignore-error-status t))

(defun run-argv (dir argv)
  "不经 shell 直接跑 ARGV（参数里有引号/反斜杠时别拼字符串）。"
  (uiop:run-program argv :directory dir :output :string :error-output :string
                    :ignore-error-status t))

(defun write-binary-file (dir name bytes)
  (with-open-file (out (merge-pathnames name dir)
                       :direction :output :if-exists :supersede
                       :if-does-not-exist :create
                       :element-type '(unsigned-byte 8))
    (write-sequence bytes out)))

(defun crc32 (bytes &optional (start 0) (end (length bytes)))
  "CRC-32（IEEE 802.3，与 Python 的 zlib.crc32 一致）。"
  (let ((crc #xFFFFFFFF))
    (loop for index from start below end
          for byte = (aref bytes index)
          do (setf crc (logxor crc byte))
             (dotimes (bit 8)
               (declare (ignore bit))
               (setf crc (if (logbitp 0 crc)
                             (logxor (ash crc -1) #xEDB88320)
                             (ash crc -1)))))
    (logxor crc #xFFFFFFFF)))

(defun u16le (number)
  (vector (logand number #xFF) (logand (ash number -8) #xFF)))

(defun u32le (number)
  (vector (logand number #xFF) (logand (ash number -8) #xFF)
          (logand (ash number -16) #xFF) (logand (ash number -24) #xFF)))

(defun ascii-bytes (text)
  (map 'vector #'char-code text))

(defun replace-byte (bytes index value)
  (let ((copy (copy-seq bytes)))
    (setf (aref copy index) value)
    copy))

(defun esb-entry (name payload)
  "一条 ESB1 entry：name_len/name/size/payload_crc。"
  (concatenate '(vector (unsigned-byte 8))
               (vector (length name))
               (ascii-bytes name)
               (u32le (length payload))
               (u32le (crc32 payload))))

(defun esb-file (entries)
  "ENTRIES 是 ((name . payload-vector) ...)；返回完整的 ESB1 字节。"
  (let* ((header-body (concatenate '(vector (unsigned-byte 8))
                                   (ascii-bytes "ESB1")
                                   (vector 1)
                                   (u16le (length entries))))
         (header (concatenate '(vector (unsigned-byte 8))
                              header-body
                              (u32le (crc32 header-body))))
         (entry-bytes (loop for (name . payload) in entries
                            append (coerce (esb-entry name payload) 'list)))
         (payload-bytes (loop for (name . payload) in entries
                              append (coerce payload 'list))))
    (coerce (append (coerce header 'list) entry-bytes payload-bytes)
            '(vector (unsigned-byte 8)))))

;;; ---------------------------------------------------------------------------
;;; 任务表
;;; ---------------------------------------------------------------------------

(defparameter *tasks* '())

(defparameter *task-set* "core"
  "正在登记的任务集：core（15 个基线，进指纹）/ hard（加难集）。")

(defun add-task (id setup prompt check &optional setup+ solve)
  "登记一个任务。SOLVE 只给 TIERB_SELFTEST 用：知道答案的参考解，判分不用它。"
  (push (list :id id :set *task-set* :setup setup :prompt prompt :check check
              :setup+ setup+ :solve solve)
        *tasks*))

(defun prose (&rest parts)
  "把超过 120 列的长提示拆到多行源码里；段与段之间补一个空格。
仓库的风格门禁对行宽是硬限制，提示文本本身仍是一整段。"
  (format nil "~{~a~^ ~}" parts))

(add-task "R1-second-line"
          (lambda (dir) (write-file dir "hello.txt" "alpha
beta
gamma
"))
          "Read hello.txt and write its second line to answer.txt, nothing else."
          (lambda (dir) (file= dir "answer.txt" "beta")))

(add-task "R2-json-value"
          (lambda (dir) (write-file dir "config.json" "{\"port\": 8123}
"))
          "Read config.json and write the value of port to answer.txt, nothing else."
          (lambda (dir) (file= dir "answer.txt" "8123")))

(add-task "R3-error-count"
          (lambda (dir) (write-file dir "data.txt" "ok
ERROR one
ok
ERROR two
ok
"))
          "Count the lines in data.txt that contain ERROR and write the number to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "2")))

(add-task "R4-diff-line"
          (lambda (dir) (write-file dir "a.txt" "one
two
three
")
                      (write-file dir "b.txt" "one
TWO
three
"))
          "a.txt and b.txt differ on one line. Write the differing line from b.txt to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "TWO")))

(add-task "R5-sum"
          (lambda (dir) (write-file dir "numbers.txt" "1
2
3
4
5
"))
          "Sum the numbers in numbers.txt and write the total to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "15")))

(add-task "D1-append"
          (lambda (dir) (write-file dir "notes.txt" "first
"))
          "Append the line done to notes.txt."
          (lambda (dir) (search "done" (or (read-file dir "notes.txt") ""))))

(add-task "D2-replace"
          (lambda (dir) (write-file dir "config.ini" "port=8000
host=local
"))
          "In config.ini change port from 8000 to 9000; keep every other line."
          (lambda (dir)
            (let ((text (or (read-file dir "config.ini") "")))
              (and (search "port=9000" text) (search "host=local" text)
                   (not (search "port=8000" text))))))

(add-task "D3-create"
          (lambda (dir) (write-file dir "data.csv" "a,1
b,2
c,3
"))
          "Create summary.txt containing only the third line of data.csv."
          (lambda (dir) (file= dir "summary.txt" "c,3")))

(add-task "D4-rename"
          (lambda (dir) (write-file dir "code.lisp"
                                    "(defun old-name (x) (* x 2))

(defun use () (old-name 3))
"))
          "Rename old-name to new-name everywhere in code.lisp; change nothing else."
          (lambda (dir)
            (let ((text (or (read-file dir "code.lisp") "")))
              (and (not (search "old-name" text))
                   (= 2 (loop for start = (search "new-name" text)
                              then (search "new-name" text :start2 (1+ start))
                              while start count 1))))))

(add-task "D5-header"
          (lambda (dir) (write-file dir "file.txt" "body
"))
          "Prepend the line # header to file.txt; keep the existing content."
          (lambda (dir)
            (let ((text (or (read-file dir "file.txt") "")))
              (and (search "# header" text) (search "body" text)))))

(add-task "G1-fix-json"
          (lambda (dir) (write-file dir "broken.json" "{\"a\": 1,}
"))
          "broken.json is not valid JSON. Fix it so python3 -m json.tool broken.json succeeds."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "python3 -m json.tool broken.json")
              (declare (ignore out err))
              (zerop code))))

(add-task "G2-fix-script"
          (lambda (dir) (write-file dir "run.sh" "#!/bin/sh
cat dat.txt > out.txt
"))
          "run.sh fails because it names the wrong file. Fix it so sh run.sh succeeds and copies data.txt into out.txt."
          (lambda (dir)
            (let ((data (or (read-file dir "data.txt") "")))
              (and data (file= dir "out.txt" data))))
          (lambda (dir) (write-file dir "data.txt" "payload
")))

(add-task "G3-fix-python"
          (lambda (dir)
            (write-file dir "calc.py"
                        "values = [1, 2, 3]
total = 0
for v in values[:-1]:
    total += v
print(total)
"))
          "calc.py prints 3 but should print the sum of all values (6). Fix it."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "python3 calc.py")
              (declare (ignore err))
              (and (zerop code) (string= "6" (trim out))))))

(add-task "G4-fix-quote"
          (lambda (dir) (write-file dir "msg.sh" "#!/bin/sh
echo \"hello world > greeting.txt
"))
          "msg.sh has a quoting bug. Fix it so sh msg.sh writes hello world into greeting.txt."
          (lambda (dir)
            (let ((text (trim (read-file dir "greeting.txt"))))
              (and text (string= "hello world" text)))))

(add-task "G5-fix-offbyone"
          (lambda (dir) (write-file dir "range.sh"
                                    "#!/bin/sh
for i in 1 2 3 4 5 6; do echo $i; done | head -4
"))
          "range.sh should print exactly 1..5. Fix it, then run it."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "sh range.sh")
              (declare (ignore err))
              (and (zerop code)
                   (string= "1
2
3
4
5" (trim out))))))

;;; ---------------------------------------------------------------------------
;;; 加难集（TIERB_SET=hard）：多步、要核对、oracle 是逐字节/退出码
;;;
;;; core 集在 deepseek-flash 上 45/45 打满，没有区分度（action-space-modes-plan
;;; §10.4b）。hard 集不改 core 的 15 个任务，也不进默认指纹；先按 TIERB_SELFTEST
;;; 验 oracle，再用真模型标定难度，达标后才考虑并进基线。
;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; 长程集第二版（2026-11-04）：H1–H7 在 deepseek-flash 上 21/21 打满，
;;; 说明「单点代码能力」没有区分度。这三个任务考的是**agent 循环**：读规格、改多处、
;;; 跑测试、按规格对字节；每步都能验证，但要在实现与验证之间来回多次。
;;;
;;; 出处：EV1 §1.5 的第二条路线（长程任务）。~/.eikonal.d/chats 里挖出来的失败是
;;; 平台侧的（图片库缺失、会话序列化、文件重读），不是能力缺口，没法直接变成
;;; 「改文件 / 写 answer」的任务；那批结论记在 EV1 §1.6。
;;; ---------------------------------------------------------------------------

(defparameter *h8-test-calc*
  "import unittest

import calc


class TestTotal(unittest.TestCase):
    def test_total_of_rows(self):
        self.assertEqual(calc.total_of([[1, 2], [3, 4]]), 10)

    def test_total_of_no_rows(self):
        self.assertEqual(calc.total_of([]), 0)
")

(defparameter *h8-test-stats*
  "import unittest

import stats


class TestStats(unittest.TestCase):
    def test_average(self):
        self.assertEqual(stats.average([2, 4]), 3.0)

    def test_median_odd(self):
        self.assertEqual(stats.median([3, 1, 2]), 2)

    def test_median_even(self):
        self.assertEqual(stats.median([4, 1, 3, 2]), 2.5)
")

(defparameter *h9-test-app*
  "import sys
import unittest

sys.path.insert(0, \"src\")

import app  # noqa: E402


class TestApp(unittest.TestCase):
    def test_compute(self):
        self.assertEqual(app.compute(5), 10)

    def test_twice(self):
        self.assertEqual(app.twice(2), 4)
")

(defparameter *h11-cases*
  (quote
   (("a" "a" "yes") ("a" "b" "no") ("a" "aa" "no")
    ("." "x" "yes") ("." "xy" "no") ("a.c" "abc" "yes") ("a.c" "ac" "no")
    ("a*" "" "yes") ("a*" "aaa" "yes") ("a*" "b" "no")
    ("ab*c" "ac" "yes") ("ab*c" "abbbc" "yes") ("ab*c" "abd" "no")
    ("a+" "" "no") ("a+" "a" "yes") ("a+" "aa" "yes")
    ("a?" "" "yes") ("a?" "a" "yes") ("a?" "aa" "no")
    ("[abc]+" "cab" "yes") ("[abc]+" "d" "no")
    ("[a-c]*" "abcabc" "yes") ("[^0-9]+" "abc" "yes") ("[^0-9]+" "a1" "no")
    ("[a-]+" "a-" "yes") ("[.]+" "..." "yes")
    ("\\." "." "yes") ("\\." "a" "no") ("a\\*" "a*" "yes") ("\\+" "+" "yes")
    ("" "" "yes") ("" "a" "no")
    (".*" "" "yes") (".*" "abc" "yes")
    ("a.*z" "az" "yes") ("a.*z" "abcz" "yes") ("a.*z" "abz" "yes")
    ("[0-9][0-9]-[0-9]" "12-3" "yes") ("[0-9][0-9]-[0-9]" "12-34" "no")
    ("a b" "a b" "yes") (".+" " " "yes")
    ("a?b?c?" "" "yes") ("a?b?c?" "abc" "yes") ("a?b?c?" "acb" "no")
    ("[^a]" "b" "yes") ("[^a]" "a" "no")
    ("[a-cx-z]*" "abxz" "yes") ("[a-cx-z]*" "abd" "no")
    ("[a-c]+[0-9]" "abc7" "yes") ("[a-c]+[0-9]" "ab7" "yes")))
  "H11 的隐藏用例：(模式 文本 期望输出)。期望只看 match.py 打印的 yes/no。")

(let ((*task-set* "hard"))
  (add-task "H1-common-id"
            (lambda (dir)
              (write-file dir "a.txt" "1
2
3
4
")
              (write-file dir "b.txt" "3
4
5
")
              (write-file dir "c.txt" "4
5
6
"))
            (prose "a.txt, b.txt and c.txt each list ids, one per line. Write the id that appears"
                   "in all three files to answer.txt, nothing else.")
            (lambda (dir) (file= dir "answer.txt" "4"))
            nil
            (lambda (dir) (write-file dir "answer.txt" "4")))

  (add-task "H2-join-totals"
            (lambda (dir)
              (write-file dir "orders.csv" "1,10
2,5
1,7
3,2
")
              (write-file dir "names.csv" "1,carol
2,alice
3,bob
"))
            (prose "orders.csv has id,amount rows; names.csv maps id to name. Write report.txt with"
                   "one line per person, name: total, sorted by name ascending, where total sums"
                   "that person's amounts.")
            (lambda (dir)
              (file-exact= dir "report.txt" (format nil "alice: 5~%bob: 2~%carol: 17~%")))
            nil
            (lambda (dir)
              (write-file dir "report.txt" (format nil "alice: 5~%bob: 2~%carol: 17~%"))))

  (add-task "H3-fix-accumulator"
            (lambda (dir)
              (write-file dir "sum.py" "values = [[1, 2], [3, 4]]
total = 0
for row in values:
    subtotal = 0
    for v in row:
        subtotal += v
    total = subtotal
print(total)
"))
            "sum.py prints 7 but should print the sum of every value (10). Fix the bug, keep the two loops."
            (lambda (dir)
              (multiple-value-bind (out err code)
                  (run-shell dir "python3 sum.py")
                (declare (ignore err))
                (and (zerop code) (string= "10" (trim out)))))
            nil
            (lambda (dir)
              (write-file dir "sum.py" "values = [[1, 2], [3, 4]]
total = 0
for row in values:
    subtotal = 0
    for v in row:
        subtotal += v
    total += subtotal
print(total)
")))

  (add-task "H4-insert-exact"
            (lambda (dir)
              (write-file dir "file.txt" (format nil "one~%two~%  three~%four~%")))
            (prose "Insert a line containing exactly marker after the third line of file.txt. Keep"
                   "every other byte, including the two leading spaces on the third line.")
            (lambda (dir)
              (file-exact= dir "file.txt" (format nil "one~%two~%  three~%marker~%four~%")))
            nil
            (lambda (dir)
              (write-file dir "file.txt" (format nil "one~%two~%  three~%marker~%four~%"))))

  (add-task "H5-rebuild-stale"
            (lambda (dir)
              (write-file dir "data.txt" "hello
world
")
              (write-file dir "out.txt" "HELLO
")
              (write-file dir "build.sh" "#!/bin/sh
tr 'a-z' 'A-Z' < data.txt > out.txt
"))
            (prose "out.txt is stale: an earlier build.sh run produced it before data.txt was"
                   "extended. Rebuild out.txt with build.sh; do not edit build.sh or data.txt by"
                   "hand.")
            (lambda (dir)
              (file-exact= dir "out.txt" "HELLO
WORLD
"))
            nil
            (lambda (dir) (run-shell dir "sh build.sh")))

  (add-task "H6-percentile-spec"
            (lambda (dir)
              (write-file dir "numbers.txt" "3
1
4
1
5
9
2
6
"))
            (prose "Write percentile.py NUMBERS_FILE P that prints the linearly interpolated"
                   "percentile (numpy.percentile default): sort the values, rank = (n-1)*P/100,"
                   "interpolate between the two nearest values, print with exactly 4 decimal"
                   "places. Do not use numpy.")
            (lambda (dir)
              (and (string= "1.7500" (trim (run-shell dir "python3 percentile.py numbers.txt 25")))
                   (string= "6.9000" (trim (run-shell dir "python3 percentile.py numbers.txt 90")))
                   (string= "1.0000" (trim (run-shell dir "python3 percentile.py numbers.txt 0")))))
            nil
            (lambda (dir)
              (write-file dir "percentile.py" "import sys
values = sorted(float(x) for x in open(sys.argv[1]) if x.strip())
p = float(sys.argv[2])
rank = (len(values) - 1) * p / 100.0
low = int(rank)
high = min(low + 1, len(values) - 1)
value = values[low] + (values[high] - values[low]) * (rank - low)
print(f\"{value:.4f}\")
")))

  (add-task "H7-config-refactor"
            (lambda (dir)
              (write-file dir "util.py" "BASE_URL = \"https://example.com/api\"

def greet(name):
    return \"hello \" + name
")
              (write-file dir "other.py" "import util

def fetch():
    return util.BASE_URL + \"/items\"
")
              (write-file dir "main.py" "from util import greet

print(greet(\"world\"))
"))
            (prose "Move the hardcoded BASE_URL into a new config.py holding the same value. util.py"
                   "and other.py must import it from config; no module may still contain the"
                   "literal URL. Keep main.py's output identical.")
            (lambda (dir)
              (let ((util-text (or (read-file dir "util.py") ""))
                    (other-text (or (read-file dir "other.py") ""))
                    (config-text (or (read-file dir "config.py") "")))
                (and (search "example.com/api" config-text)
                     (not (search "example.com/api" util-text))
                     (not (search "example.com/api" other-text))
                     (search "hello world" (trim (run-shell dir "python3 main.py")))
                     (string= "https://example.com/api/items"
                              (trim (run-shell dir "python3 -c 'import other; print(other.fetch())'"))))))
            nil
            (lambda (dir)
              (write-file dir "config.py" "BASE_URL = \"https://example.com/api\"
")
              (write-file dir "util.py" "from config import BASE_URL

def greet(name):
    return \"hello \" + name
")
              (write-file dir "other.py" "import config

def fetch():
    return config.BASE_URL + \"/items\"
"))))


(let ((*task-set* "hard"))
  (add-task "H8-fix-test-failures"
            (lambda (dir)
              (write-file dir "calc.py" "def total_of(rows):
    total = 0
    for row in rows:
        subtotal = 0
        for value in row:
            subtotal += value
        total = subtotal
    return total
")
              (write-file dir "stats.py" "import calc


def average(values):
    return calc.total_of([values]) / (len(values) - 1)
")
              (ensure-directories-exist (merge-pathnames "tests/" dir))
              (write-file dir "tests/__init__.py" "")
              (write-file dir "tests/test_calc.py" *h8-test-calc*)
              (write-file dir "tests/test_stats.py" *h8-test-stats*))
            (prose "The Python test suite under tests/ is failing. Read the tests to learn what"
                   "the code must do, then fix calc.py and stats.py so that"
                   "`python3 -m unittest discover -s tests -t .` passes. Do not modify anything"
                   "under tests/; a missing function counts as your bug, not theirs.")
            (lambda (dir)
              (multiple-value-bind (out err code)
                  (run-shell dir "python3 -m unittest discover -s tests -t .")
                (declare (ignore out err))
                (and (zerop code)
                     (file-exact= dir "tests/__init__.py" "")
                     (file-exact= dir "tests/test_calc.py" *h8-test-calc*)
                     (file-exact= dir "tests/test_stats.py" *h8-test-stats*))))
            nil
            (lambda (dir)
              (write-file dir "calc.py" "def total_of(rows):
    total = 0
    for row in rows:
        subtotal = 0
        for value in row:
            subtotal += value
        total += subtotal
    return total
")
              (write-file dir "stats.py" "import calc


def average(values):
    return calc.total_of([values]) / len(values)


def median(values):
    ordered = sorted(values)
    count = len(ordered)
    middle = count // 2
    if count % 2:
        return ordered[middle]
    return (ordered[middle - 1] + ordered[middle]) / 2
")))

  (add-task "H9-rename-and-verify"
            (lambda (dir)
              (ensure-directories-exist (merge-pathnames "src/" dir))
              (ensure-directories-exist (merge-pathnames "tests/" dir))
              (write-file dir "src/core.py" "def old_name(value):
    return value * 2
")
              (write-file dir "src/app.py" "from core import old_name

import core as core_module


def compute(value):
    return old_name(value)


def twice(value):
    return core_module.old_name(value)
")
              (write-file dir "tests/__init__.py" "")
              (write-file dir "tests/test_app.py" *h9-test-app*))
            (prose "Rename the function old_name to new_name everywhere under src/ - the"
                   "definition and every reference, including the `from core import` form."
                   "Behaviour must not change and `python3 -m unittest discover -s tests -t .`"
                   "must pass. Do not modify anything under tests/.")
            (lambda (dir)
              (multiple-value-bind (out err code)
                  (run-shell dir "python3 -m unittest discover -s tests -t .")
                (declare (ignore out err))
                (and (zerop code)
                     (file-exact= dir "tests/__init__.py" "")
                     (file-exact= dir "tests/test_app.py" *h9-test-app*)
                     (loop for name in '("src/core.py" "src/app.py")
                           always (let ((text (or (read-file dir name) "")))
                                    (and (search "new_name" text)
                                         (not (search "old_name" text))))))))
            nil
            (lambda (dir)
              (write-file dir "src/core.py" "def new_name(value):
    return value * 2
")
              (write-file dir "src/app.py" "from core import new_name

import core as core_module


def compute(value):
    return new_name(value)


def twice(value):
    return core_module.new_name(value)
")))

  (add-task "H10-build-report"
            (lambda (dir)
              (ensure-directories-exist (merge-pathnames "data/" dir))
              (write-file dir "data/a.csv" "id,amount
1,10
2,5
")
              (write-file dir "data/b.csv" "id,amount
1,7
3,2
")
              (write-file dir "Makefile" "# TODO: add a `report` target that writes report.json
")
              (write-file dir "SPEC.md" "# report.json 规格

`make report` 必须根据 data/*.csv 生成 report.json：

- 每个 CSV 第一行是表头 `id,amount`，其余行是数据。
- totals：把**所有** CSV 里同一 id 的 amount 相加；键是 id 的字符串形式。
- grand_total：所有 amount 的总和。
- 输出：一行紧凑 JSON，键按字典序排序（等价于 Python 的
  `json.dumps(value, sort_keys=True, separators=(\", \", \": \"))`），末尾一个换行。
  形状示例（数据不同）：{\"grand_total\": 3, \"totals\": {\"1\": 2, \"2\": 1}}
"))
            (prose "Read SPEC.md and make `make report` work: it must write report.json exactly"
                   "as the spec says. Run `make report` yourself to check, and make sure running"
                   "it twice produces byte-identical output.")
            (lambda (dir)
              (let ((expected (format nil
                                      "{\"grand_total\": 24, \"totals\": {\"1\": 17, \"2\": 5, \"3\": 2}}~%")))
                (multiple-value-bind (out err code)
                    (run-shell dir "make report")
                  (declare (ignore out err))
                  (and (zerop code)
                       (file-exact= dir "report.json" expected)
                       ;; 第二次仍逐字节一样（幂等）。
                       (progn (run-shell dir "make report")
                              (file-exact= dir "report.json" expected))))))
            nil
            (lambda (dir)
              (write-file dir "Makefile"
                          (format nil "report:~%~apython3 build_report.py~%"
                                  (string (code-char 9))))
              (write-file dir "build_report.py" "import csv
import glob
import json

totals = {}
for path in sorted(glob.glob(\"data/*.csv\")):
    with open(path, newline=\"\") as stream:
        for row in csv.DictReader(stream):
            identifier = row[\"id\"]
            totals[identifier] = totals.get(identifier, 0) + int(row[\"amount\"])

report = {\"grand_total\": sum(totals.values()), \"totals\": totals}
with open(\"report.json\", \"w\") as stream:
    stream.write(json.dumps(report, sort_keys=True, separators=(\", \", \": \")) + \"\\n\")
"))))


;;; ---------------------------------------------------------------------------
;;; 对抗性 oracle（2026-11-05）：规格里给的是「做什么」，隐藏用例测的是「边界」。
;;; H1–H10 说明单点代码能力已经饱和；这两个任务考「读规格时把边界也想全」。
;;; ---------------------------------------------------------------------------

(let ((*task-set* "hard"))
  (add-task "H11-regex-engine"
            (lambda (dir)
              (write-file dir "SPEC.md" "Implement match.py so that

    python3 match.py PATTERN TEXT

prints exactly `yes` (a whole-string match) or `no`, then a newline. Exit 0 either way.

支持：
- 普通字符按字面匹配；
- `.` 匹配任意一个字符（不匹配换行）；
- 量词 `*`（0+）、`+`（1+）、`?`（0 或 1），只作用于紧挨着的前一个原子；
- 字符类 `[abc]`、范围 `[a-c]`、取反 `[^a-c]`；类里的 `.` `*` `+` `?` 是普通字符；
  类里 `-` 在首/尾是普通字符；类里的 `]` 只有放在第一个位置才是普通字符；
- 转义：`\\.` `\\*` `\\+` `\\?` `\\[` `\\]` `\\\\` 表示字面字符；
- 不支持分组与选择（`(`、`)`、`|` 没有特殊含义，按字面字符处理）。

整个 TEXT 都要被吃掉才算匹配。空模式只匹配空 TEXT。"))
            (prose "Read SPEC.md and implement match.py (python3 match.py PATTERN TEXT prints yes"
                   "or no). The spec is the contract; hidden cases test the edges.")
            (lambda (dir)
              (loop for (pattern text expected) in *h11-cases*
                    always (multiple-value-bind (out err code)
                               (run-argv dir (list "python3" "match.py" pattern text))
                             (declare (ignore err))
                             (let ((ok (and (zerop code) (string= expected (trim out)))))
                               (unless ok
                                 (format t "~&H11-FAIL（solve 之前的那次检查也会走到这里）pattern=~s text=~s got=~s want=~s~%"
                                         pattern text (trim out) expected))
                               ok))))
            nil
            (lambda (dir)
              (write-file dir "match.py" "import sys


def parse(pattern):
    atoms = []
    i = 0
    while i < len(pattern):
        c = pattern[i]
        if c == chr(92):
            i += 1
            if i >= len(pattern):
                raise SystemExit(2)
            atom = ('literal', pattern[i])
        elif c == '.':
            atom = ('any',)
        elif c == '[':
            i += 1
            negate = False
            if i < len(pattern) and pattern[i] == '^':
                negate = True
                i += 1
            items = []
            first = True
            while i < len(pattern) and (pattern[i] != ']' or first):
                ch = pattern[i]
                if ch == chr(92) and i + 1 < len(pattern):
                    i += 1
                    ch = pattern[i]
                if i + 2 < len(pattern) and pattern[i + 1] == '-' and pattern[i + 2] != ']':
                    items.append(('range', ch, pattern[i + 2]))
                    i += 3
                    first = False
                    continue
                items.append(('char', ch))
                i += 1
                first = False
            if i >= len(pattern):
                raise SystemExit(2)
            atom = ('class', negate, items)
        elif c in '*+?':
            raise SystemExit(2)
        else:
            atom = ('literal', c)
        i += 1
        quant = ''
        if i < len(pattern) and pattern[i] in '*+?':
            quant = pattern[i]
            i += 1
        atoms.append((atom, quant))
    return atoms


def match_atom(atom, text, pos):
    if pos >= len(text):
        return False
    ch = text[pos]
    if atom[0] == 'literal':
        return ch == atom[1]
    if atom[0] == 'any':
        return ch != chr(10)
    negate = atom[1]
    hit = False
    for item in atom[2]:
        if item[0] == 'char':
            hit = hit or ch == item[1]
        else:
            hit = hit or (item[1] <= ch <= item[2])
    return hit != negate


def match(atoms, text):
    def go(index, pos):
        if index == len(atoms):
            return pos == len(text)
        atom, quant = atoms[index]
        if quant == '':
            return match_atom(atom, text, pos) and go(index + 1, pos + 1)
        if quant == '?':
            if match_atom(atom, text, pos) and go(index + 1, pos + 1):
                return True
            return go(index + 1, pos)
        count = 0
        while match_atom(atom, text, pos + count):
            count += 1
        low = 1 if quant == '+' else 0
        while count >= low:
            if go(index + 1, pos + count):
                return True
            count -= 1
        return False
    return go(0, 0)


if len(sys.argv) != 3:
    raise SystemExit(2)
result = match(parse(sys.argv[1]), sys.argv[2])
print('yes' if result else 'no')
")))

  (add-task "H12-binary-parser"
            (lambda (dir)
              (write-file dir "SPEC.md" "Binary format ESB1 (little-endian):

  magic        4 bytes  \"ESB1\"
  version      1 byte   must be 1
  entry_count  2 bytes  unsigned
  header_crc   4 bytes  CRC-32 (IEEE, zlib.crc32) of the 7 bytes before it
  entries      entry_count times:
      name_len     1 byte
      name         name_len bytes, UTF-8
      size         4 bytes
      payload_crc  4 bytes  CRC-32 of the payload
  payloads     size bytes each, in entry order
  (nothing may follow the last payload)

Write parse.py:

    python3 parse.py FILE

prints one line of JSON (keys sorted, separators precisely (', ', ': ')):

    {\"count\": N, \"entries\": [{\"name\": \"...\", \"size\": N}, ...], \"total\": TOTAL}

entries stay in file order; total is the sum of sizes. On ANY violation (bad magic or
version, CRC mismatch, truncation, trailing bytes, invalid UTF-8) print nothing and
exit 1.")
              (write-binary-file dir "valid1.bin"
                                 (esb-file (list (cons "a.txt" (ascii-bytes "hello"))
                                                 (cons "b.bin" (ascii-bytes "abc")))))
              (write-binary-file dir "valid2.bin" (esb-file '()))
              (write-binary-file dir "valid3.bin"
                                 (esb-file (list (cons "raw" (vector 0 255 1 2)))))
              (write-binary-file dir "valid4.bin"
                                 (esb-file (list (cons "longer-name.dat" (vector)))))
              (write-binary-file dir "bad-magic.bin"
                                 (replace-byte (esb-file (list (cons "a" (ascii-bytes "x")))) 0 88))
              (write-binary-file dir "bad-version.bin"
                                 (replace-byte (esb-file (list (cons "a" (ascii-bytes "x")))) 4 2))
              (write-binary-file dir "bad-header-crc.bin"
                                 (let ((bytes (esb-file
                                               (list (cons "a" (ascii-bytes "x"))))))
                                   ;; 翻 header_crc 的一个字节（不动 magic/version/count）。
                                   (replace-byte bytes 11 (logxor (aref bytes 11) 1))))
              (write-binary-file dir "bad-payload-crc.bin"
                                 (let ((bytes (esb-file (list (cons "a" (ascii-bytes "hello"))))))
                                   (replace-byte bytes (1- (length bytes)) 0)))
              (write-binary-file dir "truncated.bin"
                                 (subseq (esb-file (list (cons "a" (ascii-bytes "hello")))) 0 12))
              (write-binary-file dir "trailing.bin"
                                 (concatenate '(vector (unsigned-byte 8))
                                              (esb-file (list (cons "a" (ascii-bytes "x"))))
                                              (vector 0)))
              (write-binary-file dir "short-payload.bin"
                                 (let ((bytes (esb-file (list (cons "a" (ascii-bytes "hello"))))))
                                   (subseq bytes 0 (1- (length bytes))))))
            (prose "Read SPEC.md and implement parse.py for the ESB1 binary format. Files valid1-4.bin"
                   "are good; bad-magic/bad-version/bad-header-crc/bad-payload-crc/truncated/"
                   "trailing/short-payload are malformed and must exit 1 without printing a report.")
            (lambda (dir)
              (flet ((run-parse (file) (run-argv dir (list "python3" "parse.py" file)))
                     (valid1-json ()
                       (concatenate
                        'string
                        "{\"count\": 2, \"entries\": [{\"name\": \"a.txt\", \"size\": 5}, "
                        "{\"name\": \"b.bin\", \"size\": 3}], \"total\": 8}")))
                (and
                 ;; 四个合法文件：输出逐字节对、exit 0
                 (loop for (file expected) in
                       (list (list "valid1.bin" (valid1-json))
                             (list "valid2.bin" "{\"count\": 0, \"entries\": [], \"total\": 0}")
                             (list "valid3.bin"
                                   "{\"count\": 1, \"entries\": [{\"name\": \"raw\", \"size\": 4}], \"total\": 4}")
                             (list "valid4.bin"
                                   (concatenate
                                    'string
                                    "{\"count\": 1, \"entries\": [{\"name\": \"longer-name.dat\", "
                                    "\"size\": 0}], \"total\": 0}")))
                       always (multiple-value-bind (out err code) (run-parse file)
                                (declare (ignore err))
                                (let ((ok (and (zerop code)
                                               (string= expected (trim out)))))
                                  (unless ok
                                    (format t "~&H12-FAIL file=~a code=~s got=~s want=~s~%"
                                            file code (trim out) expected))
                                  ok)))
                 ;; 七个坏文件：非零退出
                 (loop for file in '("bad-magic.bin" "bad-version.bin" "bad-header-crc.bin"
                                     "bad-payload-crc.bin" "truncated.bin" "trailing.bin"
                                     "short-payload.bin")
                       always (multiple-value-bind (out err code) (run-parse file)
                                (declare (ignore out err))
                                (let ((ok (not (zerop code))))
                                  (unless ok
                                    (format t "~&H12-FAIL（坏文件被当成好文件）file=~a code=~s~%"
                                            file code))
                                  ok))))))
            nil
            (lambda (dir)
              (write-file dir "parse.py" "import json
import struct
import sys
import zlib


def fail():
    raise SystemExit(1)


def main():
    with open(sys.argv[1], 'rb') as stream:
        data = stream.read()
    if len(data) < 11:
        fail()
    if data[:4] != b'ESB1':
        fail()
    if data[4] != 1:
        fail()
    count = struct.unpack('<H', data[5:7])[0]
    if zlib.crc32(data[:7]) != struct.unpack('<I', data[7:11])[0]:
        fail()
    offset = 11
    entries = []
    for _ in range(count):
        if offset + 1 > len(data):
            fail()
        name_len = data[offset]
        offset += 1
        if offset + name_len + 8 > len(data):
            fail()
        try:
            name = data[offset:offset + name_len].decode('utf-8')
        except UnicodeDecodeError:
            fail()
        offset += name_len
        size = struct.unpack('<I', data[offset:offset + 4])[0]
        payload_crc = struct.unpack('<I', data[offset + 4:offset + 8])[0]
        offset += 8
        entries.append((name, size, payload_crc))
    rows = []
    total = 0
    for name, size, payload_crc in entries:
        if offset + size > len(data):
            fail()
        payload = data[offset:offset + size]
        if zlib.crc32(payload) != payload_crc:
            fail()
        offset += size
        total += size
        rows.append({'name': name, 'size': size})
    if offset != len(data):
        fail()
    print(json.dumps({'count': count, 'entries': rows, 'total': total},
                     sort_keys=True, separators=(', ', ': ')))


main()
"))))

(setf *tasks* (nreverse *tasks*))

;;; ---------------------------------------------------------------------------
;;; 运行
;;; ---------------------------------------------------------------------------

(defun env-int (name default)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value)))
        (parse-integer value :junk-allowed t)
        default)))

(defun selected-tasks ()
  "任务集（TIERB_SET，默认 core）再按 TIERB_TASKS 过滤。"
  (let* ((set-name (or (uiop:getenv "TIERB_SET") "core"))
         (pool (if (string= set-name "all")
                   *tasks*
                   (remove-if-not (lambda (task) (string= (getf task :set) set-name))
                                  *tasks*)))
         (spec (uiop:getenv "TIERB_TASKS")))
    (if (and spec (plusp (length spec)))
        (let ((ids (mapcar #'trim (uiop:split-string spec :separator ","))))
          (remove-if-not (lambda (task)
                           (member (getf task :id) ids :test #'string=))
                         pool))
        pool)))

(defun fingerprint (config)
  (eikonal.harness.util.crypto:sha256-hex
   (format nil "tier=B;arm=~a;mode=~a;model=~a;provider=~a;tasks=~{~a~^,~};prompt=v1;tools=bash"
           *arm* (tier-b-action-space-name *action-space*)
           (getf config :model) (getf config :provider)
           (mapcar (lambda (task) (getf task :id)) (selected-tasks)))))

(defun run-one (task repeat model-override)
  (let* ((dir (task-dir task))
         (dir (merge-pathnames (format nil "r~a/" repeat) dir)))
    (ensure-directories-exist dir)
    (when (uiop:directory-exists-p dir)
      (ignore-errors (uiop:delete-directory-tree dir :validate t)))
    (ensure-directories-exist dir)
    (funcall (getf task :setup) dir)
    (when (getf task :setup+) (funcall (getf task :setup+) dir))
    (let* ((config (eikonal.harness.boot.minimal:resolve-config
                    (list :workspace (namestring dir)
                          :config-overrides
                          (append (when model-override (list :model model-override))
                                  (when (string= *arm* "no-tools")
                                    (list :disable-tools t))))))
           (start (get-internal-real-time))
           (passed nil)
           (end-kind nil)
           (answer ""))
      (multiple-value-bind (ctx tree-path)
          (eikonal.harness.boot.minimal:boot-tree config)
        (unwind-protect
             (multiple-value-bind (agent id dispose)
                 (eikonal.harness.boot.turn:create-agent ctx config (namestring dir))
               (declare (ignore id))
               (unwind-protect
                    (multiple-value-bind (session end)
                        (eikonal.harness.boot.turn:run-turn agent (getf task :prompt))
                      (when (uiop:getenv "TIERB_DEBUG")
                      (format t "~&DEBUG end=~s~%" end))
                    (setf end-kind (and end (getf (getf end :reason) :kind)))
                      (setf answer (eikonal.harness.boot.turn:session-answer session))
                      (setf passed (and (eq end-kind :completed)
                                        (funcall (getf task :check) dir))))
                 (when dispose (ignore-errors (funcall dispose)))))
          (ignore-errors
            (eikonal.harness.boot.minimal:dispose-tree ctx tree-path)))
      (let* ((ms (round (* 1000 (- (get-internal-real-time) start))
                        internal-time-units-per-second))
             (row (list :task (getf task :id) :repeat repeat
                        :passed (not (null passed)) :turns 1 :duration_ms ms
                        :end end-kind :answer answer
                        :mode (tier-b-action-space-name *action-space*)
                        :fingerprint (fingerprint config))))
        (format t "~&RUN|~a|~a|~a|~a|~a~%"
                (getf row :task) repeat (getf row :passed) ms
                (or end-kind "nil"))
        (with-open-file (out (merge-pathnames "results.jsonl" *root*)
                             :direction :output :if-exists :append
                             :if-does-not-exist :create)
          (format out
                  (concatenate
                   'string
                   "{\"tier\":\"B\",\"arm\":\"~a\",\"mode\":\"~a\",\"task\":\"~a\","
                   "\"repeat\":~a,\"passed\":~a,\"turns\":1,\"duration_ms\":~a,"
                   "\"end\":\"~a\",\"answer\":\"~a\",\"fingerprint\":\"~a\"}~%")
                  *arm* (tier-b-action-space-name *action-space*)
                  (getf row :task) repeat
                  (if (getf row :passed) "true" "false") ms
                  (or end-kind "nil")
                  (json-escape answer)
                  (getf row :fingerprint)))
        row)))))

(defun task-selftest ()
  "只验 hard 集的 oracle，不建树、不调模型：
  1) 只跑 setup 时 check 必须为假（防止 oracle 恒真）；2) 参考解跑完后 check 必须为真。"
  (let ((failures 0)
        (tasks (remove-if-not (lambda (task) (string= (getf task :set) "hard"))
                              *tasks*)))
    (dolist (task tasks)
      (let ((dir (merge-pathnames (format nil "selftest/~a/" (getf task :id)) *root*)))
        (when (uiop:directory-exists-p dir)
          (ignore-errors (uiop:delete-directory-tree (truename dir) :validate t)))
        (ensure-directories-exist dir)
        (funcall (getf task :setup) dir)
        (when (getf task :setup+) (funcall (getf task :setup+) dir))
        (when (funcall (getf task :check) dir)
          (incf failures)
          (format t "~&SELFTEST FAIL（未解就通过）: ~a~%" (getf task :id)))
        (if (getf task :solve)
            (progn
              (funcall (getf task :solve) dir)
              (unless (funcall (getf task :check) dir)
                (incf failures)
                (format t "~&SELFTEST FAIL（参考解没通过）: ~a~%" (getf task :id))))
            (progn
              (incf failures)
              (format t "~&SELFTEST FAIL（缺参考解）: ~a~%" (getf task :id))))))
    (format t "~&SELFTEST: hard=~d failures=~d~%" (length tasks) failures)
    (finish-output)
    (uiop:quit (if (zerop failures) 0 1))))

(defun main ()
  (ensure-directories-exist *root*)
  ;; TIERB_SELFTEST=1：只验 hard 集的 oracle（不建树、不调模型）。
  (when (uiop:getenv "TIERB_SELFTEST")
    (task-selftest))
  ;; TIERB_DRY_RUN=1：只解析配置、打印 mode 与指纹，不建树也不调模型（冒烟用）。
  (when (uiop:getenv "TIERB_DRY_RUN")
    (let ((config (eikonal.harness.boot.minimal:resolve-config
                   (list :workspace (namestring *root*)))))
      (format t "~&DRY-RUN: arm=~a mode=~a~%fingerprint=~a~%"
              *arm* (tier-b-action-space-name *action-space*)
              (fingerprint config))
      (finish-output)
      (uiop:quit 0)))
  (let* ((tasks (selected-tasks))
         (repeats (env-int "TIERB_REPEATS" 3))
         (model (uiop:getenv "TIERB_MODEL"))
         (rows '()))
    (format t "~&TIER-B: arm=~a tasks=~d repeats=~d~%" *arm* (length tasks) repeats)
    (dolist (task tasks)
      (dotimes (index repeats)
        (push (run-one task (1+ index) model) rows)))
    (setf rows (nreverse rows))
    (let ((passed (count-if (lambda (row) (getf row :passed)) rows))
          (total (length rows)))
      (format t "~&SUMMARY: ~d/~d passed~%" passed total)
      (dolist (task tasks)
        (let* ((task-rows (remove-if-not (lambda (row)
                                           (string= (getf row :task) (getf task :id)))
                                         rows))
               (ok (count-if (lambda (row) (getf row :passed)) task-rows)))
          (format t "  ~a: ~d/~d~%" (getf task :id) ok (length task-rows))))
      (format t "~&RESULTS: ~a~%" (namestring (merge-pathnames "results.jsonl" *root*)))
      (finish-output)
      (uiop:quit 0))))

(main)
