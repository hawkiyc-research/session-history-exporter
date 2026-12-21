# Shared by build_app.sh and package_release.sh (sourced, not run).
#
# App updaters (Homebrew front ends such as Stein) stop when macOS has registered more
# than one copy of an app. macOS registers apps it finds in many places, the temporary
# folder and hidden folders included, so the scripts leave no copy behind: each staged
# copy is deleted as soon as it has been installed or packed.
#
# Expects ROOT, APP_NAME, STAGE_DIR and INSTALL_DIR to be set.

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ROOT/packaging/Info.plist")"

# Staged copies are deleted, so staging in the install folder would delete the app.
if [[ -d "${STAGE_DIR%/}" && "${STAGE_DIR%/}" -ef "$INSTALL_DIR" ]]; then
    echo "STAGE_DIR must not be the install folder ($INSTALL_DIR)." >&2
    exit 2
fi

# Fails with the list of registered copies other than the installed one.
check_other_copies() {
    local others
    if ! others="$(xcrun swift "$ROOT/scripts/registered_copies.swift" "$BUNDLE_ID" "$INSTALL_DIR/$APP_NAME.app")"; then
        echo "macOS has other copies of $APP_NAME registered:" >&2
        echo "$others" >&2
        echo "Remove them (left over from older builds), or app updaters will refuse to update it." >&2
        return 1
    fi
}

# Deletes a copy these scripts assembled. Only <STAGE_DIR>/<app> and
# <STAGE_DIR>/release/<app> are accepted, so a wrong setting cannot remove anything else.
remove_staged() {
    local app="$1" stage="${STAGE_DIR%/}"
    if [[ -z "$stage" || ( "$app" != "$stage/$APP_NAME.app" && "$app" != "$stage/release/$APP_NAME.app" ) ]]; then
        echo "Not removing $app: it is not a staged copy." >&2
        return 1
    fi
    if [[ "$app" -ef "$INSTALL_DIR/$APP_NAME.app" ]]; then
        echo "Not removing $app: it is the installed app (STAGE_DIR points at INSTALL_DIR)." >&2
        return 1
    fi
    [[ -e "$app" ]] || return 0
    "$LSREGISTER" -u "$app" >/dev/null 2>&1 || true
    rm -R -- "$app"
}
