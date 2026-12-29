/**
    NioVK Vulkan Surface
    
    Copyright:
        Copyright © 2026, Kitsunebi Games
        Copyright © 2026, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.surface;
import niovk.common.formats;
import niovk.common.texture;
import niovk.common;
import niovk.driver;
import niobium.resource;
import niobium.surface;
import niobium.texture;
import niobium.device;
import niobium.types;
import niobium.queue;
import vulkan.core;
import numem;

import vulkan.khr.surface;
import vulkan.khr.swapchain;

// Darwin Version Identifier
version (OSX)
    version = Darwin;
else version (iOS)
    version = Darwin;
else version (TVOS)
    version = Darwin;
else version (WatchOS)
    version = Darwin;
else version (VisionOS)
    version = Darwin;




//---------------------------------------------------------------------------//
//                                  Surfaces
//---------------------------------------------------------------------------//

class NvkSurface : NioSurface {
private:
@nogc:
    // Settings
    bool needsRebuild = true;
    uint framesInFlight_;
    bool transparent_;
    NioPresentMode presentMode_;
    NioPixelFormat format_;
    NioExtent2D size_;
    VkCompositeAlphaFlagsKHR supportedAlphaMode_ = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    VkSwapchainCreateInfoKHR swapCreateInfo;
    VkSurfaceCapabilitiesKHR surfaceCaps;

    // Handles
    NvkDevice device_;
    VkSurfaceKHR handle_;
    VkSwapchainKHR swapchain_;
    VkSurfaceFormatKHR[] supportedFormats_;

    // Procedure lists.
    VK_KHR_swapchain swapFuncs;
    VK_KHR_surface   surfFuncs;

    // Drawables
    uint imageCount_;
    uint currentImageIdx_;
    NvkDrawable[] drawables_;

    // Sync
    uint currentFrame_;
    VkSemaphore[] semaphores_;

    void rebuild() {
        bool isReady_ = 
            needsRebuild &
            (device_ !is null) & 
            (format_ != NioPixelFormat.unknown) &
            (size_.width * size.height != 0) &
            (framesInFlight_ != 0);
        
        if (!isReady_)
            return;

        // Get surface capabilities.
        surfFuncs.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(
            device_.physicalDevice, 
            handle_, 
            &surfaceCaps
        );
        if (surfaceCaps.currentExtent.width != 0xFFFFFFFF) {
            import nulib.math : clamp;

            this.size_.width =  clamp(size_.width, surfaceCaps.minImageExtent.width, surfaceCaps.maxImageExtent.width);
            this.size_.height = clamp(size_.height, surfaceCaps.minImageExtent.height, surfaceCaps.maxImageExtent.height);
            this.swapCreateInfo.imageExtent = VkExtent2D(
                size_.width,
                size_.height,
            );
        }

        // Clear old images, if needed.
        if (swapCreateInfo.oldSwapchain) {
            swapFuncs.vkDestroySwapchainKHR(device_.handle, swapCreateInfo.oldSwapchain, null);
        }

        swapCreateInfo.oldSwapchain = swapchain_;
        auto result = swapFuncs.vkCreateSwapchainKHR(device_.handle, &swapCreateInfo, null, swapchain_);
        if (result == VK_SUCCESS) {

            // Recreate drawables.
            this.createDrawables(this.getSwapchainImages());
            this.currentImageIdx_ = 0;
            this.needsRebuild = false;
            return;
        }
    }

    /// Gets swapchain images.
    VkImage[] getSwapchainImages() {
        uint pCount;
        swapFuncs.vkGetSwapchainImagesKHR(device_.handle, swapchain_, &pCount, null);
        VkImage[] images = nu_malloca!VkImage(pCount);

        swapFuncs.vkGetSwapchainImagesKHR(device_.handle, swapchain_, &pCount, images.ptr);
        return images;
    }

    /// (Re-)creates the drawables.
    void createDrawables(VkImage[] images) {
        if (drawables_.length > 0)
            this.destroyDrawables();

        // Resize arrays.
        this.imageCount_ = cast(uint)images.length;
        this.drawables_ = nu_malloca!NvkDrawable(images.length);
        this.semaphores_ = semaphores_.nu_resize(imageCount_);

        auto semaCreateInfo = VkSemaphoreCreateInfo();
        foreach(ref semaphore; semaphores_)
            vkCreateSemaphore(device_.handle, &semaCreateInfo, null, semaphore);

        // Create new drawables.
        foreach(i; 0..images.length) {
            this.drawables_[i] = nogc_new!NvkDrawable(this, images[i], cast(uint)i);
        }
        nu_freea(images);
    }

    /// Destroys the drawables.
    void destroyDrawables() {
        foreach(semaphore; semaphores_)
            vkDestroySemaphore(device_.handle, semaphore, null);

        // Delete old objects.
        nu_freea(drawables_);
    }

    void setup() {
        this.swapCreateInfo = VkSwapchainCreateInfoKHR(
            surface: handle_,
            clipped: false,
            imageArrayLayers: 1,
            imageUsage: VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
            imageSharingMode: VK_SHARING_MODE_EXCLUSIVE,
            compositeAlpha: VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
            preTransform: VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR,
        );
    }

    ptrdiff_t findFormat(VkFormat fmt) {
        foreach(i, format; supportedFormats_) {
            if (format.format == fmt)
                return i;
        }
        return -1;
    }

    void updateDeviceSurfaceInfo() {
        this.needsRebuild = true;

        // Rebuild formats list.
        uint fmtCount;
        surfFuncs.vkGetPhysicalDeviceSurfaceFormatsKHR(device_.physicalDevice, handle_, &fmtCount, null);

        supportedFormats_ = supportedFormats_.nu_resize(fmtCount);
        surfFuncs.vkGetPhysicalDeviceSurfaceFormatsKHR(device_.physicalDevice, handle_, &fmtCount, supportedFormats_.ptr);

        // Get surface capabilities.
        surfFuncs.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(
            device_.physicalDevice, 
            handle_, 
            &surfaceCaps
        );

        // Update supported alpha mode.
        this.supportedAlphaMode_ = 
            (surfaceCaps.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR) ? VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR :
            (surfaceCaps.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR) ? VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR :
            VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        
        // Disable transparency if we can only do opaque composition.
        if (supportedAlphaMode_ == VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR && transparent_)
            transparent_ = false;
    }

public:
    mixin RefCountedImpl!();

    /**
        Vulkan surface handle
    */
    final @property VkSurfaceKHR handle() => handle_;

    /**
        The device the surface is attached to.
    */
    override @property NvkDevice device() => device_;

    /**
        Size of the surface.
    */
    override @property NioExtent2D size() => size_;
    override @property void size(NioExtent2D value) {
        swapCreateInfo.imageExtent.width = value.width;
        swapCreateInfo.imageExtent.height = value.height;
        this.size_ = value;
        this.needsRebuild = true;
    }

    /**
        Format of the surface.
    */
    override @property NioPixelFormat format() => format_;
    override @property void format(NioPixelFormat value) {
        auto vkformat = value.toVkFormat();
        auto fmtidx = this.findFormat(vkformat);
        if (fmtidx >= 0) {
            swapCreateInfo.imageFormat = vkformat;
            swapCreateInfo.imageColorSpace = supportedFormats_[fmtidx].colorSpace;
            
            this.format_ = value;
            this.needsRebuild = true;
        }
    }

    /**
        Whether to enable transparent composition for the surface.
    */
    override @property bool transparent() => transparent_;
    override @property void transparent(bool value) {
        if (supportedAlphaMode_ != VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR) {
            swapCreateInfo.compositeAlpha = cast(VkCompositeAlphaFlagsKHR)(value ? supportedAlphaMode_ : VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR);
            this.transparent_ = value;
            this.needsRebuild = true;
        }
    }

    /**
        The amount of frames that can be in-flight.
    */
    override @property uint framesInFlight() => framesInFlight_;
    override @property void framesInFlight(uint value) {
        import nulib.math : max;

        this.framesInFlight_ = max(surfaceCaps.minImageCount, value);
        swapCreateInfo.minImageCount = framesInFlight_;
        this.needsRebuild = true;
    }

    /**
        Presentation mode for the surface
    */
    override @property NioPresentMode presentMode() => presentMode_;
    override @property void presentMode(NioPresentMode value) {
        this.presentMode_ = value;
        swapCreateInfo.presentMode = value.toVkPresentMode();
        this.needsRebuild = true;
    }

    /**
        Whether the surface is ready for use.
    */
    override @property bool isReady() => !needsRebuild && swapchain_ !is null;
    
    /// Destructor
    ~this() {
        this.destroyDrawables();

        if (supportedFormats_)
            nu_freea(supportedFormats_);
        
        if (swapCreateInfo.oldSwapchain)
            swapFuncs.vkDestroySwapchainKHR(device_.handle, swapCreateInfo.oldSwapchain, null);

        if (swapchain_)
            swapFuncs.vkDestroySwapchainKHR(device_.handle, swapchain_, null);
        
        if (handle_)
            surfFuncs.vkDestroySurfaceKHR(device.driver.handle, handle_, null);
    }

    /**
        Constructs a new surface.
    */
    this(NvkDevice device, VkSurfaceKHR surface) {
        this.device_ = device;
        this.handle_ = surface;
        this.swapFuncs = device.driver.getSwapchainProcs();
        this.surfFuncs = device.driver.getSurfaceProcs();
        this.setup();
        this.updateDeviceSurfaceInfo();
    }

    /**
        Attempts to create a new surface with the given descriptor.

        Params:
            device =    The device which owns this surface.
            desc =      The descriptor used to create the surface.
    */
    static NvkSurface tryCreateSurface(NvkDevice device, NioSurfaceDescriptor desc) {
        auto handle = .tryCreateSurfaceKHR(device.driver, desc);
        if (handle)
            return nogc_trynew!NvkSurface(device, handle);

        return null;
    }
    
    /**
        Gets whether the surface supports the given pixel
        format.

        Params:
            format = The pixel format to query.
        
        Returns:
            $(D true) if the surface supports the given format,
            $(D false) otherwise.
    */
    override bool supports(NioPixelFormat format) {
        return this.findFormat(format.toVkFormat()) != -1;
    }

    /**
        Acquires the next drawable from the surface.

        Returns:
            $(D NioDrawable) representing the next available
            drawable surface, or $(D null).
    */
    override NioDrawable next() {
        if (needsRebuild)
            this.rebuild();
        
        if (!isReady)
            return null;

        auto result = swapFuncs.vkAcquireNextImageKHR(device_.handle, swapchain_, 1000, semaphores_[currentFrame_], null, &currentImageIdx_);
        switch(result) {

            case VK_SUBOPTIMAL_KHR:
                this.needsRebuild = true;
                goto case;

            case VK_SUCCESS:
                auto drawable = drawables_[currentImageIdx_];
                drawable.semaphore = semaphores_[currentFrame_];
                drawable.reset();

                currentFrame_ = (currentFrame_ + 1) % semaphores_.length;
                return drawable;

            case VK_ERROR_OUT_OF_DATE_KHR:
                this.needsRebuild = true;
                return this.next();

            default:
                return null;
        }
    }
}

