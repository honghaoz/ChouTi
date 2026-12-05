#!/bin/bash

set -e

# define colors
safe_tput() { [ -n "$TERM" ] && [ "$TERM" != "dumb" ] && tput "$@" || echo ""; }
BOLD=$(safe_tput bold)
CYAN=$(safe_tput setaf 6)
RESET=$(safe_tput sgr0)

print_help() {
  echo "${BOLD}OVERVIEW:${RESET} Build Xcode project for a specific platform."
  echo ""
  echo "${BOLD}Usage:${RESET} $0 --project <project_path> --scheme <scheme_name> --configuration <configuration> --os <macOS iOS tvOS visionOS watchOS>"
  echo ""
  echo "${BOLD}OPTIONS:${RESET}"
  echo "  --project <project_path>                The path to the project. Required."
  echo "  --scheme <scheme_name>                  The scheme to build. Required."
  echo "  --configuration <configuration>         The build configuration. Optional. Default is Debug."
  echo "  --os <iOS macOS tvOS visionOS watchOS>  The list of OS to build for. Optional. Default is 'macOS iOS tvOS visionOS watchOS'."
  echo "  --beautify [true|false]                 Use xcbeautify to beautify the output. Optional. Default is true."
  echo "  --help, -h                              Show this help message."
  echo ""
  echo "${BOLD}EXAMPLES:${RESET}"
  echo "  $0 --project path/to/Project.xcodeproj --scheme ChouTi --configuration Debug|Release --os macOS iOS tvOS visionOS watchOS"
}

PROJECT_PATH=""
SCHEME=""
CONFIGURATION="Debug"
OS=""
BEAUTIFY=true

while [[ "$#" -gt 0 ]]; do
  case $1 in
  --project)
    if [ -z "$2" ]; then
      echo "🛑 Missing value for --project" >&2
      exit 1
    fi
    PROJECT_PATH="$2"
    shift # past option
    shift # past value
    ;;
  --scheme)
    if [ -z "$2" ]; then
      echo "🛑 Missing value for --scheme" >&2
      exit 1
    fi
    SCHEME="$2"
    shift # past option
    shift # past value
    ;;
  --configuration)
    if [ -z "$2" ]; then
      echo "🛑 Missing value for --configuration" >&2
      exit 1
    fi
    CONFIGURATION="$2"
    shift # past option
    shift # past value
    ;;
  --os)
    if [ -z "$2" ]; then
      echo "🛑 Missing value for --os" >&2
      exit 1
    fi
    # consume a list of arguments
    OS="$2"
    shift # past option
    shift # past value
    # consume all remaining arguments
    while [[ "$1" != "--"* ]] && [[ "$#" -gt 0 ]]; do
      # arguments should be in [macOS iOS tvOS visionOS watchOS]
      if [[ "$1" != "macOS" ]] && [[ "$1" != "iOS" ]]&& [[ "$1" != "tvOS" ]] && [[ "$1" != "visionOS" ]] && [[ "$1" != "watchOS" ]]; then
        echo "🛑 Invalid OS: $1" >&2
        exit 1
      fi
      OS="$OS $1"
      shift
    done
    ;;
  --beautify)
    if [ -z "$2" ] || [[ "$2" == "--"* ]]; then
      # No value provided, default to true
      BEAUTIFY=true
      shift # past option
    else
      # Value provided
      if [[ "$2" != "true" ]] && [[ "$2" != "false" ]]; then
        echo "🛑 Invalid value for --beautify: $2. Must be 'true' or 'false'" >&2
        exit 1
      fi
      BEAUTIFY="$2"
      shift # past option
      shift # past value
    fi
    ;;
  --help | -h)
    print_help
    exit 0
    ;;
  *)
    # if the argument has "-" prefix, then it's an unknown option
    if [[ "$1" == "-"* ]]; then
      echo "🛑 Unknown option: $1" >&2
    else
      # otherwise, it's an unknown parameter
      echo "🛑 Unknown parameter: $1" >&2
    fi
    exit 1
    ;;
  esac
done

# ensure the configuration is either Debug or Release
if [ "$CONFIGURATION" != "Debug" ] && [ "$CONFIGURATION" != "Release" ]; then
  echo "🛑 Invalid configuration: $CONFIGURATION"
  echo ""
  print_help
  exit 1
fi

# ensure the project is provided
if [ -z "$PROJECT_PATH" ]; then
  echo "🛑 --project is required."
  echo ""
  print_help
  exit 1
fi

# ensure the scheme is provided
if [ -z "$SCHEME" ]; then
  echo "🛑 --scheme is required."
  echo ""
  print_help
  exit 1
