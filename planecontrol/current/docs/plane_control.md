# Plane Control

The Plane Control HAL manages the platform’s video and graphics plane resources, exposing each plane as a resource with readable capabilities.  

It enables linking video sources - such as video sinks, HDMI input, and composite input - to a video plane. For graphics planes, graphics frame buffers are provided through `IGraphicsFbProvider` for EGL-based graphics display.  

Each plane is configurable through a set of properties that clients can read or modify, either individually or in batches.

## References

!!! info References
    |||
    |-|-|
    |**Interface Definition**|[planecontrol/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/planecontrol/current)|
    |**Interface Version**|`current`|
    | **API Documentation** | *TBD - Doxygen* |
    |**HAL Interface Type**|[AIDL and Binder](../introduction/aidl_and_binder.md)|
    |**VTS Tests**| [https://github.com/rdkcentral/rdk-halif-binder-test-planecontrol](https://github.com/rdkcentral/rdk-halif-binder-test-planecontrol) |
    |**Reference Implementation - vComponent**|**TBC**|

## Related Pages

!!! tip "Related Pages"
    - [Video Sink](../videosink/video_sink.md)

## Implementation Requirements

|#|Requirement | Comments|
|-|------------|---------|
| **HAL.PLANECONTROL.1** | Shall provide APIs to manage the geometry, z-order, visibility and other properties of graphics and video planes for tunnelled and non-tunnelled operational modes of the video pipeline.|
|**HAL.PLANECONTROL.2** |Shall allow tunnelled video sources from a video decoder/sink, a HDMI input or a composite input to be linked to a video plane for display.|
|**HAL.PLANECONTROL.3** | Shall provide an API to expose the plane resources and their capabilities for a client to discover.|
| **HAL.PLANECONTROL.4** | Shall provide an API to atomically set multiple properties of a plane which take effect at the next available vsync.|
| **HAL.PLANECONTROL.5** | Shall allow only 1 source to be mapped to any given video plane.|
| **HAL.PLANECONTROL.6** | Shall provide an API to atomically update multiple video source to video plane mappings.|
| **HAL.PLANECONTROL.7** | Shall provide a graphics frame buffer provider API for graphics planes where plane type is GRAPHICS. |
| **HAL.PLANECONTROL.8** | Shall provide APIs to create, commit and destroy graphics frame buffers via `IGraphicsFbProvider`.|
| **HAL.PLANECONTROL.9** | Shall notify clients when committed graphics frame buffers are released and available for reuse via `IGraphicsFbProviderListener`.|
| **HAL.PLANECONTROL.10** | A video plane shall apply the Active Format Description of its mapped source before `ASPECT_RATIO`, unless `AFD_ENABLE` is 0. | The AFD comes from `FrameMetadata.afd` for a Video Sink and from the AVI InfoFrame for an HDMI input. See [active-format-description](#active-format-description). |

## Interface Definition

|Interface Definition File | Description|
|--------------------------|------------|
|`IPlaneControl.aidl` | Plane Control HAL interface which provides the central API for video and graphics plane management.|
| `IPlaneControlListener.aidl` | Plane Control listener. A placeholder: no events are defined, so there are no asynchronous error callbacks. Calls on `IPlaneControl` report their own failures through return values and exceptions.|
| `IGraphicsFbProvider.aidl` | Graphics frame buffer provider interface for a graphics plane.|
| `IGraphicsFbProviderListener.aidl` | Listener interface for graphics frame release callbacks from the graphics frame buffer provider.|
| `AspectRatio.aidl` | Enum list of aspect ratios.|
| `PlaneCapabilities.aidl` | Parcelable describing a single plane resource capabilities.|
| `GraphicsFbCapabilities.aidl` | Parcelable describing graphics frame buffer provider capabilities for a graphics plane.|
| `GraphicsFbInfo.aidl` | Parcelable describing graphics frame metadata (frame ID, pixel width, pixel height, stride and offset).|
| `PlaneType.aidl` | Enum list of plane types.|
| `Property.aidl` | Enum list of plane properties.|
| `PropertyKVPair.aidl` | Parcelable of a single property key and value pair.|
| `SourcePlaneMapping.aidl` | Parcelable of a single source to plane mapping.|
| `SourceType.aidl` | Enum list of source types used in source plane mapping.|

## Initialization

The [systemd](../vsi/systemd/current/systemd.md) `hal-plane_control.service` unit file is provided by the vendor layer to start the service and should include [Wants](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html#Wants=) or [Requires](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html#Requires=)  directives to start any platform driver services it depends upon.

The Plane Control service depends on the Service Manager to register itself as a service.

Upon starting, the service shall register the `IPlaneControl` interface with the Service Manager using the String `IPlaneControl.serviceName` and immediately become operational.

## Product Customization

The `IPlaneControl.getCapabilities()` returns an array of `PlaneCapabilities` parcelables to uniquely represent all of the plane resources supported by the vendor layer.

Typically, the plane index (resource ID) value starts at 0 for the first video plane and increments by 1 for each additional video plane, followed by the graphic plane(s).

The `PlaneCapabilities` parcelable returned by the `IPlaneControl.getCapabilities()` function lists all capabilities supported by a plane resource.
- Concurrent control of plane resources is allowed by multiple clients. The RDK middleware is responsible for ensuring only 1 controlling client is active at any given time.

## System Context

The Plane Control service provides functionality to multiple clients which exist inside the RDK middleware.

Typically, video planes are linked to video sources when a GStreamer pipeline is created in the RDK middleware. The geometry of the video planes can be manipulated by the Window Manager through a separate client connection.

Graphics planes may expose `IGraphicsFbProvider` for EGL-based graphics frame rendering and commit.

```mermaid
flowchart TD
    %% --- Components ---
    RDKClientComponent["RDK Client Component"]
    IPlaneControlListener["IPlaneControlListener"]
    IGraphicsFbProvider["IGraphicsFbProvider"]
    IGraphicsFbProviderListener["IGraphicsFbProviderListener"]

    subgraph Connections["Vendor Layer"]
        subgraph IPlaneControlHAL["Plane Control HAL"]
            IPlaneControl["IPlaneControl"]
        end

        subgraph OutputComponents[" "]
            VideoPlane0["Video Plane 0"]
            VideoPlane1["Video Plane 1"]
            VideoPlane2["Graphics Plane 2"]
        end
    end

    %% --- Function Calls Over Single Line ---
    RDKClientComponent -- getCapabilities() <br> getGraphicsFbProvider() <br> setVideoSourceDestinationPlaneMapping() <br> getVideoSourceDestinationPlaneMapping() <br> getProperty() <br> setProperty() <br> getPropertyMulti() <br> setPropertyMultiAtomic() <br> registerListener() <br> unregisterListener() --> IPlaneControl
    
    RDKClientComponent -- getCapabilities()
    createGraphicsFb()
    commitGraphicsFb()
    destroyGraphicsFb()
     --> IGraphicsFbProvider

    IPlaneControlListener --> RDKClientComponent
    IGraphicsFbProviderListener --> RDKClientComponent

    %% --- Wrapped Connections in a Subgraph ---
        IPlaneControl --> IPlaneControlListener
        IPlaneControl --> IGraphicsFbProvider
        IGraphicsFbProvider --> IGraphicsFbProviderListener
        IPlaneControl -.-> VideoPlane0
        IPlaneControl -.-> VideoPlane1
        IPlaneControl -.-> VideoPlane2

    %% --- Apply Colors ---
    classDef background fill:#121212,stroke:none,color:#E0E0E0;
    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef lightGrey fill:#616161,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef default fill:#1E1E1E,stroke:#E0E0E0,stroke-width:1px,color:#E0E0E0;

    RDKClientComponent:::blue
    IPlaneControl:::wheat
    IPlaneControlListener:::wheat
    IGraphicsFbProvider:::wheat
    IGraphicsFbProviderListener:::wheat
    VideoPlane0:::green
    VideoPlane1:::green
    VideoPlane2:::green

```

## Resource Management

The `IPlaneControl` interface provides access to all of the plane resource instances offered by the platform.

Each plane resource instance is assigned a unique integer resource ID or index, which is used in the `IPlaneControl` function calls to indicate which plane is being accessed.

Any number of clients can access the `IPlaneControl` service and access plane settings.

The diagram below shows the relationship between the interface and resource instances.

```mermaid
graph

    %% --- Encapsulating Everything Inside "Audio Decoder HAL" ---
    subgraph Connections["Plane Control HAL"]
        IPlaneControl("IPlaneControl")

        %% --- Audio Decoder Manager Service Spawns Instances ---
        IPlaneControl --> ADI1("Video Plane <br> RESOURCE_ID = 0")
        IPlaneControl --> ADI2("Video Plane <br> RESOURCE_ID = 1")
        IPlaneControl --> ADI3("Graphics Plane <br> RESOURCE_ID = 2")
    end

    %% --- High Contrast Styling (Rounded Box Simulation) ---
    classDef background fill:#121212,stroke:none,color:#E0E0E0;
    classDef manager fill:#388E3C,stroke:#1B5E20,stroke-width:2px,color:#FFFFFF;
    classDef instance1 fill:#FFC107,stroke:#FF8F00,stroke-width:2px,color:#000000;
    classDef instance2 fill:#FF9800,stroke:#E65100,stroke-width:2px,color:#000000;
    classDef instance3 fill:#F44336,stroke:#B71C1C,stroke-width:2px,color:#FFFFFF;


    %% --- Apply Colors ---
    class IPlaneControl manager;
    class ADI1 instance1;
    class ADI2 instance2;
    class ADI3 instance3;

    %% --- Consistent Link Colors Per Instance ---
    %% Yellow for Instance 0
    linkStyle 0 stroke:#AA8800,stroke-width:2px;
    %% Orange for Instance 1
    linkStyle 1 stroke:#CC5500,stroke-width:2px;
    %% Red for Instance 2
    linkStyle 2 stroke:#CC2200,stroke-width:2px;
```

## Plane Types and Fixed Configuration

For the 2 types of planes (video and graphics) there are fixed configurations which they are expected to hold.

|Plane Type | Fixed Configuration|
|-----------|--------------------|
| **Video** |If there is no video to display on a visible plane, then it shall render transparent black. <br>The z-order is dynamic only for video planes.<br> Primary video plane shall always be listed at resource index 0.|
| **Graphics** |When the plane type is GRAPHICS, `getGraphicsFbProvider()` provides graphics frame creation, commit, and destroy operations.|

## Graphics Frame Providers

- Plane Control supports graphics frame buffers via `IGraphicsFbProvider`.
- Clients should first query `IPlaneControl.getCapabilities()` and confirm the target plane is of type GRAPHICS.
- If supported, clients open the provider using `IPlaneControl.getGraphicsFbProvider()` and use provider APIs to create, render, commit, and destroy frames.

### Graphics Frame Buffer Lifecycle

Use the following sequence for each graphics plane:

1. Discover provider support:
Call `IPlaneControl.getCapabilities()` and confirm the target plane is of type GRAPHICS.
2. Open provider:
Call `IPlaneControl.getGraphicsFbProvider(planeResourceIndex, graphicsFbProviderListener)`.
3. Create one or more frame buffers:
Call `IGraphicsFbProvider.createGraphicsFb(width, height, outInfo)`.
The returned file descriptor is the graphics buffer memory, and `outInfo` provides metadata such as `graphicsFbId`, stride, and offset. Supported format and modifier values are defined in `GraphicsFbCapabilities` and should be obtained via `IGraphicsFbProvider.getCapabilities()`.
4. Render into the buffer:
Use the returned graphics buffer and metadata with the client graphics stack (for example EGL/GL) to draw a frame.
5. Commit for display:
Call `IGraphicsFbProvider.commitGraphicsFb(graphicsFbId)` to queue the frame for presentation.
This call is non-blocking.
6. Reuse released buffers:
Wait for `IGraphicsFbProviderListener.onGraphicsFbReleased(oldGraphicsFbId, timestampNs)` before reusing a previously displayed buffer.
7. Destroy buffers when no longer needed:
Call `IGraphicsFbProvider.destroyGraphicsFb(graphicsFbId)` for each created buffer during shutdown or reconfiguration.

The number of simultaneously created buffers must not exceed `maxGraphicsFrameBuffers`, and created dimensions must not exceed `maxGraphicsFbWidth` and `maxGraphicsFbHeight`.

```mermaid
sequenceDiagram
    participant Client as RDK Client
    participant PC as IPlaneControl
    participant Provider as IGraphicsFbProvider
    participant Listener as IGraphicsFbProviderListener
    participant Plane as Graphics Plane

    Client->>PC: getCapabilities()
    PC-->>Client: PlaneCapabilities[] (type == GRAPHICS)

    Client->>PC: getGraphicsFbProvider(planeId, listener)
    PC-->>Client: IGraphicsFbProvider

    Client->>Provider: createGraphicsFb(width, height, outInfo)
    Provider-->>Client: ParcelFileDescriptor + GraphicsFbInfo(graphicsFbId)

    Client->>Client: Render into graphics buffer
    Client->>Provider: commitGraphicsFb(graphicsFbId)
    Provider->>Plane: Queue frame for display

    Plane-->>Provider: Previous frame released
    Provider-->>Listener: onGraphicsFbReleased(oldGraphicsFbId, timestampNs)
    Listener-->>Client: Buffer available for reuse

    Client->>Provider: destroyGraphicsFb(graphicsFbId)
```

## Video Planes

Video sources (video sinks, HDMI inputs, and composite inputs) can be mapped to destination video planes for presentation.

A video plane can only be mapped to one video source at a time, and any attempt to set additional video sources shall fail.

Mapping is a display-side operation and a video source keeps running across a mapping change. Unmapping a Video Sink leaves its session state, frame queue and AV Clock synchronisation untouched, which is what allows a source to be unmapped, swapped between planes and remapped while playing. Video Sink behaviour with no plane mapped is covered in [Video Sink](../videosink/video_sink.md).

### Aspect Ratio and Overscan

The aspect ratio of a video frame depends on both its stored dimensions and the shape of its pixels:

| Term | Meaning |
|------|---------|
| Storage aspect ratio (SAR) | Stored frame width divided by frame height. For example, a 720 × 576 frame has a SAR of 5:4. |
| Pixel aspect ratio (PAR) | Pixel width divided by pixel height. Pixels need not be square. |
| Display aspect ratio (DAR) | Displayed image width divided by image height. Calculate it as `SAR × PAR`; for example, `5:4 × 16:15 = 4:3`. |

Source metadata can also identify the active part of a frame. Depending on the source, this may include Active Format Description (AFD) or bar data. The video plane applies this information together with the aspect-ratio property, as described in [Active Format Description](#active-format-description).

The `ASPECT_RATIO` property selects how a video frame is fitted to its plane:

| Value | Behaviour |
|-------|-----------|
| `FULL_WITH_ASPECT` | Show the complete frame without distorting its proportions. Letterbox or pillarbox bars may be needed. |
| `FULL_STRETCH` | Fill the plane with the complete frame; this may distort its proportions. |
| `ZOOM_WITH_ASPECT` | Fill the plane without distorting proportions; some of the frame may be cropped. |

The following examples show a 4:3 MPEG source with AFD 0 rendered in 4:3 and 16:9 displays under the three policies. Reproduced with permission from Lucien Kennedy-Lamb's *EntOS Audio & Video - Aspect Ratio & Overscan HLA*.

| Aspect-ratio mode | Example |
|-------------------|---------|
| `FULL_WITH_ASPECT` (normal/auto) | ![MPEG 4:3 AFD 0 shown on 4:3 and 16:9 displays in normal/auto mode; the 16:9 display uses pillarbox bars.](images/luc_aspect_auto_4_3.jpg) |
| `FULL_STRETCH` (16:9 fill) | ![MPEG 4:3 AFD 0 shown on 4:3 and 16:9 displays in 16:9 fill mode; the 16:9 display stretches the image.](images/luc_aspect_stretch_4_3.jpg) |
| `ZOOM_WITH_ASPECT` (zoom) | ![MPEG 4:3 AFD 0 shown on 4:3 and 16:9 displays in zoom mode; the 16:9 display fills the screen by cropping the image.](images/luc_aspect_zoom_4_3.jpg) |

`OVERSCAN` is a read-write integer percentage applied equally to all edges of a video plane. A value of `0` displays the full image; the property applies only to `VIDEO` planes. The HAL definition does not specify a supported range or a universal percentage-to-pixel conversion, so clients must use the behaviour documented by the platform implementation.

Some video pipelines define an overscan value per edge. For example, cropping 3% from each edge leaves 94% of the frame width and height visible. This is an example of a pipeline convention, not a conversion rule guaranteed by the Plane Control API.

![Example of a per-edge overscan crop: three per cent removed from each edge leaves 94 per cent of the frame width and height visible.](images/overscan_per_edge.svg)

Supported overscan values are platform-dependent. HDMI aspect-ratio signalling and sink capabilities are described in [HDMI Output](../hdmioutput/hdmi_output.md).

A call to the `setVideoSourceDestinationPlaneMapping()` allows for multiple sources and planes to be mapped and can perform complex operations such as plane swapping between main and PIP video.

The sequence of calls below shows how main video and PIP video can be mapped separately and then swapped.

### Main Video on Plane 0

- The main video using video sink 0 is displayed on video plane 0. 
- AV playback is started.

```c++
SourcePlaneMapping[] =
{
    sourceType = SourceType::VIDEO_SINK,
    sourceIndex = 0,
    destinationPlaneIndex = 0
}
```

### 2. PIP Video on Plane 1

- The PIP video using video sink 1 is displayed on video plane 1.
- AV playback is started.

```c++
SourcePlaneMapping[] =
{
    sourceType = SourceType::VIDEO_SINK,
    sourceIndex = 1,
    destinationPlaneIndex = 1
}
```

### 3a. Swapping Main and PIP Planes

- First variant: The destination plane indices for main and PIP are swapped in a single call.

```c++
SourcePlaneMapping[] =
{
  sourceType = SourceType::VIDEO_SINK,
  sourceIndex = 0,
  destinationPlaneIndex = 1
},
{
  sourceType = SourceType::VIDEO_SINK,
  sourceIndex = 1,
  destinationPlaneIndex = 0
}
```

### 3b. Unmapping Main and Moving PIP

- Second variant: The destination plane index for PIP is moved to plane 0 and main is unmapped.

```c++
SourcePlaneMapping[] =
{
    sourceType = SourceType::VIDEO_SINK,
    sourceIndex = 0,
    destinationPlaneIndex = -1 // -1 indicates unmapping
},
{
    sourceType = SourceType::VIDEO_SINK,
    sourceIndex = 1,
    destinationPlaneIndex = 0
}
```

## Stopping Video Display

When video is being stopped, the video source must also be unmapped from the plane.

The plane unmapping can technically be performed before or after the video source is stopped.

The `setVideoSourceDestinationPlaneMapping()` function can be used to unmap one or more video sources from planes.

- Video sink 0 is unmapped from plane 0.

```c++
SourcePlaneMapping[]=
{
    sourceType = SourceType::VIDEO_SINK,
    sourceIndex = 0, 
    destinationPlaneIndex = -1
}
```

## Z-Order

The default z-order for planes is linked to their resource ID (index).

The z-order can be changed by setting the `ZORDER` property on a plane.

Higher z-order planes display over the top of lower z-order planes.

A virtual background plane of opaque black or ultra-black (RGB=0,0,0 or YUV=0,0,0) shall be used to display when no plane pixel is visible above it.

The diagram below shows a typical default plane resource configuration for 2 video planes and a single graphics plane.

![z-order](./z-order-layering.png)

## Compositor

The compositor is a platform component responsible for blending the raster in the visible planes using z-order and alpha settings to produce a single output display image.

For STB devices the display image is scaled and output over HDMI and for TV devices it is scaled and displayed on the panel.

There is explicit HAL API exposed for the compositor as it is expected to be configured and managed privately by the vendor layer implementation based on the plane properties.

## Plane Dimensions & Geometry Control

When properties affecting the plane geometry are changed by the client, they shall take immediate effect on the next available vsync.

For video planes, if there is already a video frame displayed on a plane that remains visible, then it shall be updated to reflect the new geometry settings.

The frameWidth and frameHeight in the Capabilities specify the pixel coordinate system of the plane reference frame, when used for positioning and scaling the plane.  The plane properties X, Y, WIDTH and HEIGHT are all defined in terms of the reference frame geometry.

The maxWidth and maxHeight specify the maximum size the plane can be scaled to within the reference frame.

While a primary video plane commonly supports full screen display (maxWidth=frameWidth and maxHeight=frameHeight), it may not always be the case for other video planes.

If a plane has a size limitation (e.g. 1/4 screen) then the maxWidth and maxHeight must reflect this limitation. 

There is no limitation on the positioning of a plane within its reference frame.

![Plane Control Geometry](./plane_dimensions.png)

**Reference frame: `frameWidth` and `frameHeight`**

`frameWidth` and `frameHeight` define the coordinate space for a plane's geometry. The plane properties `X`, `Y`, `WIDTH` and `HEIGHT` are always given in this space, whatever the output resolution.
- The vendor layer implementation sets the values for each plane. They do not change at runtime and are not the current output resolution.
- On a product capable of UHD display, a video plane's frame is typically 3840 × 2160 pixels. A graphics plane's frame may be smaller, for example 1920 × 1080.
- The vendor layer implements a blender that composites all visible planes, each using the geometry set in its plane properties, into the output coordinate space: the physical panel, or the current output video mode.
- Clients position each plane in its own reference frame. They never need the output resolution, and they do not recompute geometry when it changes.

**Plane size limit: `maxWidth` and `maxHeight`**

`maxWidth` and `maxHeight` are the largest size the plane can be scaled to, measured in its reference frame (`maxWidth` ≤ `frameWidth`, `maxHeight` ≤ `frameHeight`). A primary video plane usually supports full screen. Other planes may be limited, for example to a quarter of the screen, and their max values must say so. A plane may be positioned anywhere within its reference frame.

**Graphics buffer size**

A graphics buffer's size (up to `maxGraphicsFbWidth` × `maxGraphicsFbHeight`) is independent of the plane's reference frame. The plane scales the buffer to its `WIDTH` and `HEIGHT`.

## Active Format Description

A video plane applies the Active Format Description (AFD) of the source mapped to it. Each source type delivers the AFD to the plane inside the vendor layer; the client only sets `Property::AFD_ENABLE` and `Property::ASPECT_RATIO`.

```mermaid
flowchart LR
    VD["Video Decoder<br/>afd_data, bar_data"] -- "FrameMetadata.afd<br/>active rectangle" --> VS["Video Sink"]
    VS -- "frame + FrameMetadata" --> P["Video plane"]
    HI["HDMI Input<br/>AVI InfoFrame"] -- "R3..R0, M1M0<br/>bar info" --> P
    CI["Composite Input"] -- "no AFD" --> P
    MW["RDK client"] -- "AFD_ENABLE<br/>ASPECT_RATIO" --> P
    P --> D["Plane rectangle on the display"]
```

| Source | AFD | Active area | Picture aspect ratio |
|---|---|---|---|
| Video Sink | `FrameMetadata.afd`, extracted by the decoder as described in [Video Decoder](../videodecoder/video_decoder.md#active-format-description) | `FrameMetadata` `activeX`, `activeY`, `activeWidth`, `activeHeight` | Active area dimensions × `parX`:`parY` |
| HDMI Input | AVI InfoFrame Data Byte 2 bits R3..R0, valid when Data Byte 1 bit A0 is 1 | Received frame less the bars in Data Bytes 6–13, valid when Data Byte 1 bits B1B0 are non-zero | Active area dimensions × source pixel aspect ratio |
| Composite Input | None; treated as AFD 0 | Received frame | Received frame |

The HDMI Input HAL also reports the AVI InfoFrame to the client through `IHDMIInputControllerListener.onAVIInfoFrame()`. The client does not pass the AFD on to Plane Control.

For HDMI input, derive the source pixel aspect ratio from the full received
picture's aspect ratio and pixel dimensions, using AVI M1M0 or the applicable
VIC or timing fallback. Apply that pixel aspect ratio to the active area
dimensions after bar removal. For example, a 1920 × 1080 picture signalled
as 16:9 has square pixels; removing 240-pixel bars from both sides leaves a
1440 × 1080 active area with a 4:3 display aspect ratio.

### Applying the AFD

The plane presents a source frame in three steps:

1. The AFD code selects the **image area** within the active area, and for codes 13–15 a **protected area** within the image area, from the table below. The image area is the largest rectangle of its specified aspect ratio inside the active area; the protected area is the largest rectangle of its specified aspect ratio inside the selected image area. Both are centred unless the table says otherwise.
2. `Property::ASPECT_RATIO` places the image area in the plane rectangle:
    - `FULL_WITH_ASPECT`: the image area is scaled to fit inside the plane, with letterbox or pillarbox bars.
    - `ZOOM_WITH_ASPECT`: the image area is scaled to fill the plane and cropped. When there is a protected area, the crop stops at the protected area's edges and the remaining space gets bars.
    - `FULL_STRETCH`: the image area is stretched to the plane.
3. `Property::OVERSCAN` is applied to the result.

| AFD code | Image area within the active area | Protected area |
|---|---|---|
| 0 | Whole active area (AFD unknown or not signalled) | None |
| 2 | 16:9, top-aligned | None |
| 3 | 14:9, top-aligned | None |
| 4 | Whole active area (the aspect ratio wider than 16:9 is given by the bar data) | None |
| 8 | Whole active area | None |
| 9 | 4:3 | None |
| 10 | 16:9 | None |
| 11 | 14:9 | None |
| 13 | 4:3 | 14:9 |
| 14 | 16:9 | 14:9 |
| 15 | 16:9 | 4:3 |
| 1, 5–7, 12 | Reserved: treated as AFD 0 | None |

A reserved or otherwise invalid AFD value is treated as AFD 0. Bar data and
codec cropping still define the active area.

A change of AFD, active area or `ASPECT_RATIO` takes effect on the first frame it applies to, with no blank or repeated frame.

The cases where the AFD changes the picture, on a full-screen plane:

| Source frame | AFD | Plane | `ASPECT_RATIO` | Presented |
|---|---|---|---|---|
| 4:3, carrying a 16:9 letterboxed picture | 10 | 16:9 | `FULL_WITH_ASPECT` | The 16:9 picture fills the plane. Without the AFD it is pillarboxed with the coded letterbox inside it. |
| 16:9, carrying a 4:3 pillarboxed picture | 9 | 4:3 | `FULL_WITH_ASPECT` | The 4:3 picture fills the plane. Without the AFD it is letterboxed with the coded pillarbox inside it. |
| 16:9 | 14 | 4:3 | `ZOOM_WITH_ASPECT` | The centre 14:9 fills the plane width, with thin letterbox bars. |
| 16:9 | 15 | 4:3 | `ZOOM_WITH_ASPECT` | The centre 4:3 fills the plane. |

### Ignoring the AFD

`Property::AFD_ENABLE` is set per video plane and defaults to 1. With `AFD_ENABLE` set to 0 the plane treats the AFD as 0 for every source: the image area is the whole active area, and `ASPECT_RATIO` alone decides the presentation. Bars signalled in bar data or by the codec's cropping still bound the active area. On graphics planes the property is fixed at 0 and is read-only.

The setting belongs to the plane, not the source, so it holds across `setVideoSourceDestinationPlaneMapping()` changes. Like the other plane properties it takes effect at the next vsync and can be set atomically with the geometry through `setPropertyMultiAtomic()`.

## Alpha Blending

Where a plane is configured to use a translucent alpha setting (`Property::ALPHA = 1..254`), the porter-duff operation shall be `OVER` using pre-multiplied alpha.

## Plane Display Latency

The `vsyncDisplayLatency` in `PlaneCapabilities` indicates the delay of video or graphics presentation changes before final output.

For example, video planes may have latency incurred by vendor specific PQ pipelines or MEMC processing and graphics planes may have latency incurred by vendor specific double buffering or composition.

Understanding the latencies for each plane is important when performing display synchronisation between different planes.

For example, when subtitles on the graphics plane need to be displayed with a particular video frame the application rendering the subtitles needs to understand any latency difference between a video plane and the graphics plane to compensate for any differences.
