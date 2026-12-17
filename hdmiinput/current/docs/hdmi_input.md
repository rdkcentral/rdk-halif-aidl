# HDMI Input HAL Interface

## Overview

The HDMI Input HAL provides control and monitoring of HDMI input ports on the platform. It abstracts hardware-specific HDMI behaviours, such as EDID delivery, HDCP authentication, signal detection, and InfoFrame processing, into a uniform interface for use by middleware or applications.

This interface is intended to be used by the HDMI input management components in the RDK platform. It supports multiple HDMI ports, each with its own capabilities, state machine, and controller interface.

This HAL excludes HDMI_CEC and video plane attachment logic, which are managed by [plane_control](../planecontrol/plane_control.md) and [HDMI_CEC](../hdmicec/hdmi_cec.md).

---

!!! info "References"
    |||
    |-|-|
    |**Interface Definition**|[hdmiinput/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/hdmiinput/current)|
    |**Interface Version**|`current`|
    | **API Documentation**        | TBD                                                         |
    | **HAL Interface Type**       | [AIDL and Binder](../introduction/aidl_and_binder.md) |
    | **VTS Tests**                | TBD                                                         |
    | **vDevice Reference Implementation** | [GitHub/Repo link - TBD]                                         |

---

!!! tip "Related Pages"
    - [HAL Feature Profile](../key_concepts/hal/hal_feature_profiles.md)
    - [HAL Interface Overview](../key_concepts/hal/hal_interfaces.md)
    - [HAL HDMI Output](../hdmioutput/hdmi_output.md)

## Functional Overview

Each HDMI input port is exposed as an `IHDMIInput` interface. Clients can:

* Query static `Capabilities`
* Open the port to acquire an `IHDMIInputController`
* Start or stop the HDMI Input signal
* Set or retrieve the EDID
* Receive notifications about InfoFrames, signal format changes, and HDCP status via callbacks

The `IHDMIInputManager` provides discovery of port IDs and exposes global `PlatformCapabilities`.

---

## Implementation Requirements

