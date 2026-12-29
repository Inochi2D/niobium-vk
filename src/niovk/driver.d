/**
    Niobium Driver Interface
    
    Copyright:
        Copyright © 2025, Kitsunebi Games
        Copyright © 2025, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.driver;
import niovk.common;
import niobium.driver;
import niobium.device;
import niobium.compiler;
import nulib;
import numem;

import vulkan.loader;
import vulkan.core;
import vulkan.ext.debug_utils;

import vulkan.khr.surface;
import vulkan.khr.swapchain;

/**
    Vulkan Niobium Driver.
*/
class NvkDriver : NioDriver {
private:
@nogc:
    VkApplicationInfo appInfo_;
    VkInstance handle_;




    //-----------------------------------------------------------------------//
    //                              Device Factories
    //-----------------------------------------------------------------------//
    vector!NvkDeviceFactory factories;
    void initDeviceFactories() {
        foreach(factoryInit; NvkDeviceFactory.factoryInitializers)
            factories ~= factoryInit(this);
    }




    //-----------------------------------------------------------------------//
    //                             Device Enumeration
    //-----------------------------------------------------------------------//
    vector!NvkDevice devices_;
    void findDevices() {
        NvkPhysicalDeviceInfo[] deviceInfo = NvkPhysicalDeviceInfo.enumerate(this);
        outer: foreach(ref info; deviceInfo) {
            foreach(factory; factories) {
                if (auto device = factory.tryCreate(info)) {
                    devices_ ~= device;
                    continue outer;
                }
            }
        }
    }

public:

    final @property uint apiVersion() => appInfo_.apiVersion;

    /**
        Vulkan instance for the driver.
    */
    final @property VkInstance handle() nothrow pure => handle_;

    /**
        Debug utils for the driver.
    */
    final @property VK_EXT_debug_utils debugUtils() => debugUtils_;

    /**
        Name of the driver.
    */
    override @property string name() nothrow pure => "Vulkan";

    /**
        Gets the devices associated with the given driver.
    */
    override NioDevice[] getDevices() nothrow pure => cast(NioDevice[])devices_[];

    /**
        Gets shader compilers associated with the given driver.
    */
    override NioCompilerFactory[] getCompilers() nothrow pure => null;

    /**
        Constructs a new driver.

        Params:
            handle = Vulkan instance handle
            appInfo = Application info.
    */
    this(VkInstance handle, VkApplicationInfo appInfo) {
        handle.loadProcs(debugUtils_);
        handle.loadProcs(surfaceProcs_);
        handle.loadProcs(swapchainProcs_);
        this.handle_ = handle;
        this.appInfo_ = appInfo;
        this.initDeviceFactories();
        this.findDevices();
    }




    //-----------------------------------------------------------------------//
    //                               Debugging
    //-----------------------------------------------------------------------//
private:
    VK_EXT_debug_utils debugUtils_;

public:

    /**
        Sets the debug name for an object.
    */
    void setDebugName(VkDevice device, VkObjectType objectType, void* handle, string tag) @nogc {
        if (debugUtils_.vkSetDebugUtilsObjectNameEXT) {
            auto createInfo = VkDebugUtilsObjectNameInfoEXT(
                objectType: objectType,
                objectHandle: cast(ulong)handle,
                pObjectName: nstring(tag).take.ptr
            );
        
            debugUtils_.vkSetDebugUtilsObjectNameEXT(device, &createInfo);
            nu_free(cast(void*)createInfo.pObjectName);
        }
    }

    /**
        Pushes a debug group to a command buffer.
    */
    void pushDebugGroup(VkCommandBuffer buffer, string label, float[4] color) @nogc {
        if (debugUtils_.vkCmdBeginDebugUtilsLabelEXT) {
            auto createInfo = VkDebugUtilsLabelEXT(
                pLabelName: nstring(label).take.ptr,
                color: color
            );
        
            debugUtils_.vkCmdBeginDebugUtilsLabelEXT(buffer, &createInfo);
            nu_free(cast(void*)createInfo.pLabelName);
        }
    }

    /**
        Pops a debug group from a command buffer.
    */
    void popDebugGroup(VkCommandBuffer buffer) @nogc {
        if (debugUtils_.vkCmdEndDebugUtilsLabelEXT) {
            debugUtils_.vkCmdEndDebugUtilsLabelEXT(buffer);
        }
    }




    //-----------------------------------------------------------------------//
    //                            Surfaces & Swapchains
    //-----------------------------------------------------------------------//
private:
    VK_KHR_surface surfaceProcs_;
    VK_KHR_swapchain swapchainProcs_;

public:

    /**
        Gets the vulkan surface procedures.
    */
    VK_KHR_surface getSurfaceProcs() => surfaceProcs_;

    /**
        Gets the vulkan swapchain procedures.
    */
    VK_KHR_swapchain getSwapchainProcs() => swapchainProcs_;
}




//---------------------------------------------------------------------------//
//                              Driver Entrypoint
//---------------------------------------------------------------------------//
extern(C) export void __nio_driver_entrypoint(ref NioDriver driver) @nogc {
    auto extensions = getInstanceExtensions();

    VkInstance vkInstance;
    VkApplicationInfo appInfo;
    VkInstanceCreateInfo createInfo = {
        pApplicationInfo: &appInfo,
        enabledExtensionCount: cast(uint)extensions.length,
        ppEnabledExtensionNames: extensions.ptr,
    };
    
    // Try every vulkan version from 1.3 to 1.1
    static foreach(API_VERSION; [VK_API_VERSION_1_3, VK_API_VERSION_1_2, VK_API_VERSION_1_1]) {
        
        appInfo.apiVersion = API_VERSION;
        if (vkCreateInstance(&createInfo, null, vkInstance) == VK_SUCCESS) {
            driver = nogc_trynew!NvkDriver(vkInstance, appInfo);
            if (driver) {
                nu_freea(extensions);
                return;
            }
        }
    }

    // We failed to find any compatible vulkan version.
    driver = null;
    nu_freea(extensions);
}

/// Gets instance extensions.
private const(char)*[] getInstanceExtensions() @nogc nothrow {
    uint pCount;
    vkEnumerateInstanceExtensionProperties(null, &pCount, null);

    VkExtensionProperties[] props = nu_malloca!VkExtensionProperties(pCount);
    const(char)*[] names = nu_malloca!(const(char)*)(pCount);
    vkEnumerateInstanceExtensionProperties(null, &pCount, props.ptr);
    foreach(i, prop; props) {
        if (prop.extensionName[$-1] != '\0')
            names[i] = nstring(prop.extensionName[0..$]).take().ptr;
        else
            names[i] = nstring(prop.extensionName.ptr).take().ptr;
    }
    nu_freea(props);
    return names;
}