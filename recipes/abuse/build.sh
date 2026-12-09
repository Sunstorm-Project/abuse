PKG_CODE="SSTabuse"
VERSION="0.9.1"
UPSTREAM_REF="be3f22ea777e657bf171c68d94da8b481975c9e1"
URL="https://codeload.github.com/Xenoveritas/abuse/tar.gz/${UPSTREAM_REF}"
SHA256="1431a04c049607bb2fe8bce73f7096fa5fa106bd3445c4d50c27dc9e812ab814"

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

    (cd "${source_directory}" && patch -p1 < "${PACKAGES_DIR}/abuse/xsun-indexed.patch") || return 1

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
    local abuse_cxxflags="${abuse_cflags} -fpermissive -U__STRICT_ANSI__ -DSST_XSUN_INDEXED -isystem ${SYSROOT}/usr/openwin/include"

    log "  Configuring abuse with cmake..."
    # Keep separately licensed music and sound effects out of the package.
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
        -DIGNORE_NONFREE=ON \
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
        sed -i "/gcc\|g++/ s|$| -lsolcompat -lm -lsocket -lnsl -L${SYSROOT}/usr/openwin/lib -lX11|" "${link_txt_file}"
    done
    log "  Patched executable link.txt files: appended -lsolcompat -lm -lsocket -lnsl"

    log "  Building abuse..."
    logged_make "${LOGS}/abuse-make.log" -j"${NPROC}"

    log "  Installing abuse to staging..."
    logged_make "${LOGS}/abuse-install.log" install DESTDIR="${staging_destination}"

    pkg_staging "${PKG_CODE}" "${VERSION}" "${staging_destination}" "${PACKAGES_DIR}/abuse"
}