fi

# ensure the OS is provided
if [ -z "$OS" ]; then
  OS="macOS iOS tvOS visionOS watchOS"
fi

# ensure project path exists
if [ ! -d "$PROJECT_PATH" ]; then
  echo "🛑 Project not found: $PROJECT_PATH"
  exit 1
fi

# ===------ MAIN ------===

# resolve the repo from this script's location so the script works from any
# directory.
#
# CDPATH= and >/dev/null keep an exported CDPATH from printing the
# directory into REPO_ROOT. unset GIT_DIR so a linked worktree hook cannot
# make --show-toplevel return the current directory
if [ -z "${BASH_SOURCE[0]:-}" ]; then
  echo "Error: build-project must be run as a file, not piped to bash." >&2
  exit 1
fi
REPO_ROOT=$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." >/dev/null && unset GIT_DIR && git rev-parse --show-toplevel) || exit 1
if [ ! -f "$REPO_ROOT/scripts/xcodebuild/build-project.sh" ]; then
  echo "Error: resolved $REPO_ROOT does not look like the repository root." >&2
  exit 1
fi
ERROR_CODE=0

# prints the UDID of an available simulator on the newest runtime that has one, for the first
# name regex with a match.
#
# a UDID always matches exactly one device. a name can be missing on the newest runtime, which
# xcodebuild picks by default (e.g. "Apple TV 4K (3rd generation)" only on tvOS 26), or match
# several devices (e.g. the same watch model on multiple watchOS runtimes).
pick_simulator() {
  local platform="$1"
  shift

  # prefer the repo-local jq
  local jq_bin="jq"
  if [ -x "$REPO_ROOT/bin/jq" ]; then
    jq_bin="$REPO_ROOT/bin/jq"
  elif ! command -v jq &>/dev/null; then
    echo "🛑 jq not found. Install jq to pick a $platform simulator." >&2
    return 1
  fi

  local name_regex
  local udid
  for name_regex in "$@"; do
    # sort the OS version numerically, a text sort would put "9.4" after "26.5". a runtime made for
    # one device (e.g. iOS-27-2-iPhone19-4) has its OS version but ranks below the plain runtime of
    # that version. ties on the same runtime kind pick the last device name alphabetically.
    udid=$(xcrun simctl list devices available -j | "$jq_bin" -r --arg re "$name_regex" '
      [
        .devices
        | to_entries[]
        | .key as $runtime
        | .value[]
        | select(.isAvailable == true and (.name | test($re)))
        | {
            name: .name,
            udid: .udid,
            version: ($runtime | sub(".*OS-"; "") | sub("-[^0-9].*$"; "") | split("-") | map(tonumber? // 0)),
            plain: ($runtime | test("OS-[0-9]+(-[0-9]+)*$"))
          }
      ]
      | sort_by([.version, .plain, .name])
      | last // empty
      | .udid
    ')
    if [ -n "$udid" ]; then
      echo "$udid"
      return 0
    fi
  done

  echo "🛑 No available $platform simulator found." >&2
  return 1
}

PROJECT_DIR=$(dirname "$PROJECT_PATH")
PROJECT=$(basename "$PROJECT_PATH")

CDPATH= cd -- "$PROJECT_DIR" >/dev/null || exit 1

# == Update Package ==
# https://stackoverflow.com/a/79035750/3164091
echo "Update Package..."

# remove Package.resolved before any xcodebuild invocation.
#
# `xcodebuild -showBuildSettings` (used below to locate derived data) resolves packages and
# seeds the package repository cache. If Package.resolved is still present at that point, the
# cache is seeded with only the pinned (potentially old) package versions, and the later
# pin-less resolution can reuse that stale listing instead of fetching the latest release.
# This caused release CI to build playgrounds against the previous ChouTi release.
PACKAGE_RESOLVED="$PROJECT/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
if [ -f "$PACKAGE_RESOLVED" ]; then
  echo "Remove Package.resolved: $PACKAGE_RESOLVED..."
  rm -f "$PACKAGE_RESOLVED"
fi

# remove derived data
DERIVED_DATA_PATH=$(xcodebuild -showBuildSettings | grep -m 1 BUILD_DIR | grep -oE "\/.*" | sed 's|/Build/Products||')
if [ -d "$DERIVED_DATA_PATH" ]; then
  echo "Remove derived data: $DERIVED_DATA_PATH..."
  rm -rf "$DERIVED_DATA_PATH"
fi
# == Update Package [END] ==

echo "🚀 Build project: ${CYAN}$PROJECT${RESET}, scheme: ${CYAN}$SCHEME${RESET}, configuration: ${CYAN}$CONFIGURATION${RESET}, os: ${CYAN}$OS${RESET}"

echo "${BOLD}Swift Version:${RESET} ${CYAN}$(swift --version 2>/dev/null | tr '\n' ' ')${RESET}"
echo "${BOLD}Xcode Version:${RESET} ${CYAN}$(xcodebuild -version 2>&1 | tr '\n' ' ')${RESET}"
echo "${BOLD}Available devices:${RESET}"
xcrun simctl list devices available

echo ""
echo "ℹ️  ${CYAN}$PROJECT${RESET}, Scheme: ${CYAN}$SCHEME${RESET}, available destinations:"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -showdestinations

# For macOS
if [[ "$OS" == *"macOS"* ]]; then
  echo ""
  echo "➡️  Building for macOS ($CONFIGURATION)..."
  if [ "$BEAUTIFY" = true ]; then
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIGURATION" | "$REPO_ROOT"/bin/xcbeautify || ERROR_CODE=$?
  else
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIGURATION" || ERROR_CODE=$?
  fi
fi

# For iOS
if [[ "$OS" == *"iOS"* ]]; then
  # prefer the plain base model (e.g. "iPhone 17"), fall back to any iPhone
  SIMULATOR_ID=$(pick_simulator iOS '^iPhone [0-9]+$' '^iPhone')
  PLATFORM="iOS Simulator"
  DESTINATION="platform=$PLATFORM,id=$SIMULATOR_ID"
  # DESTINATION="generic/platform=iOS"
  echo ""
  echo "➡️  Building for ${CYAN}iOS ($CONFIGURATION)${RESET} on ${CYAN}$DESTINATION${RESET}..."
  if [ "$BEAUTIFY" = true ]; then
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" | "$REPO_ROOT"/bin/xcbeautify || ERROR_CODE=$?
  else
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" || ERROR_CODE=$?
  fi
fi

# For tvOS
if [[ "$OS" == *"tvOS"* ]]; then
  # prefer Apple TV 4K, fall back to any Apple TV
  SIMULATOR_ID=$(pick_simulator tvOS '^Apple TV 4K' '^Apple TV')
  PLATFORM="tvOS Simulator"
  DESTINATION="platform=$PLATFORM,id=$SIMULATOR_ID"
  echo ""
  echo "➡️  Building for ${CYAN}tvOS ($CONFIGURATION)${RESET} on ${CYAN}$DESTINATION${RESET}..."
  if [ "$BEAUTIFY" = true ]; then
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" | "$REPO_ROOT"/bin/xcbeautify || ERROR_CODE=$?
  else
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" || ERROR_CODE=$?
  fi
fi

# For visionOS
if [[ "$OS" == *"visionOS"* ]]; then
  SIMULATOR_ID=$(pick_simulator visionOS '^Apple Vision')
  PLATFORM="visionOS Simulator"
  DESTINATION="platform=$PLATFORM,id=$SIMULATOR_ID"
  # DESTINATION="generic/platform=visionOS"
  echo ""
  echo "➡️  Building for ${CYAN}visionOS ($CONFIGURATION)${RESET} on ${CYAN}$DESTINATION${RESET}..."
  if [ "$BEAUTIFY" = true ]; then
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" | "$REPO_ROOT"/bin/xcbeautify || ERROR_CODE=$?
  else
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" || ERROR_CODE=$?
  fi
fi

# For watchOS
if [[ "$OS" == *"watchOS"* ]]; then
  SIMULATOR_ID=$(pick_simulator watchOS '^Apple Watch')
  PLATFORM="watchOS Simulator"
  DESTINATION="platform=$PLATFORM,id=$SIMULATOR_ID"
  # DESTINATION="generic/platform=watchOS"
  echo ""
  echo "➡️  Building for ${CYAN}watchOS ($CONFIGURATION)${RESET} on ${CYAN}$DESTINATION${RESET}..."
  if [ "$BEAUTIFY" = true ]; then
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO | "$REPO_ROOT"/bin/xcbeautify || ERROR_CODE=$?
  else
    set -o pipefail && xcodebuild clean build -project "$PROJECT" -scheme "$SCHEME" -destination "$DESTINATION" -configuration "$CONFIGURATION" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO || ERROR_CODE=$?
  fi
fi

if [ $ERROR_CODE -ne 0 ]; then
  echo "🛑 Build failed."
  exit $ERROR_CODE
else
  echo "✅ Build succeeded."
fi
