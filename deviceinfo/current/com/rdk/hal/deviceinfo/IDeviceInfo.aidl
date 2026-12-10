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
package com.rdk.hal.deviceinfo;
import com.rdk.hal.deviceinfo.Capabilities;
import com.rdk.hal.deviceinfo.Property;

/**
 *  @brief     Device Information HAL interface.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 *  @author    Amit Patel
 *  @author    Milorad Neskovic
 *  @author    Tijo Thomas
 *  @author    Gerald Weatherup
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
interface IDeviceInfo {
    /** The service name to publish. To be returned by getServiceName() in the derived class. */
    const @utf8InCpp String serviceName = "DeviceInfo";

    /**
     * Gets the capabilities of the Device Info service.
     *
     * @returns Capabilities parcelable.
     *
     */
    Capabilities getCapabilities();

    /**
     * Gets a persisted device property by key.
     *
     * On success, returns a `Property` parcelable carrying the property's value
     * and its type (see Property.aidl). The value matches the key's `pattern`
     * in the product's HAL Feature Profile.
     * @see `PropertyType.aidl` for supported formats and validation rules.
     *
     * Property key strings must be one of the keys listed in `getCapabilities().supportedProperties[]`.
     *
     * A key the HAL Feature Profile marks `mandatory` is always in
     * `supportedProperties[]` and never returns null: the device is not
     * provisioned until it holds a valid value for every mandatory key. The
     * value is empty only where the product's profile allows it.
     *
     * @param[in] propertyKey  The key of a property to retrieve.
     * @returns Property parcelable with the value and its type, or null if the key is not supported.
     *
     *
     * @see getCapabilities(), Property.aidl, PropertyType.aidl
     */
    @nullable Property getProperty(in @utf8InCpp String propertyKey);

    /** @} */
}
