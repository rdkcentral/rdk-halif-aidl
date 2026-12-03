/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2024 RDK Management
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
package com.rdk.hal.audiodecoder;
import com.rdk.hal.audiodecoder.CSDAudioFormat;
import com.rdk.hal.audiodecoder.InputBufferMetadata;
import com.rdk.hal.audiodecoder.Property;
import com.rdk.hal.audiodecoder.PropertyValue;

/**
 *  @brief     Audio Decoder Controller HAL interface.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 *
 *  <h3>Exception Handling</h3>
 *  Unless otherwise specified, this interface follows standard Android Binder semantics:
 *  - <b>Success</b>: The method returns `binder::Status::Exception::EX_NONE` and all output parameters/return values
 * are valid.
 *  - <b>Failure (Exception)</b>: The method returns a service-specific exception (e.g., `EX_SERVICE_SPECIFIC`,
 * `EX_ILLEGAL_ARGUMENT`). In this case, output parameters and return values contain undefined (garbage) memory and must
 * not be used. The caller must ignore any output variables.
 */

@VintfStability
interface IAudioDecoderController {
    /**
     * Sets a property.
     *
     * @param[in] property              The key of a property from the Property enum.
     * @param[in] propertyValue         Holds the value to set.
     *
     * @returns boolean
     * @retval true     The property was successfully set.
     * @retval false    Invalid property key or value.
     *
     * @see getProperty()
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_ARGUMENT for invalid property and propertyValue.
     *
     */
    boolean setProperty(in Property property, in PropertyValue propertyValue);

    /**
     * Starts the audio decoder.
     *
     * The audio decoder must be in a ready state before it can be started.
     * If successful the audio decoder transitions to a `STARTING` state and then a `STARTED` state.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status EX_ILLEGAL_STATE
     *
     * @pre The resource must be in State::READY.
     *
     * @see open(), stop()
     */
    void start();

    /**
     * Stops the audio decoder.
     *
     * The decoder enters the `STOPPING` state and then any input data buffers that have been passed for decode but have
     * not yet been decoded are freed automatically.  This is effectively the same as a flush,
     * including the handling of output buffers described for `flush()`.
     * Once buffers are freed and the internal audio decoder state is reset, the decoder enters the `READY` state.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see start()
     */
    void stop();

    /**
     * Pass an encoded buffer of audio elementary stream data to the audio decoder
     * with per-buffer metadata.
     *
     * The audio decoder must be in a `STARTED` state.
     * Buffers can be either non-secure or secure to support SAP (Secure Audio Path).
     * Each call shall reference a single audio frame with a presentation timestamp
     * carried in `metadata.nsPresentationTime`.
     *
     * Buffer Ownership: Ownership of the buffer transfers to the Audio Decoder HAL
     * only when this call accepts the buffer (returns true). Once accepted, the HAL
     * is responsible for freeing the buffer after processing. The caller must not
     * modify or access the buffer after a successful call. If the call returns false
     * or throws an exception, ownership remains with the caller.
     *
     * `bufferHandle` MUST reference a valid encoded frame. This method only
     * submits data - it carries no end-of-stream signal. A client that has
     * submitted its final buffer ends the decode session out-of-band via
     * `signalEndOfStream()`, which drains the decoder.
     *
     * Throws `binder::Status::Exception::EX_ILLEGAL_STATE` if called after
     * `signalEndOfStream()` has been invoked on this session. This applies in
     * both tunnel and non-tunnel modes - the decoder input path is not
     * tunnelled.
     *
     * Each call is self-describing; the HAL MUST NOT carry any field of
     * `InputBufferMetadata` (including `trimStartNs`/`trimEndNs`) across calls.
     *
     * A PTS discontinuity is signalled by calling `signalDiscontinuity()`
     * before the first buffer that follows the discontinuity.
     *
     * @param[in] bufferHandle  A handle to the AV buffer containing the encoded
     *                          audio frame. MUST be a valid handle.
     * @param[in] metadata      Per-buffer metadata. See `InputBufferMetadata`.
     *
     * @returns boolean
     * @retval true   Buffer successfully queued for decoding. Buffer ownership transfers to HAL.
     * @retval false  Internal decode buffer queue is full. Buffer ownership remains with caller.
     *                The client SHOULD wait for `IAudioDecoderControllerListener.onDecodeBufferAvailable()`
     *                before retrying, to avoid wasted binder transactions. Continuing to call this
     *                method while the queue is full is permitted but will return `false` repeatedly
     *                until space is available.
     *
     * @exception binder::Status::Exception::EX_NONE for success
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE
     * @exception binder::Status::Exception::EX_ILLEGAL_ARGUMENT if `bufferHandle` is
     *            invalid.
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see InputBufferMetadata
     * @see signalDiscontinuity()
     * @see IAudioDecoderControllerListener.onFrameOutput()
     */
    boolean decodeBufferWithMetadata(in long bufferHandle, in InputBufferMetadata metadata);

