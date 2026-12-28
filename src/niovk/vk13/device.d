/**
    Vulkan 1.3 - Device
    
    Copyright:
        Copyright © 2026, Kitsunebi Games
        Copyright © 2026, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.vk13.device;
import niovk.common.device;
import niovk.driver;
import niobium;
import nulib;
import numem;
import vulkan;

// Required extensions
import vulkan.ext.attachment_feedback_loop_layout;
import vulkan.ext.extended_dynamic_state;
import vulkan.ext.extended_dynamic_state2;
import vulkan.ext.extended_dynamic_state3;
import vulkan.ext.mesh_shader;
import vulkan.ext.swapchain_maintenance1;
import vulkan.khr.swapchain_maintenance1;
import vulkan.khr.external_memory;

/**
    Factory which creates Vulkan 1.3 capable devices.
*/
class NvkDeviceFactory13 : NvkDeviceFactory {
public:
@nogc:

    /**
        Constructs a new factory.
    */
    this(NvkDriver driver) {
        super(driver);
    }

    /**
        Attempts to create a new device from the given information.

        Params:
            info = The information about the device.

        Returns:
            A new $(D NvkDevice) on success,
            $(D null) on failure.
    */
    override NvkDevice tryCreate(ref NvkPhysicalDeviceInfo info) {

        // Vulkan 1.3 is required.
        if (info.apiVersion < VK_API_VERSION_1_3)
            return null;

        // Get device features.
        auto features = info.getDeviceFeatures!(
            VkPhysicalDeviceVulkan11Features,
            VkPhysicalDeviceVulkan12Features,
            VkPhysicalDeviceVulkan13Features
        );

        // Ensure absolutely required features are supported.
        VkBool32 required = 
            features.vulkan13Features.synchronization2 & 
            features.vulkan13Features.dynamicRendering & 
            features.vulkan13Features.maintenance4 &
            features.features.samplerAnisotropy & 
            features.features.depthClamp & 
            features.features.logicOp & 
            features.features.independentBlend &
            features.features.shaderClipDistance & 
            features.features.sampleRateShading &
            features.features.imageCubeArray & 
            features.features.drawIndirectFirstInstance;
        if (!required)
            return null;

        // Query availability of required Vulkan extensions for this
        // feature level.
        vector!(const(char)*) extensions;
        info.extensions.addIfHas(extensions, VK_KHR_SWAPCHAIN_EXTENSION_NAME);
        info.extensions.addIfHas(extensions, VK_EXT_MESH_SHADER_EXTENSION_NAME);
        info.extensions.addIfHas(extensions, 
            VK_KHR_EXTERNAL_MEMORY_EXTENSION_NAME,
            "VK_KHR_external_memory_win32",
            "VK_KHR_external_memory_fd",
            "VK_EXT_external_memory_dma_buf"
        );
        info.extensions.addIfHas(extensions, 
            VK_EXT_ATTACHMENT_FEEDBACK_LOOP_LAYOUT_EXTENSION_NAME
        );
        info.extensions.addIfHasEither(extensions,
            VK_KHR_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME,
            VK_EXT_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME
        );
        info.extensions.addIfHas(extensions,
            VK_EXT_EXTENDED_DYNAMIC_STATE_3_EXTENSION_NAME
        );

        // Get properties about the device.
        auto props = info.getDeviceProperties!(
            VkPhysicalDeviceExtendedDynamicState3PropertiesEXT,
            VkPhysicalDeviceVulkan11Properties,
            VkPhysicalDeviceVulkan12Properties,
            VkPhysicalDeviceVulkan13Properties
        );

        // Query the limits based on Vulkan 1.3
        NioDeviceLimits limits;
        limits.maxBufferSize = props.vulkan13Properties.maxBufferSize;
        foreach_reverse(i; 0..7) {
            if ((props.properties.limits.sampledImageColorSampleCounts >> i) & 0x01) {
                limits.maxSamples = 1 << i;
                break;
            }
        }

        foreach(i; 0..info.memoryProperties.memoryHeapCount) {
            auto prop = info.memoryProperties.memoryHeaps[i];
            if (prop.flags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) {
                limits.totalMemory += prop.size;
            }
        }

        // Attempt to create the device, otherwise fail.
        VkDevice device;
        auto queueCreateInfos = info.createQueueCreateInfos();
        auto createInfo = VkDeviceCreateInfo(
            pNext: &features,
            queueCreateInfoCount: cast(uint)queueCreateInfos.length,
            pQueueCreateInfos: queueCreateInfos.ptr,
            enabledExtensionCount: cast(uint)extensions.length,
            ppEnabledExtensionNames: extensions.ptr
        );

        auto r = vkCreateDevice(info.device, &createInfo, null, device);
        if (r != VK_SUCCESS || device is VK_NULL_HANDLE) {
            nu_cleara(queueCreateInfos);
            return null;
        }

        nu_cleara(queueCreateInfos);
        return nogc_trynew!NvkDevice13(driver, info, device);
    }
}
mixin RegisterDeviceFactory!NvkDeviceFactory13;

