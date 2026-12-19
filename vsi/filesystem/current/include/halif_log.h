/*
 * Copyright 2026 RDK Management
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

/**
 * @file halif_log.h
 * @brief Common logging macros for HAL interface and vendor-layer modules.
 *
 * Every entry goes to journald through sd_journal_send(), tagged with
 * PRIORITY= and SYSLOG_IDENTIFIER=, so syslog-ng can route it on the
 * module's identifier. See vsi/filesystem/current/docs/logging_system.md.
 *
 * Usage:
 *
 *     #define HALIF_LOG_TAG "TUNER_HAL"
 *     #include "halif_log.h"
 *
 *     HALIF_LOG_NOTICE("Tuner HAL initialisation complete");
 *     HALIF_LOG_DEBUG("PLL lock value=0x%x", value);
 *
 * Link with libsystemd (-lsystemd).
 *
 * - fmt must be a string literal; to log a runtime string, use "%s".
 * - CRIT, ERR, WARNING and NOTICE are always on.
 * - INFO needs ENABLE_LOG_INFO, DEBUG needs ENABLE_LOG_DEBUG, defined at
 *   build time. When off, the call is never made and its arguments are
 *   never evaluated; variables used only in the call still count as used.
 * - DEBUG prefixes the message with [function:line].
 */

#ifndef HALIF_LOG_H
#define HALIF_LOG_H

#include <syslog.h>              /* LOG_* severity constants */
#include <systemd/sd-journal.h>

#ifndef HALIF_LOG_TAG
#error "Define HALIF_LOG_TAG (the module's SYSLOG_IDENTIFIER) before including halif_log.h"
#endif

/** Send one entry at the given syslog priority. */
#define HALIF_LOG(prio, fmt, ...) \
    sd_journal_send("PRIORITY=%d", (prio), \
                    "SYSLOG_IDENTIFIER=%s", HALIF_LOG_TAG, \
                    "MESSAGE=" fmt, ##__VA_ARGS__, NULL)

/* ---- Always-on severities ---- */
#define HALIF_LOG_CRIT(fmt, ...)    HALIF_LOG(LOG_CRIT, fmt, ##__VA_ARGS__)
#define HALIF_LOG_ERR(fmt, ...)     HALIF_LOG(LOG_ERR, fmt, ##__VA_ARGS__)
#define HALIF_LOG_WARNING(fmt, ...) HALIF_LOG(LOG_WARNING, fmt, ##__VA_ARGS__)
#define HALIF_LOG_NOTICE(fmt, ...)  HALIF_LOG(LOG_NOTICE, fmt, ##__VA_ARGS__)

/* ---- Build-controlled severities ---- */
#ifdef ENABLE_LOG_INFO
#define HALIF_LOG_INFO(fmt, ...)    HALIF_LOG(LOG_INFO, fmt, ##__VA_ARGS__)
#else
#define HALIF_LOG_INFO(fmt, ...) \
    do { if (0) { HALIF_LOG(LOG_INFO, fmt, ##__VA_ARGS__); } } while (0)
#endif

#ifdef ENABLE_LOG_DEBUG
#define HALIF_LOG_DEBUG(fmt, ...) \
    HALIF_LOG(LOG_DEBUG, "[%s:%d] " fmt, __func__, __LINE__, ##__VA_ARGS__)
#else
#define HALIF_LOG_DEBUG(fmt, ...) \
    do { if (0) { HALIF_LOG(LOG_DEBUG, "[%s:%d] " fmt, __func__, __LINE__, ##__VA_ARGS__); } } while (0)
#endif

#endif /* HALIF_LOG_H */
