/**
    Vulkan Common - Device
    
    Copyright:
        Copyright © 2026, Kitsunebi Games
        Copyright © 2026, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.device;
import niovk.common.buffer;
import niovk.common.texture;
import niovk.common.shader;
import niovk.common.surface;
import niobium;
import numem;
import nulib;
import nulib.math : min;

import vulkan;
import niovk.common.heap.allocator;
import niovk.common.chain;
import niovk.common.rc;
import niovk.driver;

import vulkan.core;
import vulkan.khr.external_memory;
import vulkan.ext.attachment_feedback_loop_layout;
import vulkan.ext.mesh_shader;
import vulkan.ext.swapchain_maintenance1;
import vulkan.khr.swapchain_maintenance1;

/**
    Base factory class that tests and creates a Vulkan backend based
    on the features supported by a device.
*/
abstract class NvkDeviceFactory : NuObject {
private:
@nogc:
    NvkDriver driver_;

public:

    /**
        Registered factory initializers.
    */
    __gshared vector!(NvkDeviceFactory function(NvkDriver)) factoryInitializers;

    /**
        The driver which created this factory.
    */
    final @property NvkDriver driver() => driver_;

    /**
        Constructs a new factory.
    */
    this(NvkDriver driver) {
        this.driver_ = driver;
    }

    /**
        Attempts to create a new device from the given information.

        Params:
            info = The information about the device.

        Returns:
            A new $(D NvkDevice) on success,
            $(D null) on failure.
    */
    abstract NvkDevice tryCreate(ref NvkPhysicalDeviceInfo info);
}

/**
    Registers a device factory with Nvk at C Runtime Initialization.
*/
mixin template RegisterDeviceFactory(FactoryT) {
    pragma(crt_constructor)
    void _module_init() @nogc nothrow {
        NvkDeviceFactory.factoryInitializers ~= 
            (NvkDriver driver) => nogc_trynew!FactoryT(driver);
    }
}

/**
    Base class of each backend's Vulkan device.

    Contains common functionality all versions of Vulkan supports.
*/
abstract class NvkDevice : NioDevice {
private:
@nogc:
    NvkDriver driver_;
    NvkPhysicalDeviceInfo deviceInfo_;
    VkDevice handle_;
    NvkAllocator allocator_;

protected:

    /**
        Gets a VkQueue from the underlying vulkan device.

        Params:
            queueFamily = The queue family.
            index = The index of the queue to get.
    */
    final VkQueue getQueue(uint queueFamily, uint index) {
        VkQueue queue_;
        vkGetDeviceQueue(handle_, queueFamily, index, queue_);
        return queue_;
    }

    /**
        Constructs a new NvkDevice.

        Params:
            driver =        The driver that created the device.
            deviceInfo =    Information about the device.
            device =        The created Vulkan device, must NOT be null.
    */
    this(NvkDriver driver, ref NvkPhysicalDeviceInfo deviceInfo, VkDevice device) {
        this.driver_ = driver;
        this.deviceInfo_ = deviceInfo;
        this.handle_ = device;
        this.allocator_ = nogc_trynew!NvkPoolAllocator(deviceInfo.device, handle_, 
            NvkPoolAllocatorDescriptor(
                size: 134_217_728, 
            )
        );
    }

public:

    /**
        The driver that created this device.
    */
    final @property NvkDriver driver() => driver_;

    /**
        Low level handle for the device.
    */
    final @property VkDevice handle() => handle_;

    /**
        Low level handle for the physical device.
    */
    final @property VkPhysicalDevice physicalDevice() => deviceInfo_.device;

    /**
        The device's allocator.
    */
    final @property NvkAllocator allocator() => allocator_;

    /**
        Whether swapchain fences are supported.
    */
    final @property bool supportsSwapchainFence() => deviceInfo_.supportsSwapchainFence;
    
    /**
        Name of the device.
    */
    override @property string name() => deviceInfo_.deviceName;

