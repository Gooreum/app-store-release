#!/bin/bash
# 스토어에 올린 빌드의 태그로 GitHub 릴리스를 만든다. 워크플로가 태그를 찍은 직후 부른다.
# Actions를 못 써서 이 Mac이나 EAS·Xcode Cloud로 올렸을 때도 태그를 찍은 뒤 같은 명령을 부른다.
#
#   bash <이 스크립트> <태그> [--prerelease]   그 태그의 릴리스 (이미 있으면 건너뛴다)
#   bash <이 스크립트> --backfill              릴리스가 없는 빌드 태그 전부
#
# 태그 이름: expo-release는 ios-v<버전>-<빌드>·android-v<버전>-<빌드>, app-store-release는 v<버전>-<빌드>.
# 테스트 트랙에만 올린 빌드(expo-release의 판정 auto)의 릴리스는 --prerelease로 만든다.
# app-store-release와 expo-release가 같은 파일을 쓴다. 고치면 두 스킬에 함께 복사한다.
# 노트: 그 커밋의 업데이트 내용(iOS release_notes.txt, Android changelogs/<빌드>.txt)과 같은 플랫폼의 지난 태그 이후 커밋.
# 릴리스를 못 만들어도 업로드는 이미 됐다. 그래서 경고만 남기고 종료 코드 0을 낸다.
set -uo pipefail

warn() { echo "::warning::GitHub 릴리스: $*"; }
command -v gh > /dev/null || { warn "gh가 없어 만들지 않았다"; exit 0; }

prefix_of() { case "$1" in ios-v* | android-v*) echo "${1%%-v*}" ;; esac; }

notes_for() { # 태그 → 노트 파일 경로를 출력
  local tag="$1" commit prefix prev build f lang out
  commit="$(git rev-list -n1 "$tag")"
  prefix="$(prefix_of "$tag")"
  build="${tag##*-}"
  prev="$(git describe --tags --abbrev=0 --match "${prefix:+$prefix-}v*" "$commit^" 2> /dev/null || true)"
  out="$(mktemp)"
  {
    found=""
    if [ "$prefix" = android ]; then
      files="$(git ls-tree -r --name-only "$commit" -- fastlane/android/metadata | grep "/changelogs/$build\.txt$" || true)"
    else
      files="$(git ls-tree -r --name-only "$commit" -- fastlane/metadata | grep '/release_notes\.txt$' || true)"
    fi
    for f in $files; do
      [ -n "$found" ] || { echo "## 업데이트 내용"; found=1; }
      lang="$(echo "$f" | sed -E 's#.*metadata/([^/]+)/.*#\1#')"
      echo
      echo "**$lang**"
      echo
      git show "$commit:$f"
    done
    [ -z "$found" ] || echo
    echo "## 커밋${prev:+ ($prev 이후)}"
    if [ -n "$prev" ]; then
      git log --no-merges --format='- %s (%h)' "$prev..$commit"
    else
      git log --no-merges --format='- %s (%h)' "$commit"
    fi | head -100
    if [ -n "$prev" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
      echo
      echo "전체 변경: https://github.com/$GITHUB_REPOSITORY/compare/$prev...$tag"
    fi
  } > "$out"
  echo "$out"
}

title_for() { # ios-v1.2.0-15 → iOS 1.2.0 (15), v1.2.0-15 → 1.2.0 (15)
  local tag="$1" p rest
  p="$(prefix_of "$tag")"
  rest="${tag#"${p:+$p-}"v}"
  case "$p" in ios) p="iOS " ;; android) p="Android " ;; esac
  echo "${p}${rest%-*} (${rest##*-})"
}

make_release() { # 태그 [--prerelease]
  local tag="$1" kind="${2:-}" notes
  git rev-parse -q --verify "refs/tags/$tag" > /dev/null || { warn "태그가 없어 만들지 않았다: ${tag}"; return 0; }
  if gh release view "$tag" > /dev/null 2>&1; then
    echo "릴리스가 이미 있어 건너뜀: ${tag}"
    return 0
  fi
  notes="$(notes_for "$tag")"
  if gh release create "$tag" --verify-tag --title "$(title_for "$tag")" --notes-file "$notes" ${kind:+"$kind"} > /dev/null; then
    echo "릴리스를 만들었다: ${tag}${kind:+ (테스트 빌드)}"
  else
    warn "릴리스를 만들지 못했다: ${tag}. bash $0 ${tag} 로 다시 만들 수 있다"
  fi
  rm -f "$notes"
}

case "${1:-}" in
  --backfill)
    git fetch -q origin --tags 2> /dev/null || true
    for t in $(git tag -l 'ios-v*' 'android-v*' 'v*-*' --sort=creatordate); do make_release "$t"; done
    ;;
  "" | -h | --help)
    sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
    [ -n "${1:-}" ] || exit 1
    ;;
  *)
    make_release "$1" "${2:-}"
    ;;
esac
exit 0
