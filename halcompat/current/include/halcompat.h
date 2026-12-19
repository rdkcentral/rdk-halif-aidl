/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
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
 */
#ifndef RDK_HALCOMPAT_H
#define RDK_HALCOMPAT_H

/**
 * @brief  Client-side interface compatibility helpers for RDK HAL AIDL
 *         services — the thin adapter specified by the "Client Usage of
 *         Stable AIDL" whitepaper (docs/whitepapers/). Required only
 *         while a component is pre-freeze (0.x.y.z) or a client is built
 *         against an unfrozen current/. Once a component is frozen at
 *         1.0.0.0 it is NOT required: clients gate on
 *         getInterfaceVersion() directly, exactly as on Android.
 *
 * `getInterfaceVersion()` reports:
 *  - era 0 (`0.x.y.z`, specification phase): the release packed into a
 *    positional int, 1000-99999 — 0.2.1.0 reports 2010;
 *  - era 1 (`1.0.N.0`, frozen): the strict Android AIDL ordinal N+1,
 *    1-999 — 1.0.0.0 reports 1, 1.0.3.0 reports 4.
 * The value range alone tells the eras apart. These helpers keep the
 * encoding internal: clients name releases, and call the same functions
 * before and after a component freezes.
 *
 * Two questions are kept apart:
 *  - isCompatible(): is the server in the same contract family as the
 *    headers this client was compiled against? Releases of one family are
 *    backwards-compatible, so an OLDER server of the family is compatible:
 *    the client gates what it added later with atLeast().
 *  - atLeast(): is a method added by a later release present?
 *
 * The family rules, applied internally:
 *  - Era 0 (`0.x.y.z`): one major generation is one family; a major bump
 *    is breaking.
 *  - Era 1 (`1.0.N.0`, frozen AIDL): the whole era is one family —
 *    additive-only discipline means the major never bumps again.
 *  - The era transition is a compatibility boundary: a client compiled
 *    against era-0 headers reports incompatible against an era-1 server
 *    (rebuild against the new headers).
 *  - A server at the client's own release shall also report the client's
 *    contract hash; a mismatch is a modified or mislabelled build.
 *  - A development server (`getInterfaceHash() == "notfrozen"`) makes no
 *    compatibility promise and is rejected unless the client opts in. The
 *    same holds for a client compiled against unfrozen headers
 *    (`HASHVALUE == "notfrozen"`): its VERSION names no release.
 *
 * Header-only: no library to link beyond the binder libraries every HAL
 * client already uses. Works with any generated RDK HAL interface via its
 * `serviceName()`, `VERSION`, `HASHVALUE`, `getInterfaceVersion()` and
 * `getInterfaceHash()` surface.
 *
 * Typical client:
 * @code
 *   using namespace com::rdk::hal;
 *
 *   auto service = halcompat::getService<bootreason::IBootReason>();
 *   if (!halcompat::isCompatible(service)) {
 *       // absent, unfrozen, another family, or a mislabelled build
 *   }
 *   if (halcompat::atLeast(service, 0, 2, 1)) {  // release 0.2.1.0 added it
 *       // safe to use APIs added in 0.2.1.0. Gates name ADDITIVE
 *       // releases within the family: a cross-major gate in era 0 is
 *       // never reached, because isCompatible() fails first.
 *   }
 * @endcode
 */

#include <cstdint>
#include <string>
#include <binder/IServiceManager.h>
#include <binder/IInterface.h>
#include <utils/String16.h>