    /**
        Features supported by the device.
    */
    override @property NioDeviceFeatures features() => deviceInfo_.features;

    /**
        Limits of the device.
    */
    override @property NioDeviceLimits limits() => deviceInfo_.limits;

    /**
        Type of the device.
    */
    override @property NioDeviceType type() => deviceInfo_.deviceType;

    /**
        Vulkan Memory Properties.
    */
    final @property VkPhysicalDeviceMemoryProperties memoryProperties() => deviceInfo_.memoryProperties;

    /// Destructor.
    ~this() {
        if (stagingBuffer_)
            stagingBuffer_.release();
        
        if (stagingQueue_)
            stagingQueue_.release();

        nogc_delete(allocator_);
        vkDestroyDevice(handle_, null);
    }




    //---------------------------------------------------------------------------//
    //                             Staging Buffer
    //---------------------------------------------------------------------------//
private:
    NioCommandQueue stagingQueue_;
    NioBuffer       stagingBuffer_;

    /// Updates the staging buffer to fit a new size if it's greater
    /// than its current size.
    void updateStagingBuffer(uint size) {
        if (!stagingQueue_) {
            this.stagingQueue_= this.createQueue(
                NioCommandQueueDescriptor(
                    maxCommandBuffers: 4
                )
            );
        }

        if (!stagingBuffer_ || size > stagingBuffer_.size) {
            if (stagingBuffer_) {
                stagingBuffer_.release();
                stagingBuffer_ = null;
            }

            stagingBuffer_ = this.createBuffer(NioBufferDescriptor(
                usage: NioBufferUsage.transfer,
                storage: NioStorageMode.sharedStorage,
                size: size
            ));
        }
    }

public:

    /**
        Creates a new surface to render to.

        Params:
            desc = Descriptor for the surface.

        Returns:
            A new $(D NioSurface) on success,
            $(D null) otherwise.
    */
    override NioSurface createSurface(NioSurfaceDescriptor desc) {
        return NvkSurface.tryCreateSurface(this, desc);
    }

    /**
        Creates a new buffer.

        The buffer is created on the internal device heap, managed
        by Niobium itself.

        Params:
            desc = Descriptor for the buffer.
        
        Returns:
            A new $(D NioBuffer) or $(D null) on failure.
    */
    override NioBuffer createBuffer(NioBufferDescriptor desc) {
        return NvkBuffer.tryCreateBuffer(this, desc, null);
    }

    /**
        Creates a new texture.

        The texture is created on the internal device heap, managed
        by Niobium itself.

        Params:
            desc = Descriptor for the texture.
        
        Returns:
            A new $(D NioTexture) or $(D null) on failure.
    */
    override NioTexture createTexture(NioTextureDescriptor desc) {
        return NvkTexture.tryCreateTexture(this, desc, null);
    }

    /**
        Creates a new texture which can be shared between process
        boundaries.

        Params:
            desc = Descriptor for the texture.
        
        Returns:
            A new $(D NioTexture) on success,
            $(D null) otherwise.
    */
    override NioTexture createSharedTexture(NioTextureDescriptor desc)  {
        return NvkTexture.tryCreateTextureShared(this, desc, null);
    }

    /**
        Creates a new shader library from compiled shader data.

        Params:
            data = The compiled shader program.
        
        Returns:
            A new $(D NioLibrary) on success,
            $(D null) otherwise.
    */
    override NioLibrary createLibraryFromData(ubyte[] data) {
        return NvkLibrary.tryCreateLibrary(this, data);
    }

    /**
        Creates a new shader library from a file.

        Params:
            file = The path to the file.
        
        Returns:
            A new $(D NioLibrary) on success,
            $(D null) otherwise.
    */
    override NioLibrary createLibraryFromFile(string file) {
        return null; // TODO: Implement with FileStream
    }
    
