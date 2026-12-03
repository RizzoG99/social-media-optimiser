#!/bin/zsh
# Prepara DMG universale e Apple Silicon firmati e notarizzati per GitHub Releases.
# Procedura, prerequisiti e limiti in docs/rilascio.md.
#
#   scripts/release.sh 0.1.0              # firma, notarizza, applica il ticket
#   scripts/release.sh 0.1.0 --unsigned   # solo pacchetto con firma ad hoc (prove)
#
# Variabili:
#   SOCIALFRAME_SIGN_IDENTITY   identità di firma (default: l'unica
#                               "Developer ID Application" nel portachiavi)
#   SOCIALFRAME_NOTARY_PROFILE  profilo di `xcrun notarytool store-credentials`
#                               (default: socialframe-notary)
set -eu
cd "${0:A:h:h}"

usage() { print -u2 "Uso: scripts/release.sh <versione, es. 0.1.0> [--unsigned]"; exit 64; }
fail() { print -u2 "Errore: $*"; exit 1; }

[[ $# -ge 1 ]] || usage
[[ $# -le 2 ]] || usage
VERSION="$1"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "versione non valida: $VERSION (atteso X.Y.Z)"
UNSIGNED=0
if [[ $# -ge 2 ]]; then
    [[ "$2" == --unsigned ]] || usage
    UNSIGNED=1
fi

APP="$PWD/.build/SocialFrame.app"
OUT="$PWD/.build/release"
DMGS=("$OUT/SocialFrame-$VERSION-universal.dmg" "$OUT/SocialFrame-$VERSION-arm64.dmg")
PROFILE="${SOCIALFRAME_NOTARY_PROFILE:-socialframe-notary}"

# Gli asset firmati devono corrispondere a un commit: il tag punterà a questo.
COMMIT="$(git rev-parse HEAD)"
if [[ -n "$(git status --porcelain)" ]]; then
    (( UNSIGNED )) || fail "modifiche non committate o file non tracciati: la release si costruisce da un albero pulito (git status)."
    print -u2 "Attenzione: modifiche non committate; il pacchetto non corrisponde a un commit."
fi

if (( ! UNSIGNED )); then
    IDENTITY="${SOCIALFRAME_SIGN_IDENTITY:-}"
    if [[ -z "$IDENTITY" ]]; then
        identities=("${(@f)$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p')}")
        identities=(${identities:#})
        (( ${#identities} == 1 )) || fail "serve una sola identità \"Developer ID Application\" nel portachiavi (trovate: ${#identities}). Impostare SOCIALFRAME_SIGN_IDENTITY o crearla come in docs/rilascio.md."
        IDENTITY="${identities[1]}"
    fi
    xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 ||
        fail "profilo notarytool \"$PROFILE\" assente o non valido: vedere docs/rilascio.md."
fi

# 1. Build universale (arm64 + x86_64) con le risorse dell'app soltanto.
SOCIALFRAME_UNIVERSAL=1 ./scripts/build-app.sh >/dev/null
[[ "$(lipo -archs "$APP/Contents/MacOS/SocialFrame")" == *arm64* && "$(lipo -archs "$APP/Contents/MacOS/SocialFrame")" == *x86_64* ]] ||
    fail "il binario non è universale"

# 2. Stessa versione e stesso numero di commit per entrambe le varianti.
BUILD_NUMBER="$(git rev-list --count HEAD)"

# 3. Ogni variante ha una copia indipendente del bundle. La variante arm64 usa
#    la slice della stessa build universale, estratta prima della firma finale.
mkdir -p "$OUT"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/socialframe-dmg.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

package_variant() {
    local variant="$1"
    local dmg="$2"
    local stage="$WORK/$variant"
    local bundle="$stage/SocialFrame.app"
    local executable="$bundle/Contents/MacOS/SocialFrame"
    local plist="$bundle/Contents/Info.plist"
    mkdir -p "$stage"
    ditto "$APP" "$bundle"
    if [[ "$variant" == arm64 ]]; then
        lipo "$executable" -thin arm64 -output "$executable.arm64"
        mv "$executable.arm64" "$executable"
        [[ "$(lipo -archs "$executable")" == arm64 ]] || fail "il binario non è solo arm64"
    fi
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$plist"

    # Firma Developer ID con hardened runtime e timestamp, oppure ad hoc.
    if (( UNSIGNED )); then
        codesign --force --sign - "$bundle"
    else
        codesign --force --options runtime --timestamp --sign "$IDENTITY" "$bundle"
    fi
    codesign --verify --deep --strict "$bundle"
    ln -s /Applications "$stage/Applications"
    hdiutil create -volname "SocialFrame $VERSION $variant" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null

    if (( ! UNSIGNED )); then
        # Ogni DMG riceve la propria firma, notarizzazione e ticket.
        codesign --force --timestamp --sign "$IDENTITY" "$dmg"
        xcrun notarytool submit "$dmg" --keychain-profile "$PROFILE" --wait
        xcrun stapler staple "$dmg"
        xcrun stapler validate "$dmg"
        spctl --assess --type open --context context:primary-signature --verbose "$dmg"
    fi
}

package_variant universal "${DMGS[1]}"
package_variant arm64 "${DMGS[2]}"

if (( UNSIGNED )); then
    print -l "DMG di prova (firma ad hoc, non notarizzati):" "${DMGS[@]}"
    print "Gatekeeper li bloccherà sugli altri Mac: non pubblicarli come release."
    exit 0
fi

print "\nDMG pronti (SHA-256):"
shasum -a 256 "${DMGS[@]}"
print "\nCommit: $COMMIT (build $BUILD_NUMBER)"
print "Toolchain: $(xcodebuild -version | paste -sd ' ' -), SDK macOS $(xcrun --sdk macosx --show-sdk-version)"
print "\nPubblicazione (note di rilascio in un file, vedere docs/rilascio.md):"
print "  git tag v$VERSION $COMMIT && git push origin v$VERSION"
print "  gh release create v$VERSION \"${DMGS[1]}\" \"${DMGS[2]}\" --title \"SocialFrame $VERSION\" --notes-file <note.md>"