/**
    A Vulkan 1.3 based device.
*/
class NvkDevice13 : NvkDevice {
public:
@nogc:

    /**
        Constructs a new NvkDevice.

        Params:
            driver =        The driver that created the device.
            deviceInfo =    Information about the device.
            device =        The created Vulkan device, must NOT be null.
    */
    this(NvkDriver driver, ref NvkPhysicalDeviceInfo deviceInfo, VkDevice device) {
        super(driver, deviceInfo, device);
    }
    /**
        Creates a new command queue from the device submitting to
        the given logical device queue.

        Queues created this way may only be used by a single thread
        at a time.

        Params:
            desc = Descriptor used to create the queue.
        
        Returns:
            A $(D NioCommandQueue) or $(D null) on failure.
    */
    override NioCommandQueue createQueue(NioCommandQueueDescriptor desc) {
        return null; //return nogc_new!NvkCommandQueue(this, desc, graphicsQueue, cast(uint)queueTable.graphicsQueueFamily.queueFamilyIndex);
    }

    /**
        Creates a new fence.
        
        Returns:
            A new $(D NioFence) or $(D null) on failure.
    */
    override NioFence createFence() {
        return null; //return nogc_new!NioVkFence(this);
    }

    /**
        Creates a new semaphore.
        
        Returns:
            A new $(D NioFence) or $(D null) on failure.
    */
    override NioSemaphore createSemaphore() {
        return null; //return nogc_new!NioVkSemaphore(this);
    }

    /**
        Creates a new heap.

        Params:
            desc = Descriptor for the heap.
        
        Returns:
            A new $(D NioHeap) or $(D null) on failure.
    */
    override NioHeap createHeap(NioHeapDescriptor desc) {
        return null; //return nogc_new!NioVkHeap(this, desc);
    }

    /**
        Creates a new render pipeline object.

        Params:
            desc = Descriptor for the pipeline.
        
        Returns:
            A new $(D NioRenderPipeline) on success,
            $(D null) otherwise.
    */
    override NioRenderPipeline createRenderPipeline(NioRenderPipelineDescriptor desc) {
        return null; //return nogc_new!NioVkRenderPipeline(this, desc);
    }

    /**
        Creates a new sampler.

        Params:
            desc = Descriptor for the sampler.
        
        Returns:
            A new $(D NioSampler) on success,
            $(D null) otherwise.
    */
    override NioSampler createSampler(NioSamplerDescriptor desc) {
        return null; //return nogc_new!NioVkSampler(this, desc);
    }

    /**
        Creates a new depth-stencil state object.

        Params:
            desc = Descriptor for the depth-stencil state object.
        
        Returns:
            A new $(D NioDepthStencilState) on success,
            $(D null) otherwise.
    */
    override NioDepthStencilState createDepthStencilState(NioDepthStencilStateDescriptor desc) {
        return null; //return nogc_new!NioVkDepthStencilState(this, desc);
    }
}