    /**
        Uploads data to the texture using a device-internal
        transfer queue.

        Params:
            texture =   Target texture
            region =    The region of the texture to upload to.
            level =     The mipmap level of the texture to upload to.
            slice =     The array slice of the texture to upload to, for non-array textures, set to 0.
            data =      The data to upload.
            rowStride = The stride of a single row of pixels.
    */
    final void uploadDataToTexture(NioTexture texture, NioRegion3D region, uint level, uint slice, void[] data, uint rowStride) {
        this.updateStagingBuffer(texture.size);

        stagingBuffer_.upload(data, 0);
        if (auto cmdbuffer = stagingQueue_.fetch()) {
            auto transferPass = cmdbuffer.beginTransferPass();
                transferPass.insertBarrier(NioPipelineStage.transfer, NioPipelineStage.all);
                transferPass.copy(
                    NioBufferSrcInfo(
                        buffer: stagingBuffer_, 
                        offset: 0, 
                        rowLength: rowStride,
                        extent: region.extent
                    ), 
                    NioTextureDstInfo(
                        texture: texture,
                        slice: slice,
                        level: level,
                        origin: region.origin
                    )
                );
            transferPass.endEncoding();

            stagingQueue_.commit(cmdbuffer);
            cmdbuffer.await();
            cmdbuffer.release();
        }
    }
    
    /**
        Downloads data from the texture using a device-internal
        transfer queue.

        Params:
            texture =   Source texture
            region =    The region of the texture to upload to.
            level =     The mipmap level of the texture to upload to.
            slice =     The array slice of the texture to upload to, for non-array textures, set to 0.
            rowStride = The stride of a single row of pixels.
    
        Returns:
            A nogc slice of the data from the texture,
            or $(D null) on failure.
    */
    final void[] downloadDataFromTexture(NioTexture texture, NioRegion3D region, uint level, uint slice, uint rowStride) {
        void[] result;
        this.updateStagingBuffer(texture.size);

        if (auto cmdbuffer = stagingQueue_.fetch()) {
            auto transferPass = cmdbuffer.beginTransferPass();
                transferPass.insertBarrier(NioPipelineStage.transfer, NioPipelineStage.all);
                transferPass.copy(
                    NioTextureSrcInfo(
                        texture: texture,
                        slice: slice,
                        level: level,
                        origin: region.origin,
                        extent: region.extent
                    ), 
                    NioBufferDstInfo(
                        buffer: stagingBuffer_,
                        offset: 0,
                        rowLength: rowStride
                    )
                );
            transferPass.endEncoding();

            stagingQueue_.commit(cmdbuffer);
            cmdbuffer.await();
            cmdbuffer.release();

            result = nu_malloc(texture.size)[0..texture.size];
            result[0..$] = stagingBuffer_.map()[0..result.length];
        }

        return result;
    }
    
    /**
        Uploads data to the buffer using a device-internal
        transfer queue.

        Params:
            buffer =    Target buffer
            offset =    Offset into buffer to write to
            data =      The data to write.
    */
    final void uploadDataToBuffer(NioBuffer buffer, size_t offset, void[] data) {
        this.updateStagingBuffer(buffer.size);

        stagingBuffer_.upload(data, 0);
        if (auto cmdbuffer = stagingQueue_.fetch()) {
            auto transferPass = cmdbuffer.beginTransferPass();
                transferPass.insertBarrier(NioPipelineStage.transfer, NioPipelineStage.all);
                transferPass.copy(
                    NioBufferSrcInfo(
                        buffer: stagingBuffer_, 
                        offset: 0,
                        length: cast(uint)data.length
                    ), 
                    NioBufferDstInfo(
                        buffer: buffer,
                        offset: offset,
                    )
                );
            transferPass.endEncoding();

            stagingQueue_.commit(cmdbuffer);
            cmdbuffer.await();
            cmdbuffer.release();
        }
    }
    