/**
    Attempts to create a VkSurfaceKHR from a descriptor.
*/
VkSurfaceKHR tryCreateSurfaceKHR(NvkDriver driver, NioSurfaceDescriptor desc) @nogc {
    import vulkan.loader;
    VkSurfaceKHR result;

    version(Windows) {
        import vulkan.khr.win32_surface;

        // Unsupported surface type.
        if (desc.type != NIO_SURFACE_WIN32)
            return null;

        VK_KHR_win32_surface sfn;
        driver.handle.loadProcs(sfn);
        if (sfn.VkWin32SurfaceCreateInfoKHR is null)
            return null;

        auto createInfo = VkWin32SurfaceCreateInfoKHR(
            hinstance: desc.data1,
            hwnd: desc.data2
        );
        if (sfn.VkWin32SurfaceCreateInfoKHR(driver.handle, &createInfo, null, result) != VK_SUCCESS)
            return null;

        return result;
    } else version(OSX) {
        import vulkan.ext.metal_surface;

        // Unsupported surface type.
        if (desc.type != NIO_SURFACE_COCOA)
            return null;

        VK_EXT_metal_surface sfn;
        driver.handle.loadProcs(sfn);
        if (sfn.vkCreateMetalSurfaceEXT is null)
            return null;

        auto createInfo = VkMetalSurfaceCreateInfoEXT(
            pLayer: cast(const(CAMetalLayer)*)desc.data1,
        );
        if (sfn.vkCreateMetalSurfaceEXT(driver.handle, &createInfo, null, result) != VK_SUCCESS)
            return null;

        return result;

    } else version(Darwin) {
        import vulkan.platforms.metal;
        import vulkan.ext.metal_surface;

        // Unsupported surface type.
        if (desc.type != NIO_SURFACE_UIKIT)
            return null;

        VK_EXT_metal_surface sfn;
        driver.handle.loadProcs(sfn);
        if (sfn.vkCreateMetalSurfaceEXT is null)
            return null;

        auto createInfo = VkMetalSurfaceCreateInfoEXT(
            pLayer: cast(const(CAMetalLayer)*)desc.data1,
        );
        if (sfn.vkCreateMetalSurfaceEXT(driver.handle, &createInfo, null, result) != VK_SUCCESS)
            return null;

        return result;

    } else version(Posix) {
        switch(desc.type) {
        default:
            return null;

        case NIO_SURFACE_WAYLAND:
            import vulkan.platforms.wayland;
            import vulkan.khr.wayland_surface;

            VK_KHR_wayland_surface sfn;
            driver.handle.loadProcs(sfn);
            if (sfn.vkCreateWaylandSurfaceKHR is null)
                return null;

            auto createInfo = VkWaylandSurfaceCreateInfoKHR(
                display: cast(wl_display*)desc.data1,
                surface: cast(wl_surface*)desc.data2,
            );
            if (sfn.vkCreateWaylandSurfaceKHR(driver.handle, &createInfo, null, result) != VK_SUCCESS)
                return null;

            return result;

        case NIO_SURFACE_X11:
            import vulkan.platforms.xlib;
            import vulkan.khr.xlib_surface;

            VK_KHR_xlib_surface sfn;
            driver.handle.loadProcs(sfn);
            if (sfn.vkCreateXlibSurfaceKHR is null)
                return null;

            auto createInfo = VkXlibSurfaceCreateInfoKHR(
                dpy: cast(Display*)desc.data1,
                window: cast(Window)desc.data2,
            );
            if (sfn.vkCreateXlibSurfaceKHR(driver.handle, &createInfo, null, result) != VK_SUCCESS)
                return null;

            return result;
        }
    } else {
        static assert(0, "Currently unsupported platform!");
    }
}





