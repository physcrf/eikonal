# Second-Climacs LaTeX 手册构建

## Quick Start

1. Make sure you have installed the dependencies:

   * A LaTeX editor: (Debian) `sudo apt-get install texlive-full` or (macOS) `brew install mactex`
   * fig2dev: (Debian) `sudo apt-get install fig2dev` or (macOS) `brew install fig2dev`
   * xpdf: (Debian) `sudo apt-get install xpdf` or (macOS) `brew install xpdf`
   * (If you just installed a LaTeX editor, you may need to restart your terminal)

2. Change directory to the documentation directory:
   ```
   $ cd documentation/legacy/second-climacs-book
   ```
3. Run make command: `make`
4. Run make command: `make view`