    /**
        Uploads data to the texture using a device-internal
        transfer queue.

        Params:
            buffer =    Source buffer
            offset =    Offset into the buffer to download.
            length =    Length of the data to download, in bytes.
    
        Returns:
            A nogc slice of the data from the buffer,
            or $(D null) on failure.
    */
    final void[] downloadDataFromBuffer(NioBuffer buffer, size_t offset, size_t length) {
        void[] result;
        this.updateStagingBuffer(buffer.size);

        if (auto cmdbuffer = stagingQueue_.fetch()) {
            auto transferPass = cmdbuffer.beginTransferPass();
                transferPass.insertBarrier(NioPipelineStage.transfer, NioPipelineStage.all);
                transferPass.copy(
                    NioBufferSrcInfo(
                        buffer: buffer,
                        offset: offset,
                        length: length
                    ),
                    NioBufferDstInfo(
                        buffer: stagingBuffer_,
                        offset: 0,
                    )
                );
            transferPass.endEncoding();

            stagingQueue_.commit(cmdbuffer);
            cmdbuffer.await();
            cmdbuffer.release();

            result = nu_malloc(buffer.size)[0..buffer.size];
            result[0..$] = stagingBuffer_.map()[0..result.length];
        }

        return result;
    }

    /// Stringification override
    override string toString() @nogc => name; // @suppress(dscanner.suspicious.object_const)
}

/**
    Implements the basic infrastructure for NioDeviceObject.
*/
mixin template DeviceObjectImpl() {
private:
@nogc:
    import nulib.string : nstring;

    NvkDevice device_;
    nstring label_;

protected:

    /**
        Sets the debug name for an object.
    */
    final void setDebugName(VkObjectType objectType, void* handle, string tag) {
        device_.driver.setDebugName(device_.handle, objectType, handle, tag);
    }

public:

    // Ref-counted implementation.
    mixin RefCountedImpl!();

    /**
        The device that created this object.
    */
    override @property NvkDevice device() => device_;

    /**
        Label of the object when debugging.
    */
    override @property string label() => label_[];
    override @property void label(string value) {
        label_ = value;
        this.onLabelSet(value);
    }
}

/**
    Converts a $(D VkPhysicalDeviceType) bitmask to its $(D NioDeviceType) equivalent.

    Params:
        type = The $(D VkPhysicalDeviceType)
    
    Returns:
        The $(D NioDeviceType) equivalent.
*/
pragma(inline, true)
NioDeviceType toNioDeviceType(VkPhysicalDeviceType type) @nogc {
    switch(type) {
        default:                                        return NioDeviceType.unknown;
        case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU:    return NioDeviceType.iGPU;
        case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU:      return NioDeviceType.dGPU;
        case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU:       return NioDeviceType.vGPU;
        case VK_PHYSICAL_DEVICE_TYPE_CPU:               return NioDeviceType.cpu;
    }
}




//---------------------------------------------------------------------------//
//                             Queue Information
//---------------------------------------------------------------------------//


/**
    Information about a queue.
*/
struct NvkQueueInfo {
@nogc:
    ptrdiff_t queueFamilyIndex = -1;
    VkQueueFlags flags;
}

/**
    A table describing the best suited queues for various operations
    for a physical device.
*/
struct NvkQueueTable {
@nogc:

    /**
        The optimal queue for graphics.
    */
    NvkQueueInfo graphicsQueueFamily;

    /**
        The optimal queue for video encoding.
    */
    NvkQueueInfo videoEncodeQueueFamily;

    /**
        The optimal queue for video decoding.
    */
    NvkQueueInfo videoDecodeQueueFamily;

