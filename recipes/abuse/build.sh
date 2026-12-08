PKG_CODE="SSTabuse"
VERSION="0.9.1"
UPSTREAM_REF="be3f22ea777e657bf171c68d94da8b481975c9e1"
URL="https://codeload.github.com/Xenoveritas/abuse/tar.gz/${UPSTREAM_REF}"
SHA256="1431a04c049607bb2fe8bce73f7096fa5fa106bd3445c4d50c27dc9e812ab814"

# Sound effects from abuse.zoy.org (Bobby Prince shareware SFX)
SFX_URL="http://abuse.zoy.org/raw-attachment/wiki/download/abuse-sfx-2.00.tar.gz"
SFX_SHA256="042af3e5ae2b0d402593d375c31d643d91da9e83180e8971d563c0878f570c60"

build_abuse() {
    banner "Building: abuse ${VERSION}"
    local staging_destination="${STAGING}/abuse"
    local source_directory="${WORK}/abuse-${UPSTREAM_REF}"
    local build_directory="${WORK}/abuse-build"
    rm -rf "$staging_destination" "${source_directory}" "${build_directory}"

    ensure_deps abuse

    download "${URL}" "${SOURCES}/abuse-${VERSION}.tar.gz"
    verify_sha256 "${SOURCES}/abuse-${VERSION}.tar.gz" "${SHA256}"
    cd "$WORK" && tar xf "${SOURCES}/abuse-${VERSION}.tar.gz"

    # Download and inject sound effects into source tree
    download "${SFX_URL}" "${SOURCES}/abuse-sfx-2.00.tar.gz"
    verify_sha256 "${SOURCES}/abuse-sfx-2.00.tar.gz" "${SFX_SHA256}"
    cd "$WORK" && tar xf "${SOURCES}/abuse-sfx-2.00.tar.gz"
    cp -r "${WORK}/abuse-sfx-2.00.orig/sfx" "${source_directory}/data/"
    log "  Injected SFX data into source tree"

    # The abuse-sfx-2.00 shareware pack has flat sfx/*.wav files.  The
    # upstream Xenoveritas CMakeLists.txt also installs sfx/voice/*.wav
    # (17 AI voice-cue files) which only ship with the commercial data,
    # not the shareware pack.  When sfx/ exists the install block
    # unconditionally enumerates voice/*.wav and aborts at install time
    # with "file INSTALL cannot find .../sfx/voice/aimsave.wav".
    # Create zero-byte voice stubs so install succeeds; the game falls
    # through silently when voice files are empty/missing at runtime.
    local voice_dir="${source_directory}/data/sfx/voice"
    mkdir -p "${voice_dir}"
    for voice_file in aimsave ammosave ladder_1 ownsave platfo_1 poweru_1 \
                      savesave spaceb_1 spcbr1 spcbr2 starts_1 statio_1 \
                      switch_1 switch_2 telepo_1 wallss_1 weapon_1; do
        : > "${voice_dir}/${voice_file}.wav"
    done
    log "  Stubbed 17 zero-byte voice .wav files (commercial-only data)"

    mkdir -p "${build_directory}"
    cd "${build_directory}"

    # C++ compat flags for Solaris 7 headers under GCC 15:
    # -fpermissive: K&R-style declarations in system headers
    # -U__STRICT_ANSI__: expose longlong_t in Solaris headers
    # hot_path_cflags_for picks up traits-driven optimization flags
    # (funroll-loops / prefetch / PGO modes) for hot_paths=yes packages.
    # Full std_cmake_build migration is blocked by the link.txt sed below
    # which must run between cmake and make.
    local hot_path_extra
    hot_path_extra="$(hot_path_cflags_for abuse)"
    local abuse_cflags="${COMMON_CFLAGS} ${COMMON_CPPFLAGS}${hot_path_extra:+ ${hot_path_extra}}"
    local abuse_cxxflags="${abuse_cflags} -fpermissive -U__STRICT_ANSI__"

    log "  Configuring abuse with cmake..."
    cmake \
        -DCMAKE_SYSTEM_NAME=SunOS \
        -DCMAKE_C_COMPILER="${CC}" \
        -DCMAKE_CXX_COMPILER="${CXX}" \
        -DCMAKE_RANLIB="${RANLIB}" \
        -DCMAKE_FIND_ROOT_PATH="${SYSROOT};${SYSROOT}${PREFIX}" \
        -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
        -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
        -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
        -DCMAKE_INSTALL_PREFIX="${PREFIX}" \
        -DCMAKE_C_FLAGS="${abuse_cflags}" \
        -DCMAKE_CXX_FLAGS="${abuse_cxxflags}" \
        -DCMAKE_EXE_LINKER_FLAGS="${COMMON_LDFLAGS} ${COMMON_LIBS}" \
        -DHAVE_NETWORK=OFF \
        "${source_directory}" \
        > "${LOGS}/abuse-cmake.log" 2>&1 \
    || { log "  abuse cmake FAILED:"; tail -50 "${LOGS}/abuse-cmake.log"; return 1; }

    # Patch final-executable link commands: append -lsolcompat -lm -lsocket
    # -lnsl after all static archives.  CMake places CMAKE_EXE_LINKER_FLAGS
    # before the archives, but libsolcompat symbols are only referenced
    # from the archives.
    # NOTE: static-library link.txt contains an `ar qc <lib> <objs>` line
    # followed by `ranlib <lib>`.  Appending -lsolcompat there would be
    # parsed by ar as -l solcompat (record-libdeps), hitting ar.c's
    # "libdeps specified more than once" check (four -l flags).  Only
    # patch lines that invoke gcc/g++ (executable links, not archive
    # creation).
    for link_txt_file in $(find "${build_directory}" -name "link.txt"); do
        sed -i '/gcc\|g++/ s|$| -lsolcompat -lm -lsocket -lnsl|' "${link_txt_file}"
    done
    log "  Patched executable link.txt files: appended -lsolcompat -lm -lsocket -lnsl"

    log "  Building abuse..."
    logged_make "${LOGS}/abuse-make.log" -j"${NPROC}"

    log "  Installing abuse to staging..."
    logged_make "${LOGS}/abuse-install.log" install DESTDIR="${staging_destination}"

    pkg_staging "${PKG_CODE}" "${VERSION}" "${staging_destination}" "${PACKAGES_DIR}/abuse"
}