namespace com::rdk::hal::halcompat {

/**
 * Internal encoding machinery. Clients never handle version values —
 * everything public below takes a service proxy (and, for atLeast(),
 * the human-readable release fields of the feature being gated).
 */
namespace detail {

/** Highest era-1 ordinal; era-0 packed values start above it. */
constexpr int32_t kMaxOrdinal = 999;
/** Highest era-0 packed value (0.99.99.9). */
constexpr int32_t kMaxPacked = 99999;

/**
 * Encodes a release as the interface-version int the service reports:
 * era 0 packed positionally, era 1 as the Android ordinal minor+1. A
 * release that has no encoding (era >= 2, a non-zero era-1 major or bugfix,
 * an era-0 major of 0, a field beyond its width) yields 0, which matches
 * nothing. e.g. version(0,2,1,0) == 2010, version(1,0,3,0) == 4.
 */
constexpr int32_t version(int32_t era, int32_t major, int32_t minor = 0,
                          int32_t bugfix = 0)
{
    if (era == 0) {
        return (major >= 1 && major <= 99 && minor >= 0 && minor <= 99
                && bugfix >= 0 && bugfix <= 9)
            ? major * 1000 + minor * 10 + bugfix : 0;
    }
    if (era == 1) {
        return (major == 0 && bugfix == 0 && minor >= 0
                && minor < kMaxOrdinal) ? minor + 1 : 0;
    }
    return 0;
}

/** Era of a reported version: 1 for an ordinal, 0 for a packed value,
 *  -1 for a value that is neither (a failed RPC reports -1). */
constexpr int32_t era(int32_t v)
{
    return (v >= 1 && v <= kMaxOrdinal) ? 1
         : (v > kMaxOrdinal && v <= kMaxPacked) ? 0 : -1;
}

/** Field accessors over an era-0 packed value. */
constexpr int32_t major(int32_t v)  { return (v / 1000) % 100; }
constexpr int32_t minor(int32_t v)  { return (v / 10) % 100; }
constexpr int32_t bugfix(int32_t v) { return v % 10; }

/**
 * Family predicate over reported versions: true when both belong to the
 * same contract family — both era-1 ordinals, or era-0 values with the same
 * major. A value outside both ranges (a failed RPC) never matches.
 */
constexpr bool sameFamily(int32_t a, int32_t b)
{
    return era(a) >= 0 && era(a) == era(b)
        && (era(a) == 1 || major(a) == major(b));
}

/**
 * Feature-gate predicate: the server is in the feature's family and at or
 * above the release that introduced it.
 */
constexpr bool atLeast(int32_t featureVersion, int32_t serverVersion)
{
    return sameFamily(featureVersion, serverVersion)
        && serverVersion >= featureVersion;
}

// Compile-time proofs of the encoding and the family rules — re-verified
// by every compile that includes this header.
static_assert(version(0, 1, 0, 0) == 1000,   "encode 0.1.0.0");
static_assert(version(0, 2, 1, 0) == 2010,   "encode 0.2.1.0");
static_assert(version(0, 99, 99, 9) == kMaxPacked, "encode 0.99.99.9");
static_assert(version(1, 0, 0, 0) == 1,      "encode 1.0.0.0 as V1");
static_assert(version(1, 0, 3, 0) == 4,      "encode 1.0.3.0 as V4");
static_assert(version(1, 0, 998, 0) == kMaxOrdinal, "highest ordinal");
static_assert(version(0, 0, 1, 0) == 0 && version(1, 1, 0, 0) == 0
              && version(1, 0, 0, 1) == 0 && version(2, 0, 0, 0) == 0
              && version(1, 0, 999, 0) == 0, "unencodable releases");
static_assert(era(1) == 1 && era(999) == 1 && era(1000) == 0
              && era(99999) == 0 && era(-1) == -1 && era(0) == -1
              && era(100000) == -1, "era by value range");
static_assert(major(3020) == 3 && minor(3020) == 2 && bugfix(1001) == 1,
              "decode era 0");
// Era 0: one major is one family, in either direction of ordering.
static_assert(sameFamily(3020, 3000), "era0 older server, same major");
static_assert(sameFamily(3000, 3020), "era0 newer server, same major");
static_assert(!sameFamily(3000, 4000), "era0 cross-major rejected");
static_assert(!sameFamily(3000, 2000), "era0 cross-major rejected");
// Era 1: the whole era is one family, older or newer server alike.
static_assert(sameFamily(4, 1), "era1 older server accepted");
static_assert(sameFamily(1, 4), "era1 newer server accepted");
// The era transition is a boundary; a failed version RPC never matches.
static_assert(!sameFamily(3000, 1), "era-0 client vs era-1 server");
static_assert(!sameFamily(1, 3000), "era-1 client vs era-0 server");
static_assert(!sameFamily(4, -1) && !sameFamily(-1, -1),
              "failed version RPC rejected");
// Gates: present only at or above the introducing release, within a family.
static_assert(atLeast(version(1, 0, 2), 4), "era1 gate, newer server");
static_assert(!atLeast(version(1, 0, 2), 2), "era1 gate, older server");
static_assert(atLeast(version(0, 2, 1), 2010), "era0 gate, same release");
static_assert(!atLeast(version(0, 2, 1), 3000), "era0 gate never crosses a major");
static_assert(!atLeast(version(1, 0, 2), 3000), "era1 gate vs era-0 server");
static_assert(!atLeast(version(2, 0), 4), "unencodable gate never opens");

} // namespace detail

/**
 * Looks up interface I via the service manager using its published
 * `serviceName` and returns the typed proxy, or nullptr if absent.
 */
template <typename I>
inline android::sp<I> getService()
{
    return android::interface_cast<I>(
        android::defaultServiceManager()->checkService(
            android::String16(I::serviceName().c_str())));
}

/**
 * One-call compatibility check: the service exists, is frozen, and belongs
 * to the same contract family as this client's compiled-against I::VERSION
 * — the same era and, in era 0, the same major. An older server of the
 * family is compatible; gate later additions with atLeast().
 *
 * A server reporting exactly I::VERSION shall also report I::HASHVALUE;
 * a mismatch means the server was built from a modified or mislabelled
 * snapshot.
 *
 * A development server (contract hash "notfrozen") makes no compatibility
 * promise and is rejected; so is a client compiled against unfrozen
 * headers — current/, or a snapshot cut before hashes were stamped — whose
 * VERSION names no release. Set allowUnfrozen=true only on development
 * images.
 */
template <typename I>
inline bool isCompatible(const android::sp<I>& service,
                         bool allowUnfrozen = false)
{
    if (service == nullptr) {
        return false;
    }
    const std::string hash = service->getInterfaceHash();
    if (hash.empty() || hash == "-1") {
        return false;   // hash RPC failed — not a dev build, a broken link
    }
    if (hash == "notfrozen") {
        return allowUnfrozen;
    }
    const std::string clientHash = I::HASHVALUE;
    if (clientHash == "notfrozen") {
        return allowUnfrozen;   // client built from unfrozen headers
    }
    const int32_t serverVersion = service->getInterfaceVersion();
    if (!detail::sameFamily(I::VERSION, serverVersion)) {
        return false;
    }
    if (serverVersion == I::VERSION && hash != clientHash) {
        return false;   // same release, different contract
    }
    return true;
}

/**
 * Feature gate: true when the connected server's version is at least the
 * given release AND the server is in that release's family (an era-0
 * server from a different major does not satisfy the gate even if its
 * encoded value is numerically larger). After the freeze, name the release:
 * atLeast(service, 1, 0, 3) opens for Android ordinal 4 and above.
 */
template <typename I>
inline bool atLeast(const android::sp<I>& service, int32_t featureEra,
                    int32_t featureMajor, int32_t featureMinor = 0,
                    int32_t featureBugfix = 0, bool allowUnfrozen = false)
{
    if (service == nullptr) {
        return false;
    }
    const std::string hash = service->getInterfaceHash();
    if (hash.empty() || hash == "-1") {
        return false;   // hash RPC failed — not a dev build, a broken link
    }
    if (hash == "notfrozen") {
        // A development build tracks current/ — a dev image that opted in
        // assumes the feature is present; production gates stay closed.
        return allowUnfrozen;
    }
    const int32_t needed = detail::version(featureEra, featureMajor,
                                           featureMinor, featureBugfix);
    return detail::atLeast(needed, service->getInterfaceVersion());
}

} // namespace com::rdk::hal::halcompat

#endif // RDK_HALCOMPAT_H