    /**
        Queries the queue types from a VkPhysicalDevice.
    */
    static NvkQueueTable query(VkPhysicalDevice device) {
        NvkQueueTable result;
        VkQueueFamilyProperties[] props = device.getQueueProperties();
        uint maxQueueFlagCount = 0;

        foreach(i, VkQueueFamilyProperties prop; props) {
            uint flagCount = 0;

            if ((prop.queueFlags & VK_QUEUE_GRAPHICS_BIT) && (prop.queueFlags & VK_QUEUE_TRANSFER_BIT)) {
                foreach(j; 0..32)
                    flagCount += ((prop.queueFlags >> j) & 0x01);

                if (flagCount > maxQueueFlagCount) {
                    result.graphicsQueueFamily = NvkQueueInfo(
                        queueFamilyIndex: i, 
                        flags: prop.queueFlags
                    );
                    maxQueueFlagCount = flagCount;
                }
            }

            if (prop.queueFlags & VK_QUEUE_VIDEO_ENCODE_BIT_KHR) {
                result.videoEncodeQueueFamily = NvkQueueInfo(
                    queueFamilyIndex: i, 
                    flags: prop.queueFlags
                );
            }

            if (prop.queueFlags & VK_QUEUE_VIDEO_DECODE_BIT_KHR) {
                result.videoDecodeQueueFamily = NvkQueueInfo(
                    queueFamilyIndex: i, 
                    flags: prop.queueFlags
                );
            }
        }

        nu_freea(props);
        return result;
    }
}




//---------------------------------------------------------------------------//
//                            Device Information
//---------------------------------------------------------------------------//

/**
    Wrapper over the information pertaining to a VkPhysicalDevice.
*/
struct NvkPhysicalDeviceInfo {
private:
@nogc:

    void queryFeatures() {
        features.presentation = extensions.hasAny(VK_KHR_SWAPCHAIN_EXTENSION_NAME);
        features.meshShaders = extensions.hasAny(VK_EXT_MESH_SHADER_EXTENSION_NAME);
        features.externalMemory = extensions.hasAny(
            VK_KHR_EXTERNAL_MEMORY_EXTENSION_NAME,
            "VK_KHR_external_memory_win32",
            "VK_KHR_external_memory_fd",
            "VK_EXT_external_memory_dma_buf"
        );
        features.framebufferFetch = extensions.hasAny( 
            VK_EXT_ATTACHMENT_FEEDBACK_LOOP_LAYOUT_EXTENSION_NAME
        );

        auto vkf = this.getDeviceFeatures!();
        features.dualSourceBlend = cast(bool)vkf.features.dualSrcBlend;
        features.geometryShaders = cast(bool)vkf.features.geometryShader;
        features.tesselationShaders = cast(bool)vkf.features.tessellationShader;
        features.anisotropicFiltering = cast(bool)vkf.features.samplerAnisotropy;
        features.alphaToCoverage = cast(bool)vkf.features.alphaToOne;
        supportsSwapchainFence = extensions.hasAny(
            VK_KHR_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME,
            VK_EXT_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME
        );

        if (queues.videoEncodeQueueFamily.queueFamilyIndex >= 0)
            features.videoEncode = true;

        if (queues.videoDecodeQueueFamily.queueFamilyIndex >= 0)
            features.videoDecode = true;
    }

    void queryProperties() {
        this.properties = this.getDeviceProperties!().properties;
        this.deviceName = nstring(properties.deviceName.ptr).take();
        this.deviceType = properties.deviceType.toNioDeviceType();
    }

public:

    /**
        The highest version of the Vulkan API the device supports.
    */
    @property int apiVersion() => properties.apiVersion;

    /**
        The associated physical device.
    */
    VkPhysicalDevice device;

    /**
        Vulkan device properties.
    */
    VkPhysicalDeviceProperties properties;

    /**
        The list of supported extensions for the device.
    */
    NvkExtensionList extensions;

    /**
        Queue table.
    */
    NvkQueueTable queues;

    /**
        Memory properties of the device.
    */
    VkPhysicalDeviceMemoryProperties memoryProperties;

    /**
        Name of the physical device.
    */
    nstring deviceName;

    /**
        Type of the physical device.
    */
    NioDeviceType deviceType;