| #                   | Requirement                                               | Comments                              |
| ------------------- | --------------------------------------------------------- | ------------------------------------- |
| **HAL.HDMIINPUT.1** | AVMUTE shall be handled internally to blank AV            | Mandatory for HDCP silence periods    |
| **HAL.HDMIINPUT.2** | No HDCP re-auth should occur on VIC or colour mode change | For seamless format switching         |
| **HAL.HDMIINPUT.3** | Must enforce SVP when HDCP 2.2 is engaged                 | Secure Video Path required            |
| **HAL.HDMIINPUT.4** | CEC remains active even in CLOSED state                   | Required for hotplug detection        |
| **HAL.HDMIINPUT.5** | HPD is unasserted until `STARTED` state                   | Avoid false negotiation before config |
| **HAL.HDMIINPUT.6** | Shall serve every metric listed under `metrics.supported` in the HAL Feature Profile through `getMetrics()`, in any state, counting from service initialisation. The list includes every metric marked mandatory. | See [metrics](#metrics). |
| **HAL.HDMIINPUT.7** | Shall raise `onMetricEpisodeStarted()` when an episode of a supported metric starts and `onMetricEpisodeResolved()` when it ends, for every episode listed under `metrics.supportedEpisodes`, which includes every episode marked mandatory. | See [metrics](#metrics). |

---

## Interface Definitions

| AIDL File                                                                                      | Description                                      |
| ---------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| `IHDMIInput.aidl`                                                                              | Main HDMI input interface per port               |
| `IHDMIInputManager.aidl`                                                                       | Discovery and global capabilities interface      |
| `IHDMIInputController.aidl`                                                                    | Per-port controller methods (start/stop/etc.)    |
| `IHDMIInputControllerListener.aidl`                                                            | Controller-side event listener                   |
| `IHDMIInputEventListener.aidl`                                                                 | Lifecycle state changes                          |
| `Capabilities.aidl`                                                                            | Static per-port capabilities                     |
| `PlatformCapabilities.aidl`                                                                    | Platform-wide constraints                        |
| `Property.aidl`                                                                                | Supported key/value property enum                |
| `PropertyKVPair.aidl`                                                                          | Key/value property parcelable (to be deprecated) |
| `HDMIVersion.aidl`, `VIC.aidl`, `HDCPProtocolVersion.aidl`, `HDCPStatus.aidl`, `FreeSync.aidl` | Enums and constants used throughout              |
| `State.aidl`                                                                                   | State machine for HDMI input lifecycle           |
| `SignalState.aidl`                                                                             | HDMI signal state enum                           |
| `metrics/Metric.aidl` | Enum list of the metrics the HDMI input port serves. |
| `metrics/MetricValue.aidl` | Parcelable pairing a `Metric` with its value. |
| `metrics/MetricSnapshot.aidl` | Parcelable holding metric values latched at one instant. |
| `metrics/Episode.aidl` | Enum list of the episodes the HDMI input port reports. |
| `metrics/EpisodeStarted.aidl` | Parcelable carried by `onMetricEpisodeStarted()`. |
| `metrics/EpisodeResolved.aidl` | Parcelable carried by `onMetricEpisodeResolved()`. |

---

## Initialization

* On startup, the HAL registers the HDMI Input Manager service with the service manager (`IHDMIInputManager`).
* Middleware discovers available HDMI input ports using `getHDMIInputIds()`.
* For each port (if the default EDID is not suitable):
  * Get default EDID for version from `getDefaultEDID()`
  * Open the port via `open()`, receiving an `IHDMIInputController`
  * Modify and apply via `setEDID()`
* Attach video to a plane when needed, then call `start()`
* To stop, call `stop()` then detach video source

---

## Product Customization

Each HDMI input resource:

* Is uniquely identified via `IHDMIInput.Id`
* Declares capabilities like `supportedVICs`, `supportedHDCPProtocolVersions`, and feature flags (e.g., `supportsVRR`, `supportsQFT`)
* May be limited by platform-wide rules, e.g. `maximumConcurrentStartedPorts`

### Maximum Concurrent Started Ports

The `PlatformCapabilities.maximumConcurrentStartedPorts` field defines the maximum number of HDMI input ports that can be in the STARTED state simultaneously. This is a hardware/platform constraint that varies by device capabilities.

**Behavior when exceeding the limit:**

* If `start()` is called on a port when the maximum number of ports are already started, the call will fail with an `EX_ILLEGAL_STATE` exception.
* Clients must call `stop()` on an already-started port before starting another port if the maximum concurrent limit has been reached.
* The middleware is responsible for managing port allocation and ensuring the concurrent limit is respected.

---

## System Context

```mermaid
sequenceDiagram
    participant App
    participant Middleware
    participant HDMIInputManager
    participant HDMIInput
    participant HDMIInputController

    App->>Middleware: Request HDMI input on port 0
    Middleware->>HDMIInputManager: getHDMIInput(0)
    HDMIInputManager-->>Middleware: IHDMIInput
    Middleware->>HDMIInput: open(listener)
    HDMIInput-->>Middleware: IHDMIInputController
    Middleware->>HDMIInput: setEDID()
    Middleware->>HDMIInputController: start()
    HDMIInputController-->>Middleware: signal change events
```

---

## Resource Management

* A port must be opened via `open()` before use.
* If a custom EDID is not set before opening, the default EDID will be used.
    * When no EDID has been explicitly set, `getEDID()` returns a default EDID.
    * If multiple default EDID versions are supported, the latest supported version is returned.
    * To change the EDID, the interface must be in the READY state (i.e., stopped).
* Only one client can hold the controller.
* `close()` is required to release the resource.

---

## Operation and Data Flow

* AV data flows from the HDMI input source once `start()` is called
* InfoFrames and format events are reported via `IHDMIInputControllerListener`
* EDID determines advertised modes
* HDCP status and authentication is actively reported

---

## Modes of Operation

* Modes like VRR, QMS, ALLM, QFT are declared in capabilities
* FreeSync level is reported per platform (`PlatformCapabilities.freeSync`) and per port (`Capabilities.supportsFreeSync`)
* Format switching via VIC triggers `onVideoFormatChanged()`

---

## Controller Event Listener (IHDMIInputControllerListener)

| Event                              | Description                                                        |
| ---------------------------------- | ------------------------------------------------------------------ |
| `onConnectionStateChanged(state)`  | HDMI device connection state change (hotplug, opening)             |
| `onSignalStateChanged(state)`      | HDMI signal state change (e.g., during STARTING/STOPPING)          |
| `onVideoFormatChanged(vic)`        | Video format (VIC) change from source                              |
| `onVRRChanged(...)`                | Variable Refresh Rate/Frame rate/VTEM event                        |
| `onAVIInfoFrame(data)`             | HDMI Auxiliary Video InfoFrame received                            |
| `onAudioInfoFrame(data)`           | HDMI Audio InfoFrame received                                      |
| `onSPDInfoFrame(data)`             | HDMI Source Product Description InfoFrame received                 |
| `onDRMInfoFrame(data)`             | HDMI Dynamic Range and Mastering InfoFrame received                |
| `onVendorSpecificInfoFrame(data)`  | HDMI Vendor Specific InfoFrame (VSIF) received                     |
| `onHDCPStatusChanged(status,ver)`  | HDCP status and protocol version change                            |
| `onEDIDChange(edid)`               | EDID changed via setEDID()                                         |

## Input Event Listener (IHDMIInputEventListener)

| Event                              | Description                                                        |
| ---------------------------------- | ------------------------------------------------------------------ |
| `onStateChanged(old, new)`         | HDMI input state transition                                        |
| `onEDIDChange(edid)`               | EDID changed via setEDID()                                         |

---

## Metrics

`IHDMIInput.getMetrics()` returns the metrics asked for, latched at one instant with a `CLOCK_MONOTONIC_RAW` timestamp, and is callable in any state. Counters count from service initialisation and are never reset, so a session or interval figure is the difference of two snapshots. The rules common to every component are in the [HAL Metrics Pattern](../standards/hal_metrics_pattern.md); what each metric measures, excludes and is used for is in the Doxygen of `Metric.aidl`. The product lists what it supports under `metrics.supported` and `metrics.supportedEpisodes` in the HAL Feature Profile, and `getCapabilities()` reports the same lists at run time in `Capabilities`.

| Metric | Unit | Kind | Support | Meaning |
|---|---|---|---|---|
| `PACKET_ERRORS` | packets | counter | optional | HDMI packet errors detected. |
| `CONNECTS` | connections | counter | mandatory | Source devices connected, as reported by `onConnectionStateChanged(true)` while the port is open. |
| `DISCONNECTS` | disconnections | counter | mandatory | Source devices disconnected, as reported by `onConnectionStateChanged(false)` while the port is open. |
| `UNSTABLE_SIGNALS` | entries | counter | mandatory | Entries into `SignalState::UNSTABLE` while STARTED, leaving out the start-up before the first lock. |

Connections, disconnections and unstable signals are counts only and raise no episodes: `IHDMIInputControllerListener` already reports each change as it happens.

Events are episodes only: nothing is raised per occurrence. `IHDMIInputEventListener.onMetricEpisodeStarted()` is raised once when an episode starts and `onMetricEpisodeResolved()` once when it ends, each naming the `Episode`. Both events carry `episodeCount`, the number of episodes of that id started since the service initialised, so a resolved event pairs with its started event. The resolved event adds the episode's `durationNs` and `occurrences`. The port carries no presentation time, so the events have no `presentationTimeNs`, and they carry no metric values: a client that wants them calls `getMetrics()`.

| Episode | Support | Starts and ends |
|---|---|---|
| `PACKET_ERROR` | optional | Covers errors counted by PACKET_ERRORS. The episode starts at the first packet error when no such episode is open and ends when 1 second has passed without another. |

The `METRIC_*` properties that these metrics replace are deprecated and remain readable.

## State Machine / Lifecycle

```mermaid
graph TD
    CLOSED --> OPENING
    OPENING --> READY
    READY --> STARTING
    STARTING --> STARTED
    STARTED --> STOPPING
    STOPPING --> READY
    READY --> CLOSING
    CLOSING --> CLOSED
```

---

## Platform Capabilities

The HAL Feature Profile (HFP) YAML file defines the overall set of capabilities, constraints, and configurations that a specific platform exposes to the RDK stack. It serves as a machine-readable declaration of both per-resource and platform-level support for each HAL interface.

For HDMI Input, the HFP defines:

* The list of HDMI input ports (`id`s) and their supported features (`Capabilities`)
* Supported HDMI versions, HDCP versions, and VICs per port
* Feature flags (e.g., `supportsVRR`, `supportsALLM`, `supportsQFT`, etc.)
* Platform-wide constraints under `platformCapabilities`, such as how many ports can be active at once or the maximum FreeSync level

This information is critical for:

* Middleware to make runtime decisions based on what is supported
* QA to validate expected behaviours against declared features
* Test infrastructure to scope the coverage of automated validation
* Certification to ensure the platform adheres to a consistent capability contract

Each platform variant must define its own HFP file, updated to reflect the actual feature set and hardware capabilities of the deployment.

---

## Example HAL Feature Profile (HFP) YAML

Below is an example of a HAL Feature Profile (HFP) YAML file for HDMI Input. This file defines the HDMI input ports, their capabilities, supported HDMI and HDCP versions, and platform-wide constraints. Each field is annotated to show its corresponding AIDL API field. Each platform should provide its own HFP file reflecting the actual hardware and feature set.

```yaml
# HDMI Input HAL Feature Profile (HFP)
#
# This file describes platform support for the HDMI Input HAL only.
# All field and enum names match the AIDL API exactly.

hdmiinput:
  interfaceVersion: current  # (optional) Version of the interface definition

  ports:
    - id: 0  # IHDMIInput.Id
      supportedVersions:     # Capabilities.supportedVersions[]
        - HDMI_1_3
        - HDMI_1_4
        - HDMI_2_0
        - HDMI_2_1
      supportedVICs:        # Capabilities.supportedVICs[]
        - VIC1_640_480_P_60_4_3
        - VIC16_1920_1080_P_60_16_9
        - VIC97_3840_2160_P_60_16_9
        - VIC118_3840_2160_P_120_16_9
      supportedHDCPProtocolVersions:  # Capabilities.supportedHDCPProtocolVersions[]
        - VERSION_1_X
        - VERSION_2_X
      supports3D: true      # Capabilities.supports3D
      supportsFRL: true     # Capabilities.supportsFRL
      supportsVRR: true     # Capabilities.supportsVRR
      supportsFreeSync: true # Capabilities.supportsFreeSync (only meaningful if supportsVRR is true)
      supportsQMS: true     # Capabilities.supportsQMS (requires supportsVRR to be true)
      supportsALLM: true    # Capabilities.supportsALLM
      supportsQFT: true     # Capabilities.supportsQFT
      supportsARC: true     # Capabilities.supportsARC
      supportsEARC: true    # Capabilities.supportsEARC

    - id: 1  # IHDMIInput.Id
      supportedVersions:
        - HDMI_1_4
        - HDMI_2_0
      supportedVICs:
        - VIC4_1280_720_P_60_16_9
        - VIC16_1920_1080_P_60_16_9
      supportedHDCPProtocolVersions:
        - VERSION_1_X
      supports3D: false
      supportsFRL: false
      supportsVRR: false
      supportsFreeSync: false
      supportsQMS: false
      supportsALLM: false
      supportsQFT: false
      supportsARC: true
      supportsEARC: false

  platformCapabilities:
    maximumConcurrentStartedPorts: 2  # PlatformCapabilities.maximumConcurrentStartedPorts
    freeSync: FREESYNC_PREMIUM_PRO    # PlatformCapabilities.freeSync

# Notes:
# - Only declare fields that are actually supported; omit or set to false otherwise.
# - supportedVICs must reflect actual hardware support, not full HDMI spec range.
# - Enum values must match those declared in the AIDL exactly (e.g., HDMI_2_1, VERSION_2_X).
```

This example declares two HDMI input ports, each with their own supported video formats (VICs), HDCP protocol versions, HDMI versions, and feature flags. The `platformCapabilities` section sets global constraints, such as the maximum number of concurrently started ports and FreeSync support level. Comments in the YAML show the mapping to the AIDL API.

For more details, see the Capabilities and PlatformCapabilities AIDL definitions and the YAML schema documentation.