    /**
     * Starts a flush operation on the decoder.
     *
     * The audio decoder must be in a state of `STARTED`.
     * Any input data buffers that have been passed for decode but have
     * not yet been decoded are automatically freed.
     *
     * Ownership of an output buffer passes to the client when the HAL issues
     * `onFrameOutput()` for it, even though the `oneway` callback may arrive
     * later. Output buffers with no `onFrameOutput()` yet issued are freed and
     * never delivered. Output buffers whose `onFrameOutput()` has been issued,
     * including callbacks still in flight, are the client's: the HAL does not
     * free them, and the client frees them with `IAVBuffer.free()` or passes
     * them on. Once this call returns, no `onFrameOutput()` is issued for data
     * submitted before it.
     * The internal audio decoder state is optionally reset.
     *
     * On completion the decoder transitions from `FLUSHING` to `STARTED` when
     * reset=false, and accepts input straight away. When reset=true it
     * transitions to `READY`, and `start()` is required before further input.
     *
     * <b>Flush during a pending end-of-stream:</b> if `flush()` is called after
     * `signalEndOfStream()` has been invoked but before
     * `IAudioDecoderControllerListener.onEndOfStream()` has fired, the flush
     * proceeds normally - input buffers not yet decoded are freed and any held
     * frames are discarded rather than drained, so none are emitted via
     * `onFrameOutput()`. The requested end-of-stream is still honoured: the HAL
     * fires `onEndOfStream()` exactly once after the flush completes, whichever
     * state the flush ends in.
     * The flush completes first: the decoder has entered `STARTED` or `READY`
     * and sent the `onStateChanged()` that ends `FLUSHING` before it sends
     * `onEndOfStream()`. The two callbacks are on separate listeners, so a
     * client must not rely on receiving them in that order; the state is
     * settled by the time the EOS is sent.
     *
     * @param[in] reset     When true, the internal audio decoder state is fully reset and the decoder
     *                      ends in `State::READY`. When false, it ends in `State::STARTED`.
     *
     * @exception binder::Status::Exception::EX_NONE for success
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see signalEndOfStream(), IAudioDecoderControllerListener.onEndOfStream()
     */
    void flush(in boolean reset);

    /**
     * Signals a discontinuity in the audio stream.
     *
     * This is the sole PTS discontinuity signal on the input side. The client
     * calls it between the last buffer before the discontinuity and the first
     * buffer after it: buffers passed to `decodeBufferWithMetadata()` after
     * this call returns are PTS discontinuous with every buffer passed before it.
     *
     * The decoder MUST reset its PTS tracking and interpolation state before
     * decoding the first buffer passed after this call, and MUST NOT
     * interpolate timestamps across the discontinuity. Buffers passed before
     * this call are decoded and output as normal.
     *
     * The first frame output from buffers passed after this call carries
     * `FrameMetadata.discontinuity = true`.
     *
     * @exception binder::Status::Exception::EX_NONE for success
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see FrameMetadata.discontinuity
     */
    void signalDiscontinuity();

