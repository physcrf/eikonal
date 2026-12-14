#!/usr/bin/env python3
"""重新生成 tests/fixtures/ 里的 APNG 样本（Pillow）。

测试本身不依赖 Python；这些 PNG 是提交进仓库的固定输入。改样本时在这里跑一次：

    python3 tests/fixtures/generate.py

依赖：Pillow（PIL）。
"""
from pathlib import Path

from PIL import Image

BASE = Path(__file__).resolve().parent


def save_apng(name, frames, durations, loop=0, disposal=None, blend=None):
    frames[0].save(
        BASE / name,
        save_all=True,
        append_images=frames[1:],
        duration=durations,
        loop=loop,
        disposal=disposal or [0] * len(frames),
        blend=blend or [0] * len(frames),
    )


def main():
    # 普通静态 PNG，用于“不是 APNG”的对照。
    Image.new("RGBA", (2, 2), (10, 20, 30, 255)).save(BASE / "static.png")

    # 两帧：红 → 蓝，100ms/200ms，无限循环。
    save_apng(
        "basic.png",
        [Image.new("RGBA", (2, 2), (255, 0, 0, 255)),
         Image.new("RGBA", (2, 2), (0, 0, 255, 255))],
        [100, 200],
    )

    # 8x8，红色/蓝色两帧，给离屏渲染测试数像素。
    save_apng(
        "big.png",
        [Image.new("RGBA", (8, 8), (255, 0, 0, 255)),
         Image.new("RGBA", (8, 8), (0, 0, 255, 255))],
        [100, 200],
    )

    # 4x4：绿底，第二帧 2x2 红块在 (1,1) 且 dispose=BACKGROUND，第三帧全蓝。
    green = Image.new("RGBA", (4, 4), (0, 255, 0, 255))
    red_block = Image.new("RGBA", (4, 4), (0, 0, 0, 0))
    red_block.paste(Image.new("RGBA", (2, 2), (255, 0, 0, 255)), (1, 1))
    blue = Image.new("RGBA", (4, 4), (0, 0, 255, 255))
    save_apng(
        "dispose-background.png",
        [green, red_block, blue],
        [50, 100, 100],
        disposal=[0, 1, 0],
    )

    # 4x4：绿底，红块 dispose=PREVIOUS，第三帧全透明 OVER；
    # 第三帧的 (1,1) 应看到恢复后的绿色。
    transparent = Image.new("RGBA", (4, 4), (0, 0, 0, 0))
    save_apng(
        "dispose-previous-3.png",
        [green, red_block, transparent],
        [50, 100, 100],
        disposal=[0, 2, 0],
        blend=[0, 0, 1],
    )

    # 两帧 50ms，loop=3（有限循环）。
    save_apng(
        "finite-loop.png",
        [Image.new("RGBA", (2, 2), (255, 0, 0, 255)),
         Image.new("RGBA", (2, 2), (0, 255, 0, 255))],
        [50, 50],
        loop=3,
    )

    # 调色板 APNG：第一帧索引 0（红），第二帧索引 1（蓝）。
    palette_frames = []
    for index in (0, 1):
        frame = Image.new("P", (2, 2))
        frame.putpalette([255, 0, 0, 0, 0, 255] + [0] * 762)
        frame.putdata([index] * 4)
        palette_frames.append(frame)
    save_apng("palette.png", palette_frames, [100, 100])

    # 截断的基本 APNG：解析器应认出 acTL 但给降级原因。
    data = (BASE / "basic.png").read_bytes()
    (BASE / "truncated.png").write_bytes(data[: len(data) // 2])


if __name__ == "__main__":
    main()
