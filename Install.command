#!/bin/bash
set -e
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1; then
    echo '需要 Apple 命令行工具。请在终端运行 xcode-select --install，安装后重新打开本文件。'
    exit 1
fi
exec /usr/bin/python3 install.py install