    /**
     * Signals client-driven end-of-stream and drains the decoder.
     *
     * This is the discrete, authoritative "I will submit no further buffers"
     * signal. It is the only end-of-stream path on the input side - there is
     * no per-buffer EOS flag. Audio EOS is always client-signalled: no
     * supported audio elementary stream carries an in-bitstream EOS marker.
     *
     * On this call the HAL MUST decode and emit every held frame in
     * presentation order via `IAudioDecoderControllerListener.onFrameOutput()`
     * (each with its `FrameMetadata`), and then fire
     * `IAudioDecoderControllerListener.onEndOfStream()` exactly once after the
     * final frame. No held frame may be dropped on EOS.
     *
     * This is distinct from `stop()` and `flush()`, which abruptly discard any
     * held frames rather than draining them.
     *
     * A second call is a no-op. After this call any `decodeBufferWithMetadata()`
     * throws `EX_ILLEGAL_STATE`. The decoder remains in `STARTED` (drained)
     * until `flush(false)`, or `flush(true)` or `stop()` followed by `start()`. If `flush()` arrives after this
     * call but before `onEndOfStream()` has fired, the held frames are
     * discarded rather than drained, but the requested end-of-stream is still
     * honoured - `onEndOfStream()` fires once after the flush completes; see
     * `flush()`.
     *
     * Behaviour is identical in tunnel and non-tunnel modes - the MW calls this
     * method the same way. In tunnel mode the decoder->sink data flow is
     * vendor-internal; the vendor must implement the EOS signal propagation
     * from decoder to sink so the sink can fire
     * `onEndOfStream(nsPresentationTime)` with the correct presentation
     * timing. The MW observes the same sequencing in both modes:
     * `decoder.onEndOfStream()` (decode complete) followed by
     * `sink.onEndOfStream(nsPresentationTime)` (presentation complete).
     *
     * @exception binder::Status::Exception::EX_NONE for success
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE if the resource
     *            is not in State::STARTED, or if no buffers have ever been
     *            submitted on this session (no stream has started).
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see IAudioDecoderControllerListener.onEndOfStream()
     */
    void signalEndOfStream();

    /**
     * Sends codec-specific data to initialise the audio decoder.
     *
     * Some audio formats require out-of-band codec-specific data describing the audio stream,
     * which has been filtered from the container or provided by the application.
     * This must be invoked before any audio frame buffers are passed to `decodeBufferWithMetadata()`.
     *
     * For example, MPEG-4 Audio requires the AudioSpecificConfig, beginning with the audio object type.
     * Opus requires its identification header (OpusHead), passed as `CSDAudioFormat.OPUS_SPECIFIC_CONFIG`;
     * `MP4_AUDIO_SPECIFIC_CONFIG` is for AAC only and must not be used to carry Opus data.
     *
     * The accepted `CSDAudioFormat` values align with DVB, ISDB, HLS, and DASH broadcast/streaming standards.
     *
     * @see ISO/IEC 14496-3:2019
     * @see https://www.iso.org/standard/76383.html
     *
     * @param[in] csdAudioFormat   Codec-specific data format enum.
     * @param[in] codecData        Byte array containing the codec-specific data.
     *
     * @returns boolean
     * @retval true     The codec data was successfully set.
     * @retval false    Invalid parameter or empty codec data array.
     *
     * @exception binder::Status::Exception::EX_NONE for success
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE
     *
     *           Thrown if the resource is not in State::STARTED.
     *
     * @pre The decoder resource must be in State::STARTED.
     */
    boolean parseCodecSpecificData(in CSDAudioFormat csdAudioFormat, in byte[] codecData);

    /**
     * Sets the audio stream format hint before decoding begins.
     *
     * Provides the channel count and sample rate sourced from container
     * or demuxer metadata (e.g. GStreamer caps). Required for codecs
     * such as AC3/EAC3 where this information is not carried in
     * codec-specific data but is needed by the decoder and downstream
     * audio sink pipeline.
     *
     * For codecs that do carry format info in codec-specific data
     * (e.g. AAC AudioSpecificConfig), this method is optional - the
     * decoder will use the CSD values. If both are provided, the CSD
     * values take precedence.
     *
     * @param[in] channels    Number of audio channels.
     *                        Common values: 1 (mono), 2 (stereo),
     *                        6 (5.1 surround), 8 (7.1 surround).
     * @param[in] sampleRate  Sample rate in Hz.
     *                        Common values: 8000, 16000, 32000,
     *                        44100, 48000, 96000, 192000.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE if the resource is not in the READY state.
     * @exception binder::Status::Exception::EX_ILLEGAL_ARGUMENT if channels or sampleRate is <= 0.
     *
     * @pre The resource must be in State::READY.
     *
     * @see PCMMetadata.numChannels, PCMMetadata.sampleRate
     */
    void setAudioFormat(in int channels, in int sampleRate);
}