    /**
        Features supported by the device.
    */
    NioDeviceFeatures features;

    /**
        Type of the device.
    */
    NioDeviceType type;

    /**
        The limits of what the device.
    */
    NioDeviceLimits limits;

    /**
        Whether the device supports swapchain fences.
    */
    bool supportsSwapchainFence;

    /**
        Constructs a new NvkPhysicalDeviceInfo wrapping a vulkan physical
        device.
    */
    this(VkPhysicalDevice device) {
        this.device = device;
        this.extensions = NvkExtensionList.fromDeviceExtensions(device);
    
        // Device Info
        this.queues = NvkQueueTable.query(device);
        this.queryFeatures();
        this.queryProperties();
    }

    /**
        Enumerates all of the physical vulkan devices visible to the given
        driver.

        Params:
            driver = The driver.

        Returns:
            A list of $(D NvkPhysicalDeviceInfo) for each physical
            device found.
    */
    static NvkPhysicalDeviceInfo[] enumerate(NvkDriver driver) {
        auto devices = getPhysicalDevices(driver);
        vector!NvkPhysicalDeviceInfo result;

        foreach(device; devices) {
            result ~= NvkPhysicalDeviceInfo(device);
        }
        nu_cleara(devices);
        return result.take();
    }

    /**
        Frees internally stored data of the physical device info.
    */
    void free() {
        deviceName.clear();
        extensions.free();
    }




    //-----------------------------------------------------------------------//
    //                                 Helpers
    //-----------------------------------------------------------------------//

    /**
        Creates an array of $(D VkDeviceQueueCreateInfo) for the queues
        that this device supports.
    */
    VkDeviceQueueCreateInfo[] createQueueCreateInfos() {
        __gshared float[32] __tmp_queue_priorities;
        __tmp_queue_priorities[] = 1.0f;

        vector!VkDeviceQueueCreateInfo result;
        if (queues.graphicsQueueFamily.queueFamilyIndex >= 0) {
            result ~= VkDeviceQueueCreateInfo(
                queueFamilyIndex: cast(uint)queues.graphicsQueueFamily.queueFamilyIndex,
                queueCount: 1,
                pQueuePriorities: __tmp_queue_priorities.ptr
            );
        }

        // Video encode queues.
        if (queues.videoEncodeQueueFamily.queueFamilyIndex >= 0) {
            result ~= VkDeviceQueueCreateInfo(
                queueFamilyIndex: cast(uint)queues.videoEncodeQueueFamily.queueFamilyIndex,
                queueCount: 1,
                pQueuePriorities: __tmp_queue_priorities.ptr
            );
        }

        // Video decode queues.
        if (queues.videoDecodeQueueFamily.queueFamilyIndex >= 0) {
            result ~= VkDeviceQueueCreateInfo(
                queueFamilyIndex: cast(uint)queues.videoDecodeQueueFamily.queueFamilyIndex,
                queueCount: 1,
                pQueuePriorities: __tmp_queue_priorities.ptr
            );
        }
        return result.take();
    }



    //-----------------------------------------------------------------------//
    //                           Vulkan Enumeration
    //-----------------------------------------------------------------------//

    /**
        Gets features for the following feature structs.

        Params:
            FT = The feature structs.
    */
    auto getDeviceFeatures(FT...)() {
        ChainStructT!("VkPhysicalDevice", VkPhysicalDeviceFeatures2, FT) result;
        result.clear();

        vkGetPhysicalDeviceFeatures2(device, cast(VkPhysicalDeviceFeatures2*)&result);
        return result;
    }

    /**
        Gets features for the following feature structs.

        Params:
            FT = The feature structs.
    */
    auto getDeviceProperties(FT...)() {
        ChainStructT!("VkPhysicalDevice", VkPhysicalDeviceProperties2, FT) result;
        result.clear();

        vkGetPhysicalDeviceProperties2(device, cast(VkPhysicalDeviceProperties2*)&result);
        return result;
    }
}