//---------------------------------------------------------------------------//
//                                  Drawables
//---------------------------------------------------------------------------//

/**
    A drawable.
*/
class NvkDrawable : NioDrawable {
private:
@nogc:
    uint index_;
    NvkSurface surface_;
    NvkTextureView texture_;
    NioCommandQueue queue_;

public:
    mixin RefCountedImpl!();

    /**
        The drawable's semaphore.
    */
    VkSemaphore semaphore;

    /**
        The swapchain of the drawable.
    */
    final @property VkSwapchainKHR swapchain() => surface_.swapchain_;

    /**
        The swapchain index of the drawable.
    */
    final @property uint index() => index_;

    /**
        The queue which has claimed this drawable by using it.
    */
    override @property NioCommandQueue queue() => queue_;
    final @property void queue(NioCommandQueue value) {
        this.queue_ = value;
    }

    /**
        The texture view of this drawable.
    */
    override @property NioSurface surface() => surface_;

    /**
        The texture view of this drawable.
    */
    override @property NioTexture texture() => texture_;

    /// Destructor
    ~this() {
        texture_.release();
    }

    /**
        Creates a new Drawable from a Vulkan Image.
    */
    this(NvkSurface surface, VkImage image, uint index) {
        this.surface_ = surface;
        this.index_ = index;

        auto surfaceSize = surface.size;
        this.texture_ = NvkTexture.tryCreateView(surface.device, image, NioTextureDescriptor(
            type: NioTextureType.type2D,
            format: surface.format,
            storage: NioStorageMode.privateStorage,
            usage: NioTextureUsage.transfer | NioTextureUsage.sampled | NioTextureUsage.attachment,
            width: surfaceSize.width,
            height: surfaceSize.height,
            depth: 1,
            levels: 1,
            slices: 1,
        ));
    }

    /// Helper that resets the drawable, called during submission.
    void reset() {
        texture_.layout = VK_IMAGE_LAYOUT_UNDEFINED;
    }
}


//---------------------------------------------------------------------------//
//                               Type Conversion
//---------------------------------------------------------------------------//

/**
    Converts a $(D NioPresentMode) format to its $(D VkPresentModeKHR) equivalent.

    Params:
        mode = The $(D NioPresentMode)
    
    Returns:
        The $(D VkPresentModeKHR) equivalent.
*/
VkPresentModeKHR toVkPresentMode(NioPresentMode mode) @nogc {
    final switch(mode) with (NioPresentMode) {
        case immediate: return VK_PRESENT_MODE_IMMEDIATE_KHR;
        case vsync:     return VK_PRESENT_MODE_FIFO_KHR;
        case mailbox:   return VK_PRESENT_MODE_MAILBOX_KHR;
    }
}