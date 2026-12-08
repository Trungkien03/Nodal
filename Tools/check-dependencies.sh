#!/usr/bin/env bash
# Kiểm tra quy tắc phụ thuộc giữa các tầng (TDD §2.2) bằng cách đọc câu lệnh import.
# Ranh giới giữa các package (Core không thể import Engine/UI) đã do SwiftPM đảm bảo;
# script này bắt các vi phạm bên trong một package.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
violation() { echo "✗ $1"; fail=1; }

imports() { # $1 = thư mục nguồn → danh sách "file:module"
  grep -rhoE '^(@testable )?import [A-Za-z_]+' "$1" 2>/dev/null | awk '{print $NF}' | sort -u
}

# 1. Core chỉ dùng Foundation, simd và module Core.
for dir in Packages/Core/Sources/*/; do
  for m in $(imports "$dir"); do
    case "$m" in Foundation|simd|NodalCore|NodalCRDT|Geometry) ;;
      *) violation "Core/$(basename "$dir") import $m (chỉ cho phép Foundation, simd)";; esac
  done
done

# 2. Module Engine không import lẫn nhau, trừ các cặp được phép.
engine_modules=$(ls Packages/Engine/Sources)
allowed="SyncEngine:DocumentStore Interop:LayoutEngine"
for dir in Packages/Engine/Sources/*/; do
  me=$(basename "$dir")
  for m in $(imports "$dir"); do
    [[ "$m" == "$me" ]] && continue
    if grep -qx "$m" <<<"$engine_modules" && [[ " $allowed " != *" $me:$m "* ]]; then
      violation "Engine/$me import $m (Engine không được phụ thuộc lẫn nhau)"
    fi
  done
done

# 3. Không tầng dưới nào import UI framework hoặc tầng trên.
for dir in Packages/Core/Sources Packages/Engine/Sources; do
  for m in $(imports "$dir"); do
    case "$m" in SwiftUI|UIKit|AppKit|DesignSystem|CanvasUI|Features)
      violation "$dir import $m (tầng dưới không dùng UI)";; esac
  done
done

# 4. Extension không link CanvasUI / RenderEngine.
if [[ -d Apps/Extensions ]]; then
  for m in $(imports Apps/Extensions); do
    case "$m" in CanvasUI|RenderEngine) violation "Extensions import $m";; esac
  done
fi

[[ $fail -eq 0 ]] && echo "✓ Quy tắc phụ thuộc OK"
exit $fail