/// Gets all physical devices.
private VkPhysicalDevice[] getPhysicalDevices(NvkDriver driver) @nogc nothrow {
    uint deviceCount;
    vkEnumeratePhysicalDevices(driver.handle, &deviceCount, null);

    VkPhysicalDevice[] devices = nu_malloca!VkPhysicalDevice(deviceCount);
    vkEnumeratePhysicalDevices(driver.handle, &deviceCount, devices.ptr);
    return devices;
}

/// Gets all of the queues for a device.
private VkQueueFamilyProperties[] getQueueProperties(VkPhysicalDevice device) @nogc nothrow {
    uint propCount;
    vkGetPhysicalDeviceQueueFamilyProperties(device, &propCount, null);

    VkQueueFamilyProperties[] props = nu_malloca!VkQueueFamilyProperties(propCount);
    vkGetPhysicalDeviceQueueFamilyProperties(device, &propCount, props.ptr);
    return props;
}




//---------------------------------------------------------------------------//
//                              Vulkan Extensions
//---------------------------------------------------------------------------//

/**
    A list of extensions
*/
struct NvkExtensionList {
public:
@nogc:

    /**
        The extensions stored in the list.
    */
    string[] extensions;

    /**
        Gets a list of instance extensions.
    */
    static NvkExtensionList fromDeviceExtensions(VkPhysicalDevice device) {
        NvkExtensionList list;

        uint pCount;
        vkEnumerateDeviceExtensionProperties(device, null, &pCount, null);

        auto props = nu_malloca!VkExtensionProperties(pCount);
        vkEnumerateDeviceExtensionProperties(device, null, &pCount, props.ptr);
        
        list.extensions = nu_malloca!string(pCount);
        foreach(i, prop; props) {
            if (prop.extensionName[$-1] != '\0')
                list.extensions[i] = cast(string)prop.extensionName[0..$].nu_dup();
            else 
                list.extensions[i] = cast(string)prop.extensionName.ptr.fromStringz().nu_dup();
        }
        return list;
    }

    /**
        Gets whether the extension list has the given key.

        Params:
            key = the key to check.

        Returns:
            $(D true) if the key was found,
            $(D false) otherwise.
    */
    bool has(string key) nothrow {
        foreach(item; extensions) {
            if (item == key)
                return true;
        }
        return false;
    }

    /**
        Gets whether the extension list has any of the given keys.

        Params:
            args = The keys.

        Returns:
            $(D true) if a key was found,
            $(D false) otherwise.
    */
    bool hasAny(Args...)(Args args) nothrow {
        static foreach(ext; args) {
            if (has(ext))
                return true;
        }
        return false;
    }

    /**
        Adds any of the given extensions to the given destination list if
        the extension is present in this list.

        Params:
            dest = The destination storage.
            args = The extensions to query.

        Returns:
            $(D true) if any extensions were added,
            $(D false) otherwise.
    */
    bool addIfHas(T, Args...)(ref T dest, Args args) nothrow {
        bool result;
        static foreach(ext; args) {
            if (this.has(ext)) {
                dest ~= nstring(ext).take().ptr;
                result = true;
            }
        }
        return result;
    }

    /**
        Adds the first extension that is found in this list to
        the given destination list.

        Params:
            dest = The destination storage.
            args = The extensions to query.

        Returns:
            $(D true) if any extensions were added,
            $(D false) otherwise.
    */
    bool addIfHasEither(T, Args...)(ref T dest, Args args) nothrow {
        static foreach(ext; args) {
            if (this.has(ext)) {
                dest ~= nstring(ext).take().ptr;
                return true;
            }
        }
        return false;
    }

    /**
        Frees the contents of the list.
    */
    void free() nothrow {
        foreach(i; 0..extensions.length)
            nu_cleara(extensions[i]);
        nu_cleara(extensions);
    }
}