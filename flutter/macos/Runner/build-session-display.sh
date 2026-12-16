set -eu
out="$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH/MiaoDeskDisplay"
set --
for cpu in $ARCHS; do set -- "$@" -arch "$cpu"; done
xcrun clang++ "$@" -std=c++17 -fobjc-arc -Os -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
  -framework Foundation -framework CoreGraphics "$PROJECT_DIR/../../src/platform/session_display.mm" -o "$out"
if [ "${CODE_SIGNING_ALLOWED:-}" = YES ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$out"
fi
