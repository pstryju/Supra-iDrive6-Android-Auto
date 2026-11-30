// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#ifndef NBT_LOCAL_BUILD_HPP
#define NBT_LOCAL_BUILD_HPP

// Preserve upstream version definitions verbatim. These expand at the use site,
// after the source has defined its current upstream version.
#ifndef NBT_LOCAL_BUILD_SUFFIX
#define NBT_LOCAL_BUILD_SUFFIX "-develop"
#endif
#define NBT_LOCAL_DAEMON_BUILD NBT_AAD_BUILD NBT_LOCAL_BUILD_SUFFIX
#define NBT_LOCAL_APP_BUILD NBT_AAD_APP_VERSION NBT_LOCAL_BUILD_SUFFIX

#endif